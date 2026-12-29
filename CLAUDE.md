# CLAUDE.md

Working notes for contributors and coding agents. Read this before
touching the repository — it describes how this project is built, not
what it is marketed as. For the user-facing overview see
[README.md](README.md); for architecture decisions see
[docs/adr/](docs/adr/); for requirements, feature notes and the roadmap
see [docs/](docs/README.md).

---

## 1. Purpose and product values

Bitcoin Dashboard is a cross-platform Flutter app that shows live BTC
price, on-chain metrics, network health, sentiment, multilingual news,
and (roadmap) valuation models on macOS, Windows, iOS, Android, and
Linux.

The following values are architectural constraints, not slogans. Code
that violates them does not get merged:

- **No login, no accounts.** There is no auth layer, no session, no
  user identity anywhere in the codebase.
- **No tracking, no analytics, no telemetry.** Nothing is reported to
  third parties or to the maintainer. Do not add crash
  reporters, analytics SDKs, ad SDKs, remote logging, or "anonymous
  usage statistics". Test coverage is printed into the CI job log
  precisely so it does not have to be uploaded to an external service.
- **No personal data leaves the device.** Settings and cached payloads
  live in local Hive boxes inside the platform sandbox.
- **No origin server, no write path.** The app reads public APIs and
  read-only static JSON from a CDN. There is no endpoint the app can
  write to.
- **Outbound network calls are an API decision.** Every new host the
  app talks to must be justified and documented in
  [ADR-0002](docs/adr/0002-data-sources-and-apis.md) and listed in the
  host allowlist in [PRIVACY.md](PRIVACY.md). No silent new endpoints.

**The `Privacy Gate` check enforces three of them on every pull
request** — no tracking dependency, no unlisted host, no persistence
beyond the listed boxes (`tools/privacy-gate/`, #39). It fails when a Dart or Worker
source names a host that the `PRIVACY.md` allowlist does not list for that
component, when `pubspec.lock` or a `package-lock.json` holds an
analytics, telemetry, crash-reporting or advertising package (a
blocklist plus a heuristic on package names), or when the app persists
anything outside the Hive boxes `PRIVACY.md` lists. The gate reads
`PRIVACY.md`, so the allowlist and the box list are changed there, in the
same pull request as the code — never by loosening the gate. A package the
name heuristic flags wrongly goes into `PACKAGE_EXCEPTIONS` in
`tools/privacy-gate/checks.js` by its exact name, with the reason it is
safe.

See [SECURITY.md](SECURITY.md) for the threat model that follows from
these constraints.

---

## 2. Tech stack and minimum versions

### App

| Area | Technology | Minimum |
|---|---|---|
| Framework | Flutter (stable) | 3.41.9 (CI-pinned) |
| Language | Dart | SDK `^3.11.5` |
| State management | `flutter_riverpod` ([ADR-0004](docs/adr/0004-state-management-riverpod.md)) | ^3.3.1 |
| Routing | `go_router` | ^17.5.0 |
| HTTP | `dio` | ^5.9.2 |
| Local cache / settings | `hive_ce`, `hive_ce_flutter` ([ADR-0001](docs/adr/0001-flutter-tech-stack.md)) | ^2.24.0 / ^2.3.4 |
| Charts | `fl_chart` | ^1.2.0 |
| i18n / formatting | `intl`, `flutter_localizations` | ^0.20.2 |
| Lints | `flutter_lints`, `riverpod_lint` | ^6.0.0 / ^3.1.3 |

Riverpod is used with the classic API — no codegen for now
(`riverpod_annotation` / `riverpod_generator` may be added later; if
you add it, do it in its own PR).

**Every provider states its retry cadence or declines one.** Riverpod 3
retries a failed provider ten times by default and keeps the state on
`AsyncLoading` meanwhile, which pushes the error state roughly 38 seconds
out of reach and spends eleven requests getting there. Pass
`retry: neverRetry` (`lib/core/http/retry.dart`) to decline, or
write the cadence out in the provider — never inherit the default
silently. The reasoning is in
[ADR-0004](docs/adr/0004-state-management-riverpod.md);
`test/core/provider_retry_test.dart` fails on an asynchronous provider
that declares no `retry:`.

### Workers

| Area | Technology | Minimum |
|---|---|---|
| Runtime | Cloudflare Workers (JS, ESM) | — |
| Local toolchain | Node.js | >= 24 |
| Deploy | Wrangler | v4 |
| Test runner | `node --test` | Node 24 built-in |
| XML/RSS parsing | `fast-xml-parser` | ^5.5.7 |

### Release targets

macOS 10.15+, Windows 10+, iOS 13+, Android 7.0+ (API 24), Linux. Web is a
development and preview target only (`flutter run -d chrome`), not a
shipped product — do not add web-only features or web-only workarounds
to shared code.

### Static analysis

[`analysis_options.yaml`](analysis_options.yaml) enables
`strict-casts`, `strict-inference`, and `strict-raw-types`, promotes
`unawaited_futures` and `missing_return` to errors, and runs
`custom_lint` (Riverpod misuse detection). Enforced style includes
single quotes, `const` constructors and declarations, `final` locals,
trailing commas, and no `print`. Generated code (`*.g.dart`,
`*.freezed.dart`, `lib/l10n/generated/`) is excluded.

---

## 3. Repository structure

```
bitcoin-dashboard/
├── lib/                        # Flutter app source
│   ├── core/                   # Cross-feature infrastructure
│   │   ├── http/               # dio provider / HTTP setup
│   │   ├── router/             # GoRouter: one shell branch per section
│   │   └── theme/              # theme tokens, AppTheme
│   ├── features/               # One directory per feature
│   │   └── <feature>/
│   │       ├── data/           # API clients, providers, caching
│   │       ├── domain/         # Models, enums, pure logic
│   │       └── presentation/   # Screens and widgets
│   ├── l10n/                   # app_en.arb, app_de.arb (+ generated/)
│   ├── app.dart                # Root widget, routing/shell wiring
│   └── main.dart               # Entry point, Hive + ProviderScope init
├── test/                       # Mirrors lib/ path-for-path
├── workers/                    # Cloudflare Workers (cron-triggered)
│   ├── _shared/                # lib.js, news_pipeline.js, weekly_closes.js (+ *.test.js)
│   ├── cron-history/           # CoinGecko → history-*.json + market.json;
│   │                           # mempool.space → history-ALL.json (daily append)
│   ├── cron-fx-rates/          # ECB XML → fx-rates.json (daily)
│   ├── cron-news-en/           # RSS EN → news-en.json
│   ├── cron-news-de/           # RSS DE → news-de.json
│   ├── cron-network-stats/     # BTC Nodes + mempool.space → network-health.json
│   └── package.json            # Shared deps + `npm test` for all Workers
├── tools/                      # Repository tooling that is not the app
│   ├── app-icons/              # Platform icons rendered from the brand mark
│   ├── cdn-watchdog/           # Scheduled check of the published payloads
│   ├── history-seed/           # One-off seed of history-ALL.json (ADR-0009)
│   ├── privacy-gate/           # CI check of the §1 guarantees (Privacy Gate)
│   └── release/                # CHANGELOG.md generator, release notes (ADR-0008)
├── docs/                       # Project documentation, in English (docs/README.md)
│   ├── adr/                    # Architecture Decision Records (canonical)
│   ├── product/                # Overview, roadmap, requirements
│   ├── architecture/           # System overview
│   ├── features/               # One note per module
│   ├── research/               # Source and language research
│   └── deployment/             # Distribution
├── .github/workflows/          # ci.yml, deploy_workers.yml, release.yml, android_build.yml
└── android/ ios/ macos/ windows/ linux/ web/   # Platform projects
```

Conventions:

- **Feature-first, not layer-first.** New UI, its providers, and its
  models live under `lib/features/<feature>/`. Only code used by more
  than one feature belongs in `lib/core/`.
- **`test/` mirrors `lib/`.** `lib/features/price/data/x.dart` →
  `test/features/price/data/x_test.dart`. Repository-hygiene checks
  are the exception: a test that covers `assets/`, the build files
  or the shape of the tree has no `lib/` counterpart to mirror, so
  it sits beside the check it belongs with rather than at a mirrored
  path — `test/core/widgets/asset_hygiene_test.dart` next to the
  bundling test in `brand_icon_test.dart`. `test/support/` is the other
  exception: it holds no tests at all, only the shared harness and the
  captured payloads under `test/support/fixtures/`, so there is nothing
  for it to mirror — see §7.
- **`workers/_shared/`** holds everything used by more than one Worker
  (R2 writes, fetch-with-retry, logging, the RSS/news pipeline). Each
  Worker under `workers/cron-*/` is `src/index.js` + `wrangler.toml`
  and resolves shared deps through the root `workers/package.json`.
  Put new cross-Worker logic in `_shared/` with a `*.test.js` next to
  it — never copy-paste it between Workers.
- **`tools/`** is for code that serves the repository rather than the
  product: it ships to nobody, and nothing under `lib/` or `workers/`
  may import from it. `tools/cdn-watchdog/` watches what the Workers
  publish, so it deliberately does not live among them — see §6.
- **Localisation:** `lib/l10n/app_en.arb` is the template; every
  user-facing string goes into both `app_en.arb` and `app_de.arb`.
  `lib/l10n/generated/` is produced by `flutter gen-l10n` (runs
  automatically on `flutter pub get`) — never edit it by hand.

---

## 4. Backend architecture

Live data (price, mempool, fees, sentiment) is fetched **directly by
the app** from public APIs — there is no API server in between.
Aggregated or rate-limited data (price history, market snapshot, FX
rates, news, network stats) is produced by cron-triggered Cloudflare
Workers and published as static, read-only JSON to R2, served via the
CDN at `data.bitcoin-dashboard.app`.

Details — why Workers instead of GitHub Actions cron, the R2 bucket
layout, and the deploy path — are in
[ADR-0003](docs/adr/0003-backend-cloudflare-workers-r2.md); the client
↔ CDN payload contract is in
[ADR-0005](docs/adr/0005-static-json-api-via-cdn.md).

Operating the pipeline — deploying, verifying a payload after a deploy,
429s, stale data, secret rotation, R2 and the CDN — is in the
[operations runbook](docs/runbook.md).

---

## 5. Development workflow: vertical slices

**Ship features as vertical slices.** One slice = one user-visible
capability, complete from data source to pixels, in one PR.

**Do not build screen shells with placeholder content.** A screen that
renders `—`, `TODO`, lorem ipsum, hard-coded sample numbers, or a
disabled control "until the provider lands" is not a slice and does
not get merged. If the data for a section is not ready, the section is
not in the PR.

Order of work within a slice:

1. **Data contract first.** Define where the data comes from and what
   it looks like: the public API endpoint or the CDN JSON shape, plus
   the Dart model in `domain/`. Payload changes must be reflected in
   [ADR-0005](docs/adr/0005-static-json-api-via-cdn.md); new sources
   in [ADR-0002](docs/adr/0002-data-sources-and-apis.md). If a Worker
   has to produce the data, that Worker change ships first or in the
   same PR.
2. **Design.** A design for this slice exists and is linked in the
   issue before any widget work starts. **The input to a slice design
   is a thesis, not an existing screen.** Brief it as thesis,
   statement, evidence, states, components, and what is out of scope.
   A design briefed from an existing layout reproduces that layout's
   omissions. Resolve layout, states, and tokens before writing
   widgets. Every screen needs its loading, empty, and error states
   defined up front — they are part of the slice, not a follow-up.
   Use the tokens in `lib/core/theme/`; do not hard-code colours,
   type, or spacing in widgets.
3. **Provider + UI in the same PR.** The Riverpod provider and the
   widgets that consume it land together. No UI without its data
   source, no provider without a consumer.
4. **Tests.** See §7.
5. **PR.** See §6.

### Thresholds are declared, not written as conditionals

A metric that reads as one of several levels — the distance to the
all-time high, mining-pool concentration, the sentiment index —
declares its levels as a `BandScale` in
`lib/core/bands/band_scale.dart` (#52). One `Band` per level: its key,
its lower bound, whether that bound is inclusive, and the
`StatementTone` a reading inside it carries.

```dart
const BandScale<SentimentBand> sentimentScale = BandScale<SentimentBand>([
  Band(SentimentBand.extremeFear, from: 0, tone: StatementTone.negative),
  Band(SentimentBand.fear, from: 26, tone: StatementTone.warning),
  // …
]);
```

Three rules follow from it:

- **The tone belongs to the band.** A widget asks
  `scale.bandFor(value)` and renders what comes back. A screen that
  maps a verdict to a colour in its own `switch` is writing the fourth
  copy of a decision the band already made.
- **The key is an enum, and its copy lives in the ARB.** The enum
  resolves its own label through `AppL10n`, next to the band
  declaration in `domain/` — the way `NavSection.label` does. No
  English string is assembled in a widget, and no band takes display
  copy as a field.
- **`fromIsInclusive` is not a formality.** The matrices already in
  this repository are not symmetric: #30 writes "from 10 %", #68
  writes "> 40 %" and "≥ 80 %" in the same matrix. Every band set is
  unit-tested on both sides of each of its boundaries.

Every threshold matrix in the app is declared this way, including the
four that predate the mechanism (#99). Two of them show the edges of
it:

- **A guard is not a band.** `AthVerdict.atOrAbove` compares the live
  price with the published high — a different figure from the distance
  the scale reads — so `AthDistance.bandFor` resolves it in front of
  `athDistanceScale` rather than as one more band.
- **Combining figures is the consumer's job.** `PoolConcentration`
  reads its two shares on two scales and keeps the more severe band;
  `BandScale` itself only ever reads one figure.

**Definition of Done** — all of these, or it is not done:

- No placeholders anywhere in the shipped code: no dummy values, no
  dead controls, no commented-out branches, no `TODO`/`FIXME` left in
  the diff for the feature being shipped.
- Every figure sits inside a Statement with its insight sentence — no
  bare numbers. A number without a sentence is a placeholder by
  another name and does not ship. **The rule covers figures the app
  reports about the world** — fetched, derived or measured values,
  where the reader needs to know what the value means. It does not
  cover identifiers and format samples: a version number, a licence, a
  build hash, a locale formatting example. The test: could the figure
  read differently tomorrow, and would the reader want to know whether
  that is good? If yes, it needs a sentence. If it only identifies the
  app or demonstrates a format, it does not.
- Loading, empty, and error states are implemented and reachable.
- User-facing strings are localised in `app_en.arb` **and**
  `app_de.arb` — no literals in widgets.
- Insight-sentence categories are translation keys, not hard-coded
  copy.
- Tests for the new code exist and pass.
- `dart format .`, `flutter analyze`, and `flutter test` are clean
  locally; Worker changes additionally pass `npm --prefix workers test`,
  watchdog changes `npm --prefix tools/cdn-watchdog test`, privacy-gate
  changes `npm --prefix tools/privacy-gate test`, release-tool changes
  `npm --prefix tools/release test`, seed changes
  `npm --prefix tools/history-seed test`.
- No new outbound host, dependency, or stored field that is not
  covered by §1 and documented.

---

## 6. Pull requests and CI

- **Never push directly to `main`.** `main` is protected. Work on a
  branch (`feat/…`, `fix/…`, `docs/…`, `chore/…`, `ci/…`) and open a
  PR.
- **All 18 required checks must be green before merge.** From
  [`.github/workflows/ci.yml`](.github/workflows/ci.yml):

  | # | Check |
  |---|---|
  | 1 | Dart Format |
  | 2 | Flutter Analyze |
  | 3 | Flutter Test & Coverage |
  | 4–8 | Flutter Build — linux, windows, macos, android, ios |
  | 9 | Dependency Review |
  | 10–14 | Workers Lint — cron-history, cron-fx-rates, cron-network-stats, cron-news-en, cron-news-de |
  | 15 | Workers Tests (also runs `tools/history-seed`, which imports the Workers' code) |
  | 16 | Watchdog Tests |
  | 17 | Privacy Gate |
  | 18 | Release Tools Tests |

  The Flutter jobs are chained (`format` → `analyze` → `test`/`build`),
  so an unformatted file skips every downstream job. Run
  `dart format .` before pushing.
- **Actions run under an allow-list.** This repository is configured
  with *Allow select actions* under Settings → Actions → General;
  there is no blanket permission for `actions/*`. Adding an action
  that is not on the list, or bumping one whose entry pins a version,
  therefore needs a repository-settings change alongside the workflow
  edit — a maintainer task that cannot be done from a PR. When that is
  missed, the run ends as `startup_failure` with no jobs, no
  annotations and no check runs, so `gh pr checks` says `no checks
  reported on the branch`: it reads like the workflow was never
  triggered rather than like a failing check, and neither `actionlint`
  nor any local command can see the constraint. The list itself is a
  settings value and is deliberately not copied into this repository —
  read it in the settings page.
- **One PR, one topic.** Keep unrelated refactors, dependency bumps,
  and housekeeping in their own PRs.
- **Describe the slice in the PR body:** what ships, what is
  deliberately out of scope, and how it was verified.
- Worker deploys are manual via the `Deploy Cloudflare Workers`
  workflow — merging a Worker change does not deploy it.
- Releases are cut by the maintainer: a `chore(release): X.Y.Z` PR that
  bumps `pubspec.yaml` and regenerates `CHANGELOG.md`, then a `vX.Y.Z`
  tag, which runs `release.yml` and drafts the GitHub release. The steps
  are in README.md, "Releases"; the reasoning in
  [ADR-0008](docs/adr/0008-release-process.md). Never edit
  `CHANGELOG.md` by hand — the release workflow refuses a file that
  differs from what the tags generate. Because the changelog is read
  from squash-merge titles, a PR title is a changelog line: write it for
  the reader of the release notes.

### The CDN watchdog

`CDN Watchdog` runs hourly from Actions and is the one scheduled workflow
that is not CI. It reads the published payloads, checks each against the
cadence and the volume floor declared for it, the JSON type of every field
the app reads, and — for the history series — that the timestamps ascend
and lie inside the range the file claims, and opens **one** issue when any
of that goes wrong. It is not on Cloudflare on purpose: a watchdog that
lives in the infrastructure it watches goes quiet exactly when that
infrastructure is the problem. ADR-0003's finding that Actions `schedule:`
fires unreliably stands and does not overturn that — a missed producer run
loses data, a missed watchdog run only delays a verdict the payload's own
timestamp still carries.

- **`tools/cdn-watchdog/payloads.js` is the canonical list of published
  payloads.** A new Worker output is unwatched until it has a row there:
  where its timestamp sits, how old it may get, what volume proves it
  is not empty, and the types of the fields the app reads from it. Add the
  row in the PR that adds the output; a field list is taken from the Dart
  model that parses the file, so a payload the app does not read yet gets
  its type check in the slice that adds the model.
- The watchdog only ever opens an issue. No mail, no push, no chat, and it
  never closes what it opened — recovery is a comment, because someone
  should look at why it broke.
- It comments when what fails changes, never with the same report twice,
  and once a day while an unchanged failure lasts it adds a short
  heartbeat saying since when — so a long outage leaves a dated trail
  instead of a row of green runs. A 401/403/429 reports as `blocked`, apart
  from `unreachable`: the edge refusing this job says nothing about R2.

### Local pre-flight

```bash
dart format .
flutter analyze
flutter test
npm --prefix workers test              # only when workers/ changed
npm --prefix tools/cdn-watchdog test   # only when tools/cdn-watchdog/ changed
node tools/privacy-gate/run.js         # always: the §1 guarantees
npm --prefix tools/privacy-gate test   # only when tools/privacy-gate/ changed
npm --prefix tools/release test        # only when tools/release/ changed
npm --prefix tools/history-seed test   # when tools/history-seed/, workers/_shared/
                                       # or workers/cron-history/ changed
```

---

## 7. Testing

**New code ships with tests in the same PR.** A PR that adds behaviour
and no tests is incomplete.

- **Dart:** `flutter_test`, files under `test/` mirroring `lib/`,
  named `*_test.dart`. Unit-test domain logic and providers (override
  providers in a `ProviderContainer`; no real network in tests);
  widget-test screens for layout, responsive breakpoints, and the
  loading/empty/error states.
- **Workers:** Node's built-in runner (`node --test`), files named
  `*.test.js` next to the code they cover. Extract pure functions
  (parsers, aggregators, formatters) so they are testable without a
  `fetch` or an R2 binding; test those directly.
- **`tools/`:** the same runner and the same split. In
  `tools/cdn-watchdog/` the judgement is pure and takes `now` as an
  argument, so both of #43's failure modes — a timestamp aged past its
  threshold, an emptied payload with a current timestamp — are tested
  against the committed capture rather than against the live CDN.
- Tests must be deterministic and offline: no live API calls, no
  reliance on wall-clock time or on ordering of real feeds.
- Coverage is reported in the CI job log only — never wire up an
  external coverage service (§1).

### The shared harness

`test/support/` is one harness for provider-driven widget tests. A test
imports `support/harness.dart` and has all of it.

| Helper | What it gives |
|---|---|
| `pumpApp` | A screen inside `ProviderScope` → `MaterialApp` → `Scaffold`, with the theme, the locale and the four localisation delegates wired |
| `pumpRouterApp` | The same for a screen reached through a `GoRouter` |
| `pumpAppRoot` | The real `BitcoinDashboardApp`, for tests whose subject is the app's own wiring — its router, its theme mode, its state restoration |
| `setUpTestHive` | The Hive boxes a screen reads, on a temporary directory that dies with the test file. `seedFrom: legacyBoxFixtures` starts them from the box files `hive` 2.2.3 wrote (#139) |
| `asyncLoading` / `asyncError` / `asyncData` | The three states of a `FutureProvider`, as override callbacks |
| `TestView` / `useView` | Window sizes named after what the app does at them |
| `loadJsonFixture` | A captured CDN payload from `test/support/fixtures/` |
| `reportLifecycle` / `CountingApis` | The app moved through its lifecycle as the platform moves it, and the four polling providers' API clients counting their requests — for tests of when the app polls. `pumpRouterApp(live:)` and `pumpAppRoot(live:)` keep those providers' real bodies instead of the offline stand-ins |

Three rules the harness enforces so the next author does not have to
remember them:

- **Offline is the harness's job.** `pumpApp` and its siblings override
  every provider that would otherwise open a socket. A test that
  overrides one of those for its own purpose **replaces** that default
  rather than adding a second override — Riverpod asserts when one
  container is handed two overrides of the same provider.
- **A test that asserts on the age of a payload freezes the clock**
  with `pumpApp(now:)`. Building the input relative to `DateTime.now()`
  instead makes the assertion drift with the day the suite runs on.
- **A fixture is a capture, not an invention.** Files under
  `test/support/fixtures/` are what the CDN actually served, values
  untouched. Nothing validates them against the payload contract: the
  watchdog's type check (`tools/cdn-watchdog/`) judges what the CDN
  serves now, not these captures. `hive-2.2.3/` is the one directory
  that holds no CDN payload: box files the old store wrote, captured
  once to prove the current store opens them. Their settings values are
  chosen, their cached entry is the captured `market.json`.

**Not every widget test belongs on the harness.** `statement_test`,
`segmented_control_test`, `brand_icon_test`, `settings_section_test` and
`language_picker_sheet_test` build a minimal tree with no `ProviderScope`
on purpose, and they stay that way: a widget test should show what the
widget actually needs, and pumping a component through the whole app
wiring hides that. Reach for the harness when the subject is a screen;
build the tree by hand when it is a component.

### Golden tests

The price screen and the navigation shell are pinned as images
(`price_screen_golden_test.dart`, `app_shell_golden_test.dart`, #49): light
and dark, at `TestView.tallPhone` and `TestView.tallDesktop`, in English, in
the data state built by `test/support/price_scene.dart` from the captured
fixtures, with the clock frozen. The images sit in a `goldens/` directory
beside each test and are compared exactly — there is no tolerance, and a
golden that differs between two runs on the same code is a defect of the
test (an animation not settled, an image not awaited), never a reason to
loosen the comparison.

- **They guard layout and tokens, not typography.** Text renders in Ahem,
  the default test font of `flutter_test`, and no font is loaded for the
  tests, so every glyph is a solid block. Spacing, sizes, colours and the
  order and placement of elements are pinned; glyph shapes and real text
  widths — so the wrapping and truncation of real strings — are not. A
  green golden is never a typography check. The ₿ in the brand mark is not
  text but path data (#223), so its shape is pinned like any other drawing.
- **Regenerate on Linux,** the platform of the CI runner, with the Flutter
  version pinned in `ci.yml`: `flutter test --update-goldens <file>`.
  Rasterisation differs between platforms, so goldens written on macOS or
  Windows fail in CI. Regenerate only when the change to the picture is
  the intent of the pull request, and look at the new images before
  committing them.
- **Reading a red golden.** The `Flutter Test & Coverage` log names the
  failing test and the share of pixels that differ. `flutter_test` writes
  the master, the test image and the diffs into a `failures/` directory
  beside the test (git-ignored), and when the test step fails the job
  uploads every such directory as the `golden-failures` artifact of the
  run, kept for seven days (#180). A run with no red golden uploads
  nothing. To reproduce one, run that test locally on Linux.

---

## 8. Language

- **Code, identifiers, filenames, comments, and commit messages are
  English.** This includes branch names, PR titles, PR descriptions,
  ADRs, and every file in this repository.
- **German exists only as user-facing copy** in `lib/l10n/app_de.arb`
  (and in future locale ARBs). A German word must never appear as a
  class, variable, file, or asset name.
- Commit messages follow Conventional Commits:
  `type(scope): summary` — e.g. `feat(price): add ATH card`,
  `fix(cron-news-en): tolerate missing pubDate`. Imperative mood,
  lower case, no trailing period.

---

## 9. Where knowledge lives

One subject, one canonical place. Everything else links to it.

| Subject | Canonical location |
|---|---|
| Architecture decisions | `docs/adr/` |
| Product requirements, feature notes, system overview | `docs/product/`, `docs/features/`, `docs/architecture/` |
| Operating the data pipeline (deploys, verification, incidents, secrets) | `docs/runbook.md` |
| What each phase covers (the roadmap) | `docs/product/roadmap.md` |
| Working rules, Definition of Done, conventions | this file |
| Executable step sequences for agents | `.claude/skills/` |
| Backlog, tasks, status | GitHub Issues and the project board |
| Commercial topics (pricing, positioning, other products) | maintained outside this repository (§12) |
| Glyphs, logos and design tokens | the design-system artifact "Bitcoin Dashboard" (Claude artifact of type *Design System*) |

**Precedence.** This repository is authoritative for how the project is built. If an
external note, an earlier session, or a private document says otherwise, this file
wins. Private local notes may add context; they never override anything here.

**`docs/` describes intent, not status.** A requirement or a feature note says what the
product is meant to do; whether it has shipped is answered by the code, the issues and the
board. Where a note and the code disagree, the code is the fact and the note is fixed in a
pull request.

**Architecture decisions have no second copy.** `docs/adr/` is where an ADR is written
and amended, in English, through a pull request. No internal original, mirror or note
outranks it, and none has to be kept in sync with it.

**Design-system sync.** The design system is the one store outside this repository that
is canonical for files inside it, so its boundary is fixed here rather than decided per
pull:

- **One direction.** A run pulls from the design system; it never pushes to it. The
  design-system artifact "Bitcoin Dashboard" is the source for glyph geometry, logos,
  icons and design tokens, and this repository executes it. A pull reads the artifact's
  assets and files with the artifact tools' read calls and never writes to the artifact:
  a change to the design system is the maintainer's, made in the artifact itself. A
  write from a run would reverse that precedence.
- **One boundary.** Drawing crosses: geometry, `viewBox`, attributes, path data.
  Generator metadata does not — no C2PA manifest, no editor annotations, no export
  timestamps. A design tool can sign such metadata into any file it saves, and whatever
  the source does today can change with its next save, so stripping it is a step of every
  pull, not a one-off; `test/core/widgets/asset_hygiene_test.dart` fails when one
  reaches `assets/`.
- **Glyphs cross as outlines.** A character inside a mark is path data, never an SVG
  `<text>`: the app bundles no font for it, so a `<text>` renders through whatever
  fallback the platform has, or as a missing-glyph box (#223). The outline is made in
  the design system; the same hygiene test fails on a `<text>`, `<tspan>` or
  `<textPath>` in an SVG under `assets/`.
- **Normalised comparison.** Byte-identity with the design system is not the goal — that
  serialiser is not ours and can change at any time. Compare the two stores by
  normalising empty-element serialisation (`<path/>` against `<path></path>`) and the
  trailing newline first, never by comparing bytes. Two facts about the artifact's asset
  store, observed on 2026-12-10: it serialises empty elements as `<path></path>`, and it
  removes `<style>` blocks from uploaded SVGs. A mark that needs CSS — a
  `prefers-color-scheme` rule, say — cannot be stored there, so a mark is drawn without
  CSS (#244).

---

## 10. How work starts

- **GitHub Issues and the project board are the only backlog.** No task lists in
  markdown files, no work items living in a chat transcript.
- A slice may start only when all five are true. Otherwise stop and open the
  prerequisite issue (`needs-data`, `needs-design`) instead of improvising:
  1. the data contract is verified against the live CDN, not assumed;
  2. a design for this slice is linked in the issue, or the issue is labelled
     `needs-design` and the run creates it (slice skill, Step 2);
  3. the statement the slice makes is written in one sentence;
  4. the evidence is named — which figure backs which part of the statement;
  5. the issue carries the Definition of Done checklist.
- Branch `slice/<issue-number>-<short-topic>` (`chore/…`, `fix/…` for those); the PR
  body closes the issue. This name wins over any branch name a session was started with.
- `.claude/skills/slice/SKILL.md` is the enforced implementation sequence and
  `.claude/skills/review/SKILL.md` the pre-merge check. Follow them rather than
  improvising an order.
- **Acceptance is human.** Someone runs the app and looks at the change. When you
  finish, summarise in two sentences what is now visible and what to look at when
  running it. In an autonomous run (below) the maintainer does this on the PR, with the
  screenshots the run sent.
- **The target is part of the acceptance.** Which one counts follows from what changed:
  - **Chrome is enough** for layout, navigation, interaction, and the loading, empty and
    error states.
  - **A native target is required** for anything platform-dependent — fonts, platform
    menus, window chrome, file paths, platform APIs. Chrome resolves these through the
    browser engine, not through the platform the shipped app sits on, so a browser run
    can show something the product never renders.
  - **A change that renders nothing** — CI, Workers, docs, this file — has no
    acceptance target. Say that in the PR instead of claiming a run.

  Platform-dependent work names its target in the issue before the work starts, not in
  the PR afterwards. Where that target is not available, the PR records acceptance as
  **deferred** — which target is missing, why, and what stays unseen. Deferred is a
  state the change carries until someone runs it there; it is not a box to tick, and a
  run on a target that could not have shown the change does not clear it. A claim from
  such a target fails the review gate. `README.md` covers how to run each target; this
  rule only says which one counts.

### Autonomous runs

An agent takes an issue from "taken" to an open PR with green checks in one run; the
maintainer reads the PR and merges it. The sequence is `.claude/skills/slice/SKILL.md`
(slices, chores and bugs alike). The rules that make a run complete:

- **A run stops only at a stop condition.** They are listed in the skill: a failed gate, a
  threshold the issue leaves open, a check the change did not break, a scope that outgrew
  the slice, something only the maintainer can give. Every other open question is decided
  and recorded in the PR, not asked.
- **Status is GitHub's own.** The run sets no status, label or board field for "in
  progress". For an issue that is on the project board, the status moves with GitHub's
  automation when the PR that closes it is opened and when it is merged; a branch the run
  pushes is not linked to the issue before that. Which issues are on the board is the
  maintainer's setting (auto-add), not the run's: an issue that is not on the board shows
  no status change, and the run does not add it. The one label the run touches is
  `needs-design`, removed when the design is linked.
- **Everything the run decided is in the PR:** *Decisions taken*, *Deviations* from the
  skill or the issue, the *Review* outcome, and *Follow-ups* to open after the merge.
- **The merge is the approval** of the code, the design link and the follow-up list. After
  it the run closes what is left of the issue and opens exactly the listed follow-ups.
- **A run never merges, never deploys Workers, never changes repository settings, and
  never adds an outbound host or a secret.** Those stay with the maintainer.
- **An issue is written to be run.** It carries the decisions the run must not have to
  guess and its stop criteria, in the unit of the measure — see the *Decisions* field of
  the slice template.

---

## 11. Repository hygiene

- `pubspec.lock` and `workers/package-lock.json` are committed. Never add `*.lock` to
  `.gitignore` — reproducible builds depend on both.
- The architecture in ADR-0001 to ADR-0005 is settled: no VPS, no orchestration server,
  no API server, no GitHub Actions cron for data. Do not renavigate without a new ADR.
- Shared Worker logic lives in `workers/_shared/`. Never copy it into a Worker.

---

## 12. Scope of this repository

This repository covers the Flutter app and the Cloudflare Workers that feed it.
Commercial topics — pricing, positioning, market analysis, other products — are
maintained elsewhere and are not discussed in code, documentation, or commit messages
here.
