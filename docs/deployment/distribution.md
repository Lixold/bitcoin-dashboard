# Distribution

How the app reaches its users, per platform. The launch itself is phase 5 of
the [roadmap](../product/roadmap.md).

## Channels

| Platform | Channel | Format | Notes |
|---|---|---|---|
| macOS | Mac App Store | App Store package | Paid Apple Developer Program; notarisation required |
| macOS | GitHub Releases | DMG | Direct download, free |
| Windows | Microsoft Store | MSIX package | Free |
| Windows | GitHub Releases | Installer or portable EXE | Free |
| iOS | App Store | App Store package | Paid Apple Developer Program; TestFlight for beta |
| Android | Google Play | AAB | One-time registration fee |
| Android | GitHub Releases | APK | Sideloading |
| Linux | GitHub Releases | AppImage or Flatpak | No store needed |

Web is a development and preview target and is not distributed
([CLAUDE.md §2](../../CLAUDE.md)).

## Notes

- One Apple Developer Program membership covers macOS and iOS. Google Play is a
  one-time fee.
- A free start is possible: publish first through GitHub Releases, which needs
  no store account.

## Application id

Every platform uses the same id, **`app.bitcoindashboard`**: the reverse domain
of `bitcoin-dashboard.app`, without the hyphen because Android package segments
do not allow one (#127). It is the Android `applicationId` and `namespace`, the
iOS and macOS bundle identifier and the Linux GTK application id; the test
targets on iOS and macOS use `app.bitcoindashboard.RunnerTests`. The Dart package
name `bitcoin_dashboard` and the binary name are not store ids and stay as they
are.

A store fixes the id at the first upload, so it does not change after that. On a
device, a different id is a different app: an install built before the id was
settled does not update to one built after it, and starts with empty settings.

## Android signing

Google Play uses **Play App Signing**: Google holds the key that signs what users
install, and this project holds only the **upload key**, which signs the bundle
uploaded to the Play Console. A lost or leaked upload key is not the end of the
app: the account owner requests an upload key reset on the *App integrity*
page of the Play Console, registers the certificate of a new upload key, and
uploads with it once Google has applied the reset.

- **The keystore** is a PKCS12 file with the alias `upload`; store and key
  password are the same, because PKCS12 keeps no separate key password. It is
  generated with the JDK's `keytool`:

  ```bash
  keytool -genkeypair -v -keystore ~/upload-keystore.jks -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 10000 -alias upload
  ```

- **The backup** is the maintainer's password manager, which holds the keystore
  file and its password and is the only copy outside the machines that build. The
  keystore is never committed: `*.jks`, `*.keystore` and `key.properties` are
  ignored in `android/`.
- **Gradle reads the key** from `android/key.properties`, with the keys
  `storeFile` (absolute, or relative to `android/`), `storePassword`, `keyAlias`
  and `keyPassword`; [`android/key.properties.example`](../../android/key.properties.example)
  shows the format. A release build (`flutter build appbundle`,
  `flutter build apk --release`, `flutter run --release`) without a complete
  file stops before any task runs and names the file. There is no fallback to the debug key. Debug builds do
  not read the file, so the pull-request build in CI needs no secret.
- **In CI** the key lives in the GitHub environment `production`, which holds
  every deploy and signing secret of the project: it requires the maintainer's
  approval and admits only `main` and `v*` tags
  ([runbook](../runbook.md), section 6). The release job writes
  `android/key.properties` and the keystore from four environment secrets:

  | Secret | Content |
  |---|---|
  | `ANDROID_UPLOAD_KEYSTORE_BASE64` | the keystore file, Base64-encoded |
  | `ANDROID_UPLOAD_KEYSTORE_PASSWORD` | the store password |
  | `ANDROID_UPLOAD_KEY_ALIAS` | `upload` |
  | `ANDROID_UPLOAD_KEY_PASSWORD` | the key password, the same as the store password |

  The passwords are plain ASCII: Gradle reads the file as Latin-1. The job that
  reads the secrets is described in the next section. The automatic upload to
  Google Play is open work (#202).

### Building a signed bundle

[`android_build.yml`](../../.github/workflows/android_build.yml) builds the
signed bundle for a Google Play test track. It needs the four secrets above.

1. Actions tab: *Android Build* → *Run workflow* → branch `main`.
2. Approve the pending deployment (*Review deployments*).
3. Download the `android-bundle` artifact from the run's page and unzip it. It
   holds the `.aab` and its `.sha256`, and is kept for seven days. The
   repository is public, so anyone signed in to GitHub can download it too; it
   contains no secret.
4. Upload the `.aab` in the Play Console, under *Testing → Internal testing*.

Google Play accepts each build number once: raise the number after the `+` in
`version:` in [`pubspec.yaml`](../../pubspec.yaml) before the next upload.

## Build and release automation

Continuous integration builds the app for all five native targets (Linux,
Windows, macOS, Android, iOS) on every pull request. That is a compile check:
it does not sign, package or publish anything
([`ci.yml`](../../.github/workflows/ci.yml), [CLAUDE.md §6](../../CLAUDE.md)).

Releases are built by the tag-driven
[`release.yml`](../../.github/workflows/release.yml) workflow on GitHub Actions
([ADR-0008](../adr/0008-release-process.md)). Pushing a `vX.Y.Z` tag builds the
macOS app, zips it with a SHA-256 checksum, and drafts a GitHub release with
notes taken from the generated [`CHANGELOG.md`](../../CHANGELOG.md). The
version scheme and the steps are in the README under
[Releases](../../README.md#releases).

The macOS artifact is a zipped `.app`, not yet the DMG in the table above, and
it is neither signed nor notarised. No macOS test version is planned before the
mobile ones: the first test versions go out on Android, through a Google Play
test track, then on iOS, through TestFlight. Those two, the desktop artifacts
for Windows and Linux, and macOS signing and notarisation are open work.
A new action in a workflow also needs a change in the repository's action
allow-list, which a pull request cannot make ([CLAUDE.md §6](../../CLAUDE.md)).

The Cloudflare Workers are not part of the app release; they are deployed by
hand through the `Deploy Cloudflare Workers` workflow
([ADR-0003](../adr/0003-backend-cloudflare-workers-r2.md)).
