# Bitcoin Dashboard

Live BTC prices, on-chain metrics, multilingual news, and price models for macOS, Windows, iOS, Android, and Linux.

> **No login. No tracking. No ads. Open source.**

Bitcoin Dashboard reads market data, mempool state, sentiment, and curated news directly on your device — no account, no analytics, no server holding your data.

---

## Features

- **Live Price** — Real-time BTC price via Binance public API (mempool.space
  where Binance is unavailable), naming its source, in the currency
  you picked, with what one unit of it buys in sats
- **On-Chain Metrics** — Mempool, fees, hashrate, difficulty via mempool.space
- **Network Health** — How many reachable full nodes carry the network and how
  concentrated mining is, each with the sentence that reads it, via BTC Nodes
  and mempool.space
- **Fear & Greed Index** — Which of the five sentiment bands today's score
  falls in and how the last 30 days ran, with the sentence that reads it, via
  alternative.me
- **Price History** — Charts for 1D / 1W / 1M / 3M / 1Y timeframes
- **Market Snapshot** — How far below its all-time high the price stands, and how
  much of the crypto market Bitcoin holds, each with the sentence that reads it
- **Multilingual News** — the latest Bitcoin headlines from public RSS feeds in the app's language (EN, DE), each with source, age and the tone of its wording, opening in the system browser; 13 more languages planned (ES, PT-BR, FR, IT, JA, KO, ZH, TR, …)
- **Currency Conversion** — ~30 fiat currencies via daily ECB reference rates,
  applied on the device; where a rate is unavailable amounts stay in the currency
  the source publishes and the screen says so
- **Prognosis Models** — Stock-to-Flow and additional valuation models *(roadmap)*
- **Dark & Light Mode** — Native theme support on all platforms
- **Settings on Every Screen** — Language, appearance and currency behind the gear in the screen header; on macOS also via ⌘,
- **Privacy First** — No account, no tracking, no analytics; settings stay on device

---

## Screenshots

> *Coming soon*

---

## Tech Stack

### Application

| Area | Technology |
|---|---|
| Framework | Flutter / Dart 3 |
| Charts | fl_chart |
| HTTP | dio |
| Local Cache | Hive (`hive_ce`) |
| State Management | Riverpod |
| Routing | go_router |

### Backend (Serverless, no origin server)

| Component | Technology |
|---|---|
| Batch data pipelines | Cloudflare Workers (JS cron triggers) |
| Storage | Cloudflare R2 (static JSON objects) |
| Delivery | Cloudflare CDN (`data.bitcoin-dashboard.app`) |
| Deploy automation | GitHub Actions → Wrangler |

Live data (price, mempool, fees, sentiment) is fetched **directly** by the app from public APIs — there is no API server in between. Aggregated and rate-limited sources (price history, FX rates, news, network stats) are produced by Cloudflare Workers on a cron schedule and published as static JSON to R2.

Deploying a Worker, checking a payload after a deploy, telling a Worker failure from an upstream outage, and rotating the secrets are covered in the [operations runbook](docs/runbook.md). Merging a Worker change does not deploy it.

---

## Supported Platforms

| Platform | Minimum Version |
|---|---|
| macOS | 10.15+ (Catalina) |
| Windows | 10+ |
| iOS | 13+ |
| Android | 7.0+ (API 24) |
| Linux | ✓ |

---

## Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (3.41+)
- Dart 3.11+
- Node.js 24+ — only if you work on the Cloudflare Workers in `workers/`

Verify your setup before the first run:

```bash
flutter doctor
```

### Clone & install

```bash
git clone https://github.com/Lixold/bitcoin-dashboard.git
cd bitcoin-dashboard
flutter pub get
```

`flutter pub get` also (re)generates the localisation classes under
`lib/l10n/generated/` via `gen-l10n` — no extra step needed.

### Run in a browser (Chrome) — fastest path

No Xcode or Android SDK required. This is the recommended way to try the
app or iterate on UI changes; it works on any host that has Chrome.

```bash
flutter run -d chrome
```

The dev build hot-reloads on save (press `r` in the terminal for a hot
reload, `R` for a hot restart). To produce a release build that you can
serve from any static host:

```bash
flutter build web --release
# Output: build/web/  — point any static webserver at this directory
```

> Web is supported as a **development and preview target**. The shipped
> product is the native app (macOS / Windows / iOS / Android / Linux);
> see [Supported Platforms](#supported-platforms) above.

### Run on native targets

Each native target needs its own platform toolchain in working order —
`flutter doctor` will tell you which ones are ready:

```bash
flutter run -d macos        # requires a working Xcode + CocoaPods
flutter run -d ios          # requires Xcode + an iOS simulator or device
flutter run -d android      # requires Android Studio + an emulator or device
flutter run -d windows      # Windows host only
flutter run -d linux        # Linux host only
```

List the devices/targets that Flutter currently sees:

```bash
flutter devices
```

---

## Project Structure

```
bitcoin-dashboard/
├── lib/                       # Flutter app source
│   ├── features/              # Feature modules (price, settings, shell, …)
│   ├── core/                  # Shared HTTP client, theme, utilities
│   ├── l10n/                  # ARB localisation files + generated classes
│   └── main.dart
├── workers/                   # Cloudflare Workers (cron-triggered fetchers)
│   ├── _shared/               # Shared helpers (lib.js, news_pipeline.js,
│   │                          # weekly_closes.js)
│   ├── cron-history/          # CoinGecko → history-*.json + market.json;
│   │                          # mempool.space → history-ALL.json (daily)
│   ├── cron-fx-rates/         # ECB → fx-rates.json (daily)
│   ├── cron-news-en/          # RSS EN → news-en.json
│   ├── cron-news-de/          # RSS DE → news-de.json
│   └── cron-network-stats/    # BTC Nodes + mempool.space → network-health.json
├── tools/                     # Repository tooling: CDN watchdog, privacy
│                              # gate, release tools (changelog, notes),
│                              # one-off seed of history-ALL.json,
│                              # platform icons from the brand mark
├── docs/                      # Requirements, feature notes, roadmap, ADRs
├── .github/workflows/         # CI (format, analyze, test, builds, workers),
│                              # manual Worker deploys, tag-driven releases
└── test/                      # Unit & widget tests, mirroring lib/
```

Contributor and coding-agent notes — conventions, workflow, and the
checks a PR has to pass — live in [CLAUDE.md](CLAUDE.md). What the product
is meant to do, how it is built and what comes next is in [docs/](docs/README.md):
the [product overview](docs/product/overview.md), the
[requirements](docs/product/functional-requirements.md), the
[system overview](docs/architecture/system-overview.md), the
[roadmap](docs/product/roadmap.md) and the [ADRs](docs/adr/README.md).

---

## Data Sources

| Data | Source | How |
|---|---|---|
| Live BTC Price | Binance Public API, mempool.space as fallback | App fetches directly |
| Mempool / Fees / Hashrate | mempool.space | App fetches directly |
| Fear & Greed Index | alternative.me | App fetches directly |
| Price History | CDN `/data/history-{range}.json` | Cloudflare Worker → CoinGecko |
| Market Snapshot | CDN `/data/market.json` | Cloudflare Worker → CoinGecko |
| FX Rates (~30 currencies) | CDN `/data/fx-rates.json` | Cloudflare Worker → ECB XML |
| News (EN, DE today) | CDN `/data/news-{lang}.json` | Cloudflare Worker → RSS |
| Network Health | CDN `/data/network-health.json` | Cloudflare Worker → BTC Nodes + mempool.space |
| Prognosis Models *(roadmap)* | CDN `/data/prognosis-{model}.json` | Cloudflare Worker |

Currency conversion is performed **client-side**:
`price_local = price_usd × fx_rates["USD"][selected_currency]`

---

## Releases

Releases are cut from `main` by the maintainer and published on GitHub
Releases. The first test versions go to invited testers on Android, then on
iOS, through the test channels of the stores: the *Android Build* workflow builds
the signed bundle, iOS is not built yet. The release workflow below builds
macOS only
([distribution](docs/deployment/distribution.md),
[ADR-0008](docs/adr/0008-release-process.md)).

### Version scheme

The version lives in one place: `version:` in [`pubspec.yaml`](pubspec.yaml),
written `MAJOR.MINOR.PATCH+BUILD`. A release is tagged `vMAJOR.MINOR.PATCH`.

| Part | Raised when a release … |
|---|---|
| `MAJOR` | breaks something a user already has: settings or cached data that are not carried over, a minimum OS version raised, a section removed |
| `MINOR` | adds something a user can see — a `feat` or `slice` commit since the last release |
| `PATCH` | only fixes, speeds up or reverts what was there — `fix`, `perf` and `revert` commits |
| `BUILD` | always — with every release and every store upload, never reset. It is the build number macOS, iOS and Android require to rise with every upload. A convention: no tool checks it yet |

While `MAJOR` is `0` the app is in initial development: a breaking change
raises `MINOR`, and every release is marked as a pre-release. `1.0.0` is the
first public launch (phase 5 of the [roadmap](docs/product/roadmap.md)).

### Changelog

[`CHANGELOG.md`](CHANGELOG.md) is generated from the Conventional Commits on
`main` and never edited by hand. Each release is the commits between its tag
and the previous one: `feat` and `slice` under *Features*, `fix` under
*Fixes*, `perf` and `revert` under their own headings, and anything marked
breaking (`type!:` or a `BREAKING CHANGE:` footer) on top. `chore`, `ci`,
`docs`, `test`, `refactor`, `style` and `build` change nothing a user sees
and are left out. The release workflow regenerates the file from the tags
and refuses to build when the committed one differs. A breaking change is
listed both on top and under its own section.

### Cutting a release

1. Open a release pull request from `main` (branch `chore/release-X.Y.Z`):
   raise `version:` in `pubspec.yaml` by the scheme above, then run

   ```bash
   node tools/release/changelog.js --release
   ```

   and commit both files as `chore(release): X.Y.Z`. Merge it only when
   nothing else has merged into `main` since `--release` ran, and keep every
   other commit on the release branch a `chore` — the changelog is generated
   from exactly that history.
2. Tag the merge commit and push the tag:

   ```bash
   git tag vX.Y.Z <merge commit> && git push origin vX.Y.Z
   ```

3. The [`Release`](.github/workflows/release.yml) workflow checks the tag
   against `pubspec.yaml` and `CHANGELOG.md`, builds the macOS app, and
   drafts a GitHub release with `bitcoin-dashboard-X.Y.Z-macos.zip`, its
   `.sha256` checksum, and release notes taken from the changelog.
4. Read the draft, then publish it.

If the workflow stops at the check, delete the tag
(`git push origin :refs/tags/vX.Y.Z`), fix the release pull request, and tag
again.

### Dry run

The same workflow can be started by hand, to find a defect in it before a
release depends on it: **Actions → Release → Run workflow**, on `main`. A dry
run builds and packages the macOS app and writes the notes under the version
in `pubspec.yaml`, then leaves `bitcoin-dashboard-X.Y.Z-macos.zip`, its
`.sha256` and `notes.md` as the `release-macos` artifact of the run for seven
days. It needs no tag and does not compare `CHANGELOG.md` with the tags, and it
cannot create, change or publish a GitHub release: the job that does runs only
on a pushed tag, so a dry run does not exercise that last step.

### Unsigned macOS builds

The macOS builds are **not signed with an Apple Developer ID and not
notarised**; signing is open work. macOS refuses to open them at first. Open
the app once, then choose **Open Anyway** under **System Settings → Privacy &
Security** (on macOS 14 and earlier: Control-click the app and choose
**Open**). Every release's notes repeat these steps and carry the checksum to
compare the download against (`shasum -a 256 <file>`).

---

## Contributing

Contributions are welcome! Please open an issue first to discuss what you'd like to change.

Read [CLAUDE.md](CLAUDE.md) before you start — it covers the project
conventions, the vertical-slice workflow, and the checks every PR has
to pass.

1. Fork the repository
2. Create a branch (`git checkout -b feat/amazing-feature`) — `main` is protected
3. Run the pre-flight locally: `dart format .`, `flutter analyze`,
   `flutter test` (plus `npm --prefix workers test` for Worker changes)
4. Commit using [Conventional Commits](https://www.conventionalcommits.org/)
   (`git commit -m 'feat(price): add amazing feature'`)
5. Push the branch and open a Pull Request; all required CI checks must be green

---

## License

This project is licensed under the **MIT License** — see [LICENSE](LICENSE) for details.

---

## Privacy

Bitcoin Dashboard does **not** collect, store, or transmit any personal data. All settings are stored locally on your device.

[PRIVACY.md](PRIVACY.md) lists every host the app and its Workers contact and why, what stays on the device, and what never happens.

---

*Built with ❤️ for the Bitcoin community.*
