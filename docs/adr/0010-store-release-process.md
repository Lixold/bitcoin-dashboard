# ADR-0010 — Store release process: iOS and Android through the stores, driven by the release tag with fastlane

- **Date:** 2026-12-29
- **Status:** Accepted
- **Decider:** Lixold
- **Related:** [ADR-0008](0008-release-process.md) (version, changelog, tag);
  [distribution](../deployment/distribution.md); issue #202 (decisions of
  2026-11-24; test builds by hand added 2026-12-29)

## Context

ADR-0008 defines an internal release: a `vX.Y.Z` tag drafts a GitHub release
with an unsigned macOS zip. The app is meant to reach its readers on phones,
through the App Store and Google Play, and nothing defines that path. The
first test versions go to invited testers on Android, then on iOS.

Constraints:

- **Actions run under an allow-list** (CLAUDE.md §6), so a tool that needs a
  new action needs a settings change first.
- **No telemetry** (CLAUDE.md §1), which includes the tools that build the app.
- **Both stores require signing material** and an API credential, which belong
  to the maintainer.
- **Google holds back new personal accounts.** A personal Play developer
  account created since November 2023 gets production access only after a
  closed test with at least 12 testers over 14 continuous days.

## Options considered

### Option A — fastlane, called from the release workflow

One lane per platform for signing, upload, store texts and submission. Covers
both stores, runs through Bundler on the runner image's Ruby and needs no new
action. Reports usage by default, so that has to be switched off. Adds a
locked set of Ruby dependencies.

### Option B — a marketplace action per store

Less setup, but each action is a new allow-list entry and a third party that
handles the signing and upload credentials.

### Option C — scripts against the two store APIs

No dependency, but the upload, processing and submission steps of two APIs
would be written and maintained here.

### Option D — upload by hand

No credentials in CI, but every release repeats the steps by hand, and what is
uploaded is no longer tied to a tag. Kept only for the first test builds
(below).

## Decision

**Option A.**

### Channels

| Platform | Channel | Format |
|---|---|---|
| iOS | App Store, TestFlight first | IPA |
| Android | Google Play, test tracks first | AAB signed with the upload key (Play App Signing) |
| macOS | GitHub Releases | zip; Developer ID signed and notarised with #190 |
| Windows, Linux | GitHub Releases | decided in #191 |

There is no Android APK on GitHub Releases. The Mac App Store and the
Microsoft Store are out of scope until a later decision.

### One tag drives every channel

1. **Gate.** The checks of ADR-0008 run unchanged.
2. **Approval.** The store jobs run in the GitHub environment `production`. The
   maintainer's approval of the deployment is the one human gate.
3. **iOS.** Build, sign, upload to App Store Connect, distribute to TestFlight,
   submit for App Review, release automatically once approved.
4. **Android.** Build the AAB, sign it with the upload key, upload it to Google
   Play and release it on the configured track. The track is a workflow
   setting changed by pull request: `internal` first, `production` later.
   Until Google grants production access it stays on `internal` or `closed`.
5. **Desktop.** The GitHub draft release of ADR-0008, plus the platforms of
   #191.

**The first Android test builds are uploaded by hand** (added 2026-12-29, not in
the decisions of 2026-11-24). They are signed bundles built from `main` without
a tag, uploaded to the internal test track in the Play Console. This ends when
the automatic upload exists, which needs the app record and its API credential
first.

### fastlane

- **Lanes** live under `fastlane/`, one per platform. The Ruby dependencies are
  pinned in a committed `Gemfile.lock`, and lanes run as
  `bundle exec fastlane …`.
- **No usage reports, no update check.** `FASTLANE_OPT_OUT_USAGE=YES`,
  `FASTLANE_SKIP_UPDATE_CHECK=1` and `FASTLANE_HIDE_CHANGELOG=1` are set for the
  whole workflow, not per step. The pull request that adds the `Gemfile.lock`
  also documents them in `PRIVACY.md` and extends the Privacy Gate to read that
  file against its blocklist.
- **No `fastlane match`.** It needs a second store of signing material. iOS
  signs with an App Store Connect API key, the distribution certificate and
  the profile, held as secrets of `production`.
- **CI hosts are not app hosts.** The release jobs talk to App Store Connect
  and the Google Play Developer API. The app does not, so ADR-0002 and the
  allowlist in `PRIVACY.md` are unaffected.

### Version

`version: X.Y.Z+N` in `pubspec.yaml` stays the only place the version is
written. `N` is the store build number (`CFBundleVersion`, `versionCode`) and
rises with every upload to either store, including a second upload of the same
version. That replaces "by one with every release" in ADR-0008. The release
pull request raises it, and a check in `tools/release/` refuses a tag whose `N`
is not greater than the previous tag's.

A further test build of the same version needs only a higher `N` on `main`. A
tagged version is never built twice: a tagged build that a store rejects is
followed by a new patch version with its own tag.

### Store listing

- **Texts** (name, subtitle, description, keywords, release notes) live in
  `fastlane/metadata/` in English and German and change by pull request.
- **Release notes** come from the changelog section the GitHub release uses.
- **Privacy declarations match `PRIVACY.md`:** "Data Not Collected" at Apple, no
  data collected or shared at Google. `PRIVACY.md` changes first.

## Consequences

**Positive**

- One tag, one approval, and every store release is built from that tag.
- No new action, and CI holds signing material only in the `production`
  environment.
- Store texts are reviewed and versioned like other copy.

**Negative / risks**

- Ruby and its gems join the toolchain and need updates.
- fastlane's opt-out is a setting of a third-party tool. A renamed variable
  would switch reporting on again, which the Privacy Gate cannot see.
- A review can reject a build after the tag exists. The fix is a new
  patch version.
- The signing secrets and store credentials expire and have to be renewed.

## Open questions

- [ ] Where the public privacy policy that both stores require is hosted:
      decided with the store listing.
- [ ] How the store screenshots are produced: decided in its own issue.
