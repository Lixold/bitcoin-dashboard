# ADR-0001 — Flutter as the cross-platform tech stack

- **Date:** 2026-05-06
- **Status:** Accepted (amended 2026-11-22 for the minimum versions, 2026-11-23 for the local store)
- **Decider:** Lixold

## Context

Bitcoin Dashboard ships as a native application on macOS, Windows, iOS,
and Android (Linux as a bonus target). All platforms are served from a
single codebase. The product is free of charge, so the framework must be
free of licence cost. There is no backend the app needs to talk to other
than public APIs; data visualisation (interactive charts) is a central
feature.

**Core requirements**

- Single codebase for macOS, Windows, iOS, Android (+ optional Linux)
- First-class support for interactive charts
- No licence cost
- Active community, long-term support
- Production-ready on every target platform

## Options considered

### Option A — Flutter (Dart) — chosen

Google's cross-platform framework with its own rendering engine
(Impeller).

- All five target platforms production-ready
- Flutter 3.41 / Dart 3.11 (Feb 2026) — current and stable
- Impeller engine: consistent 60/120 FPS, no shader jank
- fl_chart: solid free chart library for fintech use cases
- Largest cross-platform community (~46 % share)
- BSD-licensed (fully free of charge)
- Dart is quick to pick up for any developer with C-family or TypeScript
  background

Trade-offs: bundle size of ~15–20 MB because the rendering engine ships
with the app; Dart is less common than TypeScript/JavaScript.

### Option B — Tauri v2 (Rust + WebView)

Desktop-first, mobile stable since October 2024.

- Very small bundle (~2–10 MB), low RAM footprint
- All web chart libraries available

Trade-offs: mobile parity is still incomplete (not every plugin is
available on iOS/Android); native features require Rust expertise;
smaller community than Flutter.

### Option C — React Native + Expo (rejected)

JavaScript/TypeScript, mobile-first. Desktop (macOS, Windows) is only
reachable via Electron or Tauri, which would force a multi-framework
setup. Rejected for missing native desktop coverage.

## Decision

**Flutter** is the chosen tech stack.

It is the only framework that covers all five target platforms in a
production-ready state without licence costs. The fl_chart library
covers the chart requirements fully, and the large community secures
long-term support.

## Conventions

| Area | Choice |
|---|---|
| Language | Dart 3.11 |
| State management | Riverpod (classical API, no codegen in MVP) — see [ADR-0004](0004-state-management-riverpod.md) |
| Charts | fl_chart (MIT) |
| HTTP | dio |
| Local cache & settings | Hive, as the maintained fork `hive_ce` + `hive_ce_flutter` — one box for settings, one for cached payloads; see the amendment below |
| Static analysis | `flutter_lints`, `riverpod_lint`, `analysis_options.yaml` with `strict-casts` + `strict-inference` + `strict-raw-types` |
| Internationalisation | `flutter_localizations` + `intl` + ARB files via `gen-l10n` (configured in `l10n.yaml`) |
| Minimum versions | macOS 10.15, Windows 10, iOS 13, Android 7.0 (API 24) — see the amendment below |
| Web | Internal development target only, not a release target |

*Amended 2026-11-22 (#128).* The minimums were first written as macOS 13,
iOS 16 and Android 9 (API 28), while the platform projects kept Flutter's own
minimums: `MACOSX_DEPLOYMENT_TARGET = 10.15`, `IPHONEOS_DEPLOYMENT_TARGET =
13.0` and `minSdk = flutter.minSdkVersion`, which resolves to API 24 on the
pinned Flutter 3.41.9. Nothing in the stack needs the higher numbers, so the
documentation now follows the projects rather than the other way round.
Android's minimum is pinned as `minSdk = 24` in `android/app/build.gradle.kts`
so that a Flutter upgrade cannot move it without a change here.

*Amended 2026-11-23 (#139).* `hive` 2.2.3 and `hive_flutter` 1.1.0 have had
no release since 2022. The store is now `hive_ce`, a maintained community
fork with the same API, the same binary frame format and the same box file
names, and `hive_ce_flutter`, whose `initFlutter()` resolves the same
application documents directory. Box files an installed copy wrote with
`hive` 2.2.3 open unchanged, so settings and cached payloads survive the
update; the storage tests read files captured from `hive` 2.2.3 to keep it
that way. `hive_ce_flutter` 2.4 and later require Flutter 3.44, so the
pinned Flutter 3.41.9 resolves 2.3.4; it moves with the next Flutter pin.
`shared_preferences` for settings plus a file cache was the alternative; it
would replace one store with two and need a migration for settings, for no
gain over a fork that reads the existing files.

## Consequences

**Positive**

- A single codebase covers all platforms
- No platform-specific UI implementations needed
- Strong ecosystem for charts, local data, HTTP, state management

**Negative / risks**

- Bundle size around 15–20 MB (acceptable for a dashboard application)
- macOS / Windows App Store submissions require platform-specific build
  configuration

## Open questions

- [ ] App signing: set up an Apple Developer account (99 USD/year)
