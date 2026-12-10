# ADR-0011 — Home-screen widgets: the app computes, the widget displays

- **Date:** 2026-12-10
- **Status:** Accepted
- **Decider:** Lixold
- **Related:** [ADR-0001](0001-flutter-tech-stack.md) (stack, release targets),
  [ADR-0002](0002-data-sources-and-apis.md) (hosts),
  [ADR-0004](0004-state-management-riverpod.md) (providers),
  [ADR-0007](0007-information-architecture-and-navigation.md) (sections, routes);
  [PRIVACY.md](../../PRIVACY.md); CLAUDE.md §1, §5 and §11; issue #232

## Context

The app gets three small home-screen and desktop widgets on Android, iOS
and macOS: **Price**, **Market** and **Network**. They would bring three
firsts into the repository:

- the first native UI code — Kotlin on Android, Swift and WidgetKit on iOS
  and macOS;
- the first data store outside the two Hive boxes `PRIVACY.md` lists;
- the first source code the Privacy Gate (`tools/privacy-gate/`) does not
  read, because it reads Dart and JavaScript only.

Each of these touches a product value of CLAUDE.md §1: a native widget
could open a connection the allowlist does not know about, keep data the
box list does not name, or decide a verdict with thresholds that are not
the app's `BandScale`s. This ADR fixes the boundary before any platform
slice starts.

**Decisions the maintainer has already taken** (#232). This ADR records
them and does not reopen them:

1. **The app computes, the widget displays.** The Flutter app derives
   every value and every verdict with the existing Dart logic and writes a
   ready-to-render snapshot. The widget code opens no network connection
   and holds no band or threshold logic. The snapshot carries its strings
   already localised in the app's language, so no ARB copy is mirrored
   natively.
2. **Three separate widgets**, one size each: the small one (`systemSmall`
   on iOS and macOS, about 2×2 cells on Android). None is configurable.
3. **The Network widget** shows an overall verdict, the most severe tone
   across the network screen's six statements, and the two most severe
   single verdicts. Ties resolve by the network screen's order. The
   combination is a pure Dart function next to the network domain, not a
   new `BandScale` (CLAUDE.md §5, "combining figures is the consumer's
   job").
4. **One implementation issue per platform:** Android, iOS, macOS.

Facts this ADR was written against, checked on 2026-12-10:

- `home_widget` 0.10.0 declares Android and iOS only — **no macOS**. On
  Android it stores into `SharedPreferences` (file `HomeWidgetPreferences`)
  and depends on `androidx.glance:glance-appwidget`, `androidx.work` and
  `kotlinx-coroutines`; on iOS it stores into the App Group's
  `UserDefaults` and requires **iOS 14.0**. Its direct Dart dependencies
  are `path_provider` and `path_provider_foundation`, used for its
  image-rendering feature.
- `workmanager` 0.10.10 is federated over `workmanager_android`,
  `workmanager_apple`, `workmanager_linux` and `workmanager_web`.
  `workmanager_android` runs on `androidx.work`; `workmanager_apple` runs
  on `BGTaskScheduler` on iOS, requires **iOS 14.0**, and is built into the
  macOS app too, where it only schedules work while the app is running.
- None of these packages' Dart, Kotlin or Swift sources names a host or
  calls a networking API.
- The app targets **iOS 13.0** and **macOS 10.15** (README, CLAUDE.md §2).
  WidgetKit needs iOS 14 and macOS 11.
- The network screen orders its statements as: nodes, pool
  concentration, mempool and fees, hashrate trend, hashrate record,
  difficulty (`network_screen.dart`). The market screen has two:
  sentiment, distance to the 200-week average (`market_screen.dart`).
- `StatementTone` has four values: `positive`, `warning`, `negative`,
  `neutral`. The difficulty scale gives `neutral` in both of its bands; the
  nodes statement is always `positive`.

## Options considered

### Where values and verdicts are computed

**A — In the app, written as a snapshot (chosen, maintainer decision 1).**
One implementation of every band, format and sentence, already tested.
The widget is a renderer and can be checked mechanically for having no
network access.

**B — In the widget, from the CDN and live APIs.** Each platform would
fetch, parse and classify on its own: three copies of every `BandScale`,
of `MoneyDisplay` and of the ARB copy, and three new network clients that
the gate cannot read. Rejected by decision 1.

### Storage and reload bridge

**A — `home_widget` on Android and iOS, a small channel of the app's own
on macOS (chosen).** `home_widget` writes to the platform store the
widget reads, asks the OS to redraw the widget, and hands a widget tap
back to Dart. It has no macOS implementation, so the macOS Runner gets
one method channel of its own (`bitcoindashboard/widget`) with the
same two calls: store the snapshot, reload the timelines. That is about
thirty lines of Swift around `UserDefaults(suiteName:)` and
`WidgetCenter.shared.reloadAllTimelines()`, behind `#available(macOS 11, *)`.

**B — The app's own channel on all three platforms.** No dependency, but
the Android half would rebuild what `home_widget` already maintains: the
`AppWidgetManager` broadcast, the launch intent that carries a tap back to
Dart, and the cold-start case of a tap. Rejected: more native code to own,
for a plugin that does nothing beyond storage and reload.

**C — `shared_preferences` from Dart.** It writes to a different file on
Android and to the standard `UserDefaults` on iOS, not the App Group the
widget extension can read, and it is on the gate's storage blocklist for
good reason. Rejected.

### Background refresh

**A — `workmanager`, running the Dart computation headless (chosen).**
One periodic task on Android (`androidx.work`) and on iOS
(`BGAppRefreshTask`), each starting a background Dart entry point that
computes the same snapshot the app writes.

**B — A periodic worker of our own in Kotlin and a `BGTaskScheduler`
handler in Swift.** `home_widget` already pulls in `androidx.work`, but
starting a headless Flutter engine, registering plugins in it and running
a Dart entry point is exactly the plumbing `workmanager` maintains.
Rejected.

**C — No background refresh.** The widgets would be current only while
the app runs, which is what macOS gets anyway (below). On a phone that
makes the Price widget stale within an hour of closing the app. Rejected
for Android and iOS.

### Android rendering

**A — `RemoteViews` with XML layouts (chosen).** An `AppWidgetProvider`
per widget and three layout files. It needs nothing in the app module's
Gradle build beyond what is there: no Compose compiler plugin, no Compose
version to keep in step with Kotlin.

**B — Jetpack Glance.** Its runtime arrives anyway as a transitive
dependency of `home_widget`, but writing Glance widgets means
`@Composable` code, which needs the Compose compiler plugin in the app
module and its version tied to the Kotlin version. Rejected as the option
that adds more to the build, for three fixed small layouts that need no
Compose feature.

### iOS minimum version

**A — Raise the iOS minimum to 14.0 with the iOS slice (chosen).** Both
plugins require it, and WidgetKit does too, so on iOS 13 there would be no
widget to serve anyway.

**B — Keep iOS 13 and bridge iOS with code of our own as on macOS.** It
would also mean a `BGTaskScheduler` handler and headless engine of our
own (see background refresh, B). Rejected: it keeps a version on which
the feature cannot exist, at the price of owning the code two maintained
plugins already provide.

The macOS minimum stays at 10.15: the macOS bridge is the app's own and
can be guarded by `#available`, and only the widget extension target is
built for macOS 11.

## Decision

### 1. The snapshot

One JSON document, stored as a string under the key
**`widget_snapshot_v1`**:

| Platform | Store | Written by |
|---|---|---|
| Android | `SharedPreferences` file `HomeWidgetPreferences` | `home_widget` |
| iOS | `UserDefaults(suiteName: "group.app.bitcoindashboard")` | `home_widget` |
| macOS | `UserDefaults(suiteName: "group.app.bitcoindashboard")` | the Runner's own channel |

The suffix `_v1` follows the Hive box names: a change the widget code of
an older build could not read gets a new key, not a new meaning under the
old one. App and widget ship in one bundle, so `schema` (below) guards
only against a store left behind by a different build; a widget that
reads a `schema` it does not know shows the no-snapshot state.

```json
{
  "schema": 1,
  "generatedAt": "2026-12-10T14:05:12Z",
  "locale": "en-US",
  "currency": "EUR",
  "theme": "system",
  "palette": {
    "light": { "surface": "#FFFFFF", "onSurface": "#221D17", "onSurfaceVariant": "#6E6759",
               "positive": "#37844C", "warning": "#955A00", "negative": "#BF3F29", "neutral": "#5B5752" },
    "dark":  { "surface": "#211D17", "onSurface": "#F6F3EE", "onSurfaceVariant": "#B3AA9C",
               "positive": "#3AA86F", "warning": "#D8A13A", "negative": "#E85D3A", "neutral": "#888070" }
  },
  "price": {
    "generatedAt": "2026-12-10T14:05:12Z",
    "staleAt": "2026-12-10T15:05:12Z",
    "title": "Price",
    "amount": "€94,210.00",
    "sourceLine": "Binance",
    "source": "binance",
    "observedAt": "2026-12-10T14:05:11Z",
    "staleLine": "Data from Dec 10, 14:05"
  },
  "market": {
    "generatedAt": "2026-12-10T14:05:12Z",
    "staleAt": "2026-12-11T16:05:12Z",
    "title": "Market",
    "staleLine": "Data from Dec 10, 14:05",
    "rows": [
      { "label": "Sentiment", "verdict": "Greed", "tone": "warning" },
      { "label": "200-week average", "verdict": "Usual premium", "tone": "positive" }
    ]
  },
  "network": {
    "generatedAt": "2026-12-10T14:05:12Z",
    "staleAt": "2026-12-10T16:05:12Z",
    "title": "Network",
    "staleLine": "Data from Dec 10, 14:05",
    "overall": { "verdict": "<NetworkOverall label for warning>", "tone": "warning" },
    "rows": [
      { "label": "Mempool and fees", "verdict": "Busy", "tone": "warning" },
      { "label": "Full nodes", "verdict": "Secure", "tone": "positive" }
    ]
  }
}
```

The example shows the shape in English, with copy the ARB files hold
today and colours from `AppColors`. The `NetworkOverall` words do not
exist yet (§2), and the wording of `staleLine` is the Android slice's
copy. The palette's colour per tone is what `AppColors.positiveFor`,
`warningFor`, `negativeFor` and `neutralFor` return for that brightness.

| Field | Type | Meaning |
|---|---|---|
| `schema` | int | `1`. |
| `generatedAt` | string, ISO 8601 UTC | When the document was last written. |
| `locale` | string, BCP 47 tag | The locale the strings were rendered in: the app language with the region its number format follows, as `Localizations.localeOf` gives it. |
| `currency` | string, ISO 4217 code | The selected fiat currency. |
| `theme` | `"system"` \| `"light"` \| `"dark"` | The app's theme setting. `system` follows the platform's appearance; the other two fix the palette. |
| `palette.light`, `palette.dark` | object of `#RRGGBB` strings | `surface`, `onSurface`, `onSurfaceVariant` and one colour per tone, copied from `AppColors` for that brightness. The data and stale states use no colour of their own (the no-snapshot state, §4, has no palette to use). |
| `<block>.generatedAt` | string, ISO 8601 UTC | When this block was computed. Blocks are written independently (§3). |
| `<block>.staleAt` | string, ISO 8601 UTC | `generatedAt` plus the block's threshold (§4). The widget compares it with the clock and does nothing else with time. |
| `<block>.title` | string | The widget's heading, localised. |
| `<block>.staleLine` | string | The sentence the stale state shows (§4), localised and already formatted. |
| `price.amount` | string | The price in the selected currency, formatted by `MoneyDisplay` in the app's locale. |
| `price.sourceLine` | string | The source the price screen names under its label, and for mempool.space how old its price was when read. The pair is not part of it: on the price screen it sits in the sentence under the amount (#229). |
| `price.source` | `"binance"` \| `"mempool"` | `PriceSource` of the tick. |
| `price.observedAt` | string, ISO 8601 UTC | `PriceTick.observedAt`. |
| `market.rows`, `network.rows` | array of `{label, verdict, tone}` | A statement's category label and verdict word, localised, and its `StatementTone` by name. Market: both statements in screen order. Network: the two most severe (§2). |
| `network.overall` | `{verdict, tone}` | The overall network verdict (§2). |
| `tone` | `"positive"` \| `"warning"` \| `"negative"` \| `"neutral"` | `StatementTone.name`. |

A block that has never been computed is absent. The Market and Network
widgets show **verdicts, not figures**, so CLAUDE.md §5's rule on bare
numbers does not arise there. The Price widget carries what the price
hero on the price screen carries — the amount and the line that says
where it comes from — and nothing beyond it.

Nothing in the snapshot identifies the device or the user. It holds the
three preferences the settings box already holds (`locale`, `currency`,
`theme`) and values the app already shows. The three preferences are
fields of their own, not only part of the rendered strings, because the
background run reads them back (§3).

### 2. The network combination

`combineNetworkVerdicts` in
`lib/features/network/domain/network_overview.dart` takes the six
statements' bands and returns the overall verdict and the two most
severe single verdicts. It is a pure function, unit-tested on its own.

- **Severity order:** `negative` > `warning` > `positive` > `neutral`.
  `neutral` ranks below `positive` because it states no judgement: the
  difficulty scale is `neutral` in both bands, so ranking `neutral` above
  `positive` would pin the overall verdict to `neutral` for good.
- **Overall tone:** the most severe tone across the six.
- **Overall verdict word:** a `NetworkOverall` enum with one value per
  tone, whose label resolves through `AppL10n` like every band key
  (CLAUDE.md §5). The copy is part of the Android slice's design.
- **The two rows:** the six sorted by severity, ties by the network
  screen's order — nodes, pool concentration, mempool and fees, hashrate
  trend, hashrate record, difficulty — and the first two taken.
- **All six or nothing.** The combination runs only when all six
  statements have data. An overall verdict over five statements would
  claim something about six. When one is missing, the network block is
  not rewritten and ages towards its threshold.

The same holds for the Market block: both statements, or no rewrite.

### 3. When the snapshot is written

**From the running app.** A `widgetSnapshotWriter` listens to the
providers that feed the three blocks (the live price, `moneyDisplayProvider`,
the two market providers, and the five network providers behind the six
statements — `networkHealthProvider` feeds both nodes and pools) and to
the settings.
It writes:

- once all of a block's inputs have data after the app starts;
- after each successful refresh of a provider that feeds a block;
- when the app resumes, once the resumed providers have answered;
- when the app goes to the background (`AppLifecycleState.hidden`), so
  the widget starts from the newest state the app had;
- when the language, currency or theme changes.

Writes merge per block: a block whose inputs failed keeps its previous
value, with its previous `generatedAt`. Writing and reloading happen at
most once a minute while the app is in the foreground, apart from the
background transition, which is always written. The live price, at 60 s,
is the fastest input.

**In the background, Android.** One `workmanager` periodic task,
**30 minutes**, constrained to a connected network. It starts a headless
Dart entry point that:

1. reads the stored snapshot; with none, it ends without a request —
   there is no language, currency or theme to render with before the app
   has run once;
2. takes `locale`, `currency` and `theme` from it and refreshes the
   blocks that are due — the price on every run, the network block once
   it is older than 45 minutes (about every second run), the market block
   once it is older than 12 hours;
3. uses the app's own providers and API clients, so it contacts only
   hosts the `app` component is listed for in `PRIVACY.md`;
4. opens **no Hive box.** Hive is not safe across isolates, and the app's
   isolate may hold its boxes open at the same moment. The run's
   `ProviderContainer` overrides the settings with the three values from
   the snapshot — `moneyDisplayProvider` otherwise reads them through
   `settingsControllerProvider` from the settings box — and fetches
   without the payload cache;
5. asks the OS to redraw the widgets, whether or not a block was
   refreshed, so a widget whose `staleAt` has passed is drawn stale.

**In the background, iOS.** The same task through `workmanager`'s
`BGAppRefreshTask`, earliest start 30 minutes. The OS decides whether and
when it runs; the widget must be correct when it never does.

**macOS.** No background refresh. The widget is current while the app
runs, and turns stale at `staleAt` after the app has quit.

### 4. Widget states

Every widget defines three, and only these:

| State | When | What it shows |
|---|---|---|
| No snapshot | No `widget_snapshot_v1`, an unknown `schema`, or no block for this widget | "Open the app once" and the widget's name, from the platform's own string resources in English and German, following the system language, in the platform's default widget background and text colours. These are the only native strings and colours: before the app has run, there is no snapshot to carry the app's language or palette, and this state draws no tone. |
| Stale | The clock is at or past the block's `staleAt` | The block's content with every tone drawn in the palette's `neutral` colour, and `staleLine` in the `warning` colour — as the app drops a reading's live claim and adds a warning notice when its payload has aged. |
| Data | Before `staleAt` | The block's content, each tone in its own palette colour. |

**Thresholds**, as Dart constants next to the writer:

| Widget | Stale after | Why |
|---|---|---|
| Price | 1 hour | Set by the reader, not by the cadence: an hour-old price is no longer "the price". Refreshed on every 30-minute run, so one missed run brings it to the edge and two take it past. |
| Market | 26 hours | Both inputs move once a day; the same 26 hours the app allows the network health document (`stalePayloadAge`). Refreshed after 12 hours, so one missed refresh still leaves it current. |
| Network | 2 hours | Its fastest inputs move by the minute, but its bands move over hours. Refreshed after 45 minutes, about hourly, so one missed refresh still leaves it current. |

**The stale line states a moment, not an age.** `staleLine` says when the
data is from ("Data from Dec 10, 14:05"), formatted by the app in its own
locale. A relative age ("3 hours ago") would have to be recomputed by the
widget as time passes, and the platforms' relative-time formatters
(`Text(_:style: .relative)`, `DateUtils.getRelativeTimeSpanString`) speak
the system language, which need not be the app's. A moment stays true
without recomputation.

Flipping from data to stale needs no app. WidgetKit gets a timeline with
a second entry at `staleAt`, and redraws at that moment. An Android
`AppWidgetProvider` builds its `RemoteViews` only in `onUpdate`, where it
compares `staleAt` with the clock; `onUpdate` comes from each background
run (step 5 above) and from `updatePeriodMillis`, 30 minutes, the shortest
period Android honours. A widget can therefore look current up to 30
minutes past its `staleAt` on Android — about 90 minutes after the last
price write in the worst case. Scheduling an exact alarm at `staleAt`
would close that gap at the cost of the exact-alarm permission; rejected
for a widget.

### 5. Tapping a widget

Each widget opens the app on its section. The tap carries
`bitcoindashboard://widget/<section>?homeWidget`, where `<section>` is
`price`, `market` or `network`; `homeWidget` is the query item by which
`home_widget` recognises a widget URL on iOS. The app maps the path
segment to the `NavSection` of that id and navigates to its `location`
with `go_router`.

The app accepts only those three segments, and only for a section with a
shipped slice. Anything else opens the app where it would have opened
anyway: a registered URL scheme is an entry point any other app can
call, and nothing it carries is read beyond the segment.

### 6. Dependencies

| Package | Platforms | Why it is acceptable under §1 |
|---|---|---|
| `home_widget` | Android, iOS | Stores into the platform store the widget reads and asks the OS to redraw. No host, no networking API, no analytics. Its `path_provider` and `path_provider_foundation` dependencies serve image rendering, which this app does not use. |
| `workmanager` | Called on Android and iOS; its federated packages are also built into macOS, Linux and web, where the app never calls it | Schedules the background task and starts the headless Dart entry point. No host, no networking API, no analytics in any of its five packages. |

Both are added to `pubspec.yaml` by the Android slice. `path_provider`
stays out of the direct dependencies; the gate's rule against it is
unchanged. The app calls `workmanager` only behind a platform check for
Android and iOS.

### 7. Privacy Gate and `PRIVACY.md`

Changed in the Android slice, in the same pull request as the code, and
never by loosening a check (CLAUDE.md §1):

- **A listed store.** `PRIVACY.md` gets a second table under "What stays
  on the device", between `<!-- widget-stores:begin -->` and
  `<!-- widget-stores:end -->`: one row per key, with the platform stores
  above and exactly what the snapshot holds. "What never happens" gains
  the background refresh: on Android and iOS the app contacts its listed
  hosts while it is closed, at most every 30 minutes, for nothing but
  this snapshot.
- **The persistence check learns the store kind.** A call that writes
  through `home_widget` (`HomeWidget.saveWidgetData`) or through the macOS
  channel names a key; the gate fails when that key is not a listed one,
  and fails on `home_widget` or the channel name imported or named
  anywhere outside `lib/features/widgets/`, the feature that holds the
  snapshot writer, the tap handling and the background entry point. Every
  other non-Hive persistence keeps failing as today.
- **The App Group is named, not contacted.** `group.app.bitcoindashboard`
  is a dotted literal the host check reads as a host, in Dart
  (`HomeWidget.setAppGroupId`) and in the iOS and macOS widget sources.
  It gets a row in the existing "Named, never contacted" table for `app`
  and the two widget components, which is what that table is for. The
  channel name `bitcoindashboard/widget`, the key, the tap URI and the
  widget kinds (`PriceWidget`, `MarketWidget`, `NetworkWidget`) contain
  no dot, so the host check does not read them as hosts; they were chosen
  that way.
- **A fourth check: widget sources.** It reads
  `android/app/src/main/kotlin/app/bitcoindashboard/widget/`,
  `ios/BitcoinDashboardWidget/`, `macos/BitcoinDashboardWidget/` and the
  macOS Runner's bridge file — each a component of its own for the
  "Named, never contacted" table — with the source scanner extended to
  Kotlin and Swift string literals, and fails on:
  - a literal with a network scheme (`http`, `https`, `ws`, `wss`, `ftp`),
    or one the host check reads as a host and the named-only table does
    not list for that component — the tap URI above is neither;
  - a networking API: `URLSession`, `URLRequest`, `NSURLConnection`,
    `NWConnection`, `import Network` in Swift; `HttpURLConnection`,
    `java.net.URL`, `java.net.Socket`, `okhttp3`, `retrofit2`, `ktor`,
    `com.android.volley` in Kotlin;
  - a write to the store from widget code (`SharedPreferences.Editor`,
    `.edit()`, `UserDefaults` `set`);
  - on macOS, a `com.apple.security.network.client` entitlement in the
    widget extension's entitlements file.

  A path from the list that does not exist yet is skipped; once the
  platform slice creates it, it is read.

### 8. Platform prerequisites

- **Android:** none beyond the repository.
- **iOS:** the paid Apple Developer Program, and the App Group
  `group.app.bitcoindashboard` registered for the app's identifier and the
  widget extension's. Both are maintainer tasks and prerequisites of the
  iOS issue. The iOS slice raises the minimum to 14.0 in the Xcode
  project, `README.md` and CLAUDE.md §2.
- **macOS:** the same membership and App Group registration as for iOS,
  and the widget extension target built for macOS 11. Prerequisites of
  the macOS issue. The macOS slice verifies that the `group.`-prefixed
  identifier is accepted for a Developer ID–signed app distributed outside
  the Mac App Store; Apple has required the Team-ID-prefixed form
  (`<Team ID>.app.bitcoindashboard`) there. If it still does, the macOS
  suite name is that form, and its row in the "Named, never contacted"
  table changes with it; the key and the snapshot are unchanged.

## Consequences

**Positive**

- One implementation of every verdict, format and sentence. The widgets
  cannot disagree with the screens, because they print what the screens
  computed.
- No new host and no new network client. Whether a widget can reach the
  network is checked by the gate, not argued in review.
- The snapshot is listed field by field in `PRIVACY.md` and holds nothing
  the settings box and the screens do not already hold.

**Negative / risks**

- **iOS 13 support ends** with the iOS slice.
- **Background requests while the app is closed** on Android and iOS: up
  to 48 runs a day, each a few requests to hosts already listed. It is
  stated in `PRIVACY.md`, and a run that finds no snapshot sends nothing.
- **iOS freshness is the OS's choice.** A widget can sit in the stale
  state for hours on a device that rarely grants background time. The
  stale state says so; nothing more can be done without a push channel,
  which §1 rules out.
- **The macOS widget is only as fresh as the last app run.**
- **Android turns a widget stale late:** up to 30 minutes after its
  `staleAt` when no background run comes in between (§4).
- **A few native strings** — "Open the app once" and the widget names in
  the widget gallery — exist in platform resource files in English and
  German, outside the ARB files, and follow the system language.
- **The palette is a copy.** `AppColors` is written into every snapshot,
  so a token change reaches the widgets on the next write, not at build
  time. The writer's test compares the palette with `AppColors`.
- **Two plugins** whose native halves the gate does not read. Their
  sources were checked for hosts and networking APIs at the versions
  above; a version bump is a dependency change reviewed like any other.

## Open questions

- [ ] The copy of the `NetworkOverall` verdict words and each widget's
      layout. Decided by the Android slice's design, in the Android
      implementation issue opened after this ADR is merged (#232,
      decision 4).
