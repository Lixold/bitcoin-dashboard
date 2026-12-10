# App icons

Every platform icon — the browser tab, the installed web app, and the app
icon on Android, iOS, macOS and Windows — is written from one file,
`assets/logos/app-icon.svg`, the brand mark as the design system draws it
(#230). Nothing here ships in the app: this directory sits outside
`assets/`, so the source images are not bundled.

## Regenerate

When the design system changes the mark, pull it into `assets/logos/`
(CLAUDE.md §9), then run from the repository root:

```bash
tools/app-icons/render.sh
```

It needs `rsvg-convert` from librsvg 2.52 or later (`brew install librsvg`,
`apt-get install librsvg2-bin`) and Flutter. Commit everything it changes.
`test/core/widgets/platform_icon_hygiene_test.dart` fails when an icon is
missing, is the Flutter template again, or when `web/favicon.svg` no longer
matches the pulled mark.

## What it renders

The exact commands are in `render.sh`. Every image is rendered from
`app-icon.svg` with rsvg-convert; none is drawn by hand.

| File | Drawn as | Used for |
|---|---|---|
| `app-icon-1024.png` | the mark as drawn, rounded surface | Windows, Android legacy icon (API 24–25), web icons, `web/favicon.png` |
| `app-icon-square-1024.png` | the mark with square corners | iOS, which cuts its own corner shape; a rounded source leaves its corner edge as a faint outline |
| `app-icon-foreground-1024.png` | the ring and the ₿ without the surface | Android adaptive foreground; the background is the surface colour `#1a1410` |
| `app-icon-macos-1024.png` | the mark at 824 px in a 1024 px canvas | macOS, which does not mask icons, on Apple's icon grid |

Then `dart run flutter_launcher_icons` writes the platform sets from
`flutter_launcher_icons.yaml` at the repository root, and the script
finishes three things the generator does not:

- **Web maskable icons.** The generator renders them from the same image
  as the plain ones. The script draws them like the Android adaptive icon
  instead: the surface to every edge, the ring and the ₿ at 68 % in the
  centre, inside the maskable safe zone.
- **`web/favicon.svg`,** a copy of `assets/logos/favicon.svg`, linked from
  `web/index.html` ahead of the PNG fallback. The favicon is drawn on its
  own surface, like the app icon, so the ₿ reads on light and dark browser
  chrome alike (#244). It cannot switch with `prefers-color-scheme`
  instead: the design system's asset store strips `<style>` from an SVG.
- **Two generator slips** (0.14.4) put back: it writes `AppIcon` into a
  boolean build setting of the iOS project, and drops the trailing newline
  of `web/manifest.json`.

## Not covered

- The Linux window and desktop icon come with Linux packaging (#191).
- Splash and launch screens.
