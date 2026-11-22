# ADR-0004 — Riverpod for state management

- **Date:** 2026-05-06
- **Status:** Accepted (amended 2026-09-06 with the retry policy, 2026-11-21 for stream providers and for pausing polls nobody can see)
- **Decider:** Lixold

## Context

Bitcoin Dashboard is a reactive, read-heavy app with several independent
data streams that refresh at different cadences (live price every 60 s,
on-chain every 5 min, news every 15 min, FX rates daily). State
management has to:

- Natively support async data loading (API calls).
- Express scheduled auto-refresh / polling.
- Cleanly represent loading / error / data states.
- Express dependencies between providers (the news provider depends on
  the language picked in settings).
- Be straightforward to test.

## Options considered

### Option A — Riverpod — chosen

- `AsyncNotifier` / `FutureProvider` / `StreamProvider` model async data
  natively.
- `ref.invalidate()` triggers a precise re-fetch (e.g. on language
  change, the news provider re-fetches automatically).
- `ref.watch()` builds dependency graphs at compile time.
- No `BuildContext` in business logic.
- Excellent test ergonomics via `ProviderContainer`.

Trade-offs: medium learning curve; the code-generation variant
(`@riverpod` annotations + `build_runner`) is opt-in and not required
for the MVP.

### Option B — BLoC (rejected)

Overkill for a read-heavy dashboard. Forces a triplet of Event / State
/ BLoC classes per stream — about three times the boilerplate Riverpod
requires.

### Option C — GetX (rejected)

Weak type safety, harder to test, less suited to a long-lived OSS
project.

## Decision

**Riverpod** (`flutter_riverpod`) is the state-management framework.
The MVP uses the classical API (no codegen) to keep the build pipeline
short; the annotation-based variant (`riverpod_generator`,
`riverpod_annotation`) can be adopted later without breaking existing
providers.

## Retry policy: providers state their own, or decline one

**Riverpod 3 retries a failed provider by default, and the default is
wrong for this app.** `ProviderContainer.defaultRetry` makes up to ten
attempts with exponential backoff from 200 ms to a 6.4 s cap — roughly
38 seconds before an error reaches the screen. Until then the state is
`AsyncLoading` *carrying* the error, so a screen that renders
`AsyncValue.when` shows its loading state throughout and its error state
only at the end.

Three consequences, all of them against how this app is built:

- **The error state stops being reachable in practice.** The Definition
  of Done requires loading, empty and error to be implemented *and
  reachable*; a state that appears after 38 seconds of spinner is not.
- **The retries are not free.** Eleven requests for one screen view is a
  lot to spend on a document a cron job rewrites once a day, and it is
  spent hardest exactly when the network is already failing.
- **It hides the resilience we actually built.** The CDN-backed providers
  answer a failed fetch with the cached copy and an age hint. A retry
  storm in front of that delays the fallback without improving it.

The rule that follows, and it applies to every provider, not only the
one that surfaced it:

> A provider states its retry cadence explicitly, or declines retries by
> passing `retry: (_, _) => null`. Inheriting the framework default is
> not a decision this repository accepts by silence.

The one spelling of that `null` is `neverRetry` in
`lib/core/http/retry.dart` (#137); a provider passes
`retry: neverRetry` and keeps the reason it declines in its own
documentation.

Where a provider does want retries, they are written out and justified
in the provider, the way `priceLiveProvider` writes its own 60 s → 5 min
backoff. That provider declines the framework's retry as well (#135).
An earlier revision of this record held that it did not need to, because
it reports failures into a `StreamController` rather than throwing out of
the provider body. That was wrong: an error the stream emits enters the
same retry path, so the default rebuilt the provider ten times — from
200 ms after the failure, doubling to the 6.4 s cap — and each rebuild
restarted its timer loop and fired a fresh request: eleven requests
inside the first minute of an outage, where the backoff allows two. A provider that owns its cadence declines the default so that its
cadence is the only one.

The rule is enforced by `test/core/provider_retry_test.dart`, which fails
when an asynchronous provider under `lib/` — `FutureProvider`,
`StreamProvider`, `AsyncNotifierProvider`, `StreamNotifierProvider` —
is declared without `retry:`.

`networkHealthProvider` is the first `FutureProvider` in the app and
declines retries: its fallback is the cache, and a reader who is offline
is better served by yesterday's figures plus an age hint than by half a
minute of spinner.

`mempoolProvider` declines them as well, for the opposite reason: it has
no cache to fall back on, because a fee estimate minutes old is a wrong
estimate. Its retry is its own cadence — the next fetch a minute later —
and a failed fetch puts the statement in its error state rather than
leaving the previous reading on screen.

`difficultyProvider` follows the same reasoning at its own cadence: a
countdown minutes old is a wrong countdown, so it keeps no cache, declines
retries, and answers a failure with the error state and the next fetch five
minutes later (#46).

`hashrateProvider` reads mempool.space's one-month hashrate window on the
same five-minute cadence and on the same terms: no cache, no retries, an
error state in place of the previous reading, and recovery on the next
scheduled fetch (#116).

`hashrateRecordProvider` reads the whole hashrate series on the same terms
at an hourly cadence: no cache, no retries, an error state in place of the
previous reading, recovery on the next scheduled fetch or the reader's retry
(#120). The hour is the series' own pace: the record and the 7-day mean can
only move at a day boundary, and the body is about 430 KB.

## Polling pauses while nobody can see the reading

A polling provider makes no request while its reading cannot be seen, and
makes one when it can be seen again (#133). Two situations hide a reading:

- **The app is out of sight** — `appLifecycleProvider`
  (`lib/core/lifecycle/app_lifecycle.dart`, an `AppLifecycleListener`) is
  `hidden`, `paused` or `detached`. `inactive` still counts as visible: on
  the desktop targets it is a window that lost focus but is on screen.
- **Its section is offstage.** `StatefulShellRoute.indexedStack` keeps
  every visited branch mounted and wraps the ones not on screen in a
  disabled `TickerMode`. A Riverpod 3 `Consumer` under a disabled
  `TickerMode` pauses its subscriptions, and a provider whose listeners are
  all paused gets `ref.onCancel`, then `ref.onResume` when one comes back.

Both are read by one mechanism, `PollGate`
(`lib/core/lifecycle/poll_gate.dart`). A polling provider creates a gate in
its body and sends each scheduled refresh through it. A refresh that comes
due while the gate is closed is held — once, however many intervals pass —
and runs as soon as the gate opens; a gate that reopens before anything
came due costs no request. The lifecycle is not turned into a disabled
`TickerMode` at the root of the app: Flutter stops producing frames once
the app is `hidden`, so a widget that rebuilt on the lifecycle would not
rebuild until the app was back in front.

For a `FutureProvider` that refreshes by `invalidateSelf`, Riverpod 3
already holds the rebuild of a paused element until a listener resumes, so
on an offstage branch the gate repeats what the framework does. It is kept
there anyway: the price stream runs its own timer loop, which Riverpod
cannot hold, and one gate for every polling provider means the background case
and the offstage case are handled the same way everywhere.

## Provider hierarchy

```
settingsProvider                  Hive-persisted: language, currency, theme

priceLiveProvider                 Binance direct, 60 s polling
mempoolProvider                   mempool.space direct (mempool + fees), 60 s polling,
                                   no cache, no retries
difficultyProvider                mempool.space direct (difficulty adjustment),
                                   5 min polling, no cache, no retries
hashrateProvider                  mempool.space direct (hashrate, 1-month window),
                                   5 min polling, no cache, no retries
hashrateRecordProvider            mempool.space direct (hashrate, full series),
                                   1 h polling, no cache, no retries
fearGreedProvider                 alternative.me direct, 1 h polling

marketProvider                    CDN market.json, 15 min
historyProvider(range)            CDN history-{range}.json
currenciesProvider                CDN fx-rates.json, one-shot + 24 h cache
newsProvider(langs)               CDN news-{lang}.json
                                   ↳ depends on settingsProvider.languages,
                                     re-fetches on change via ref.invalidate
networkHealthProvider             CDN network-health.json, 60 min cache,
                                   stale past 26 h, no retries
prognosisProvider(model)          CDN prognosis-{model}.json, daily (Phase 4)
```

## Packages

| Package | Purpose |
|---|---|
| `flutter_riverpod` | Core state management |
| `riverpod_lint` | Riverpod-specific lints (compile-time provider-misuse detection) |
| `custom_lint` | Lint runner (pulled in transitively by `riverpod_lint`) |
| `riverpod_generator` *(later)* | `@riverpod` codegen |
| `riverpod_annotation` *(later)* | Annotations for the generator |
| `build_runner` *(later)* | Run the generator |

## Consequences

**Positive**

- Clean separation between UI and business logic
- Polling and cache invalidation live inside their provider
- Language change triggers automatic re-fetching across all dependent
  providers
- High testability via `ProviderContainer`

**Negative / risks**

- Once code generation is adopted, `build_runner` becomes a required
  step after provider changes
- Framework defaults can change behaviour without a code change on our
  side. The retry default was found by a test that hung rather than by
  reading a changelog; a Riverpod major upgrade deserves a pass over the
  defaults it ships
- Initial onboarding cost for contributors new to Riverpod's mental
  model

## Open questions

- [ ] Should the local Hive cache live as its own provider, or be
  embedded inside each `AsyncNotifier`?
- [ ] When to migrate to the `@riverpod` annotation flavour — at the
  first provider hitting >50 LOC, or earlier?
