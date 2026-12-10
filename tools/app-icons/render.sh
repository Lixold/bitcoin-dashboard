#!/usr/bin/env bash
# Regenerates every platform icon from assets/logos/app-icon.svg (#230).
# Run from the repository root: tools/app-icons/render.sh
# Needs rsvg-convert (librsvg) and Flutter. What each step is for:
# tools/app-icons/README.md.
set -euo pipefail

src=assets/logos/app-icon.svg
out=tools/app-icons
surface='#1a1410'

# The variants below drop the surface or its corner radius by matching the
# source's <rect>. If the design system redraws the surface, those edits
# would match nothing and quietly keep it, so stop instead.
if ! grep -q '<rect [^>]*rx="22"' "$src"; then
  echo "$src no longer draws its surface as <rect rx=\"22\">; update render.sh" >&2
  exit 1
fi

# The mark as drawn: the source for Windows, the Android legacy icon and
# the web icons and favicon fallback.
rsvg-convert -w 1024 -h 1024 -o "$out/app-icon-1024.png" "$src"

# The mark with square corners: iOS cuts its own corner shape. A rounded
# source, its alpha filled for the App Store, keeps the antialiased edge of
# its corners as a faint outline inside the iOS mask.
sed 's/ rx="22"//' "$src" |
  rsvg-convert -w 1024 -h 1024 -o "$out/app-icon-square-1024.png"

# The mark without its surface: the Android adaptive foreground. The
# launcher draws the surface as the adaptive background colour.
sed '/<rect /d' "$src" |
  rsvg-convert -w 1024 -h 1024 -o "$out/app-icon-foreground-1024.png"

# The mark on Apple's macOS icon grid: an 824 px body in a 1024 px canvas.
# macOS does not mask app icons, so a full-bleed icon stands larger than
# every other icon in the Dock.
rsvg-convert -w 824 -h 824 --page-width 1024 --page-height 1024 \
  --left 100 --top 100 -o "$out/app-icon-macos-1024.png" "$src"

# Writes android/, ios/, macos/, windows/ and web/ from
# flutter_launcher_icons.yaml.
dart run flutter_launcher_icons

# Two things the generator (0.14.4) gets wrong, put back so a run leaves
# only the icons changed: it writes AppIcon into the boolean
# ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS of the iOS
# project, and it drops the trailing newline of web/manifest.json.
perl -pi -e 's/(ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = )AppIcon;/${1}YES;/' \
  ios/Runner.xcodeproj/project.pbxproj
if [ -n "$(tail -c 1 web/manifest.json)" ]; then
  printf '\n' >> web/manifest.json
fi

# The generator renders the web maskable icons from the same image as the
# plain ones, so their corners would be cut by the mask. Draw them the way
# the Android adaptive icon is drawn instead: the surface to every edge, the
# ring and the ₿ at 68 % in the centre — the 16 % inset on each side the
# adaptive foreground gets — inside the maskable safe zone.
for size in 192 512; do
  inner=$((size * 68 / 100))
  offset=$(((size - inner) / 2))
  sed '/<rect /d' "$src" |
    rsvg-convert -w "$inner" -h "$inner" \
      --page-width "$size" --page-height "$size" \
      --left "$offset" --top "$offset" -b "$surface" \
      -o "web/icons/Icon-maskable-$size.png"
done

# The SVG favicon the browser tab prefers; favicon.png stays as the
# fallback the generator wrote. assets/logos/ is already free of generator
# metadata (CLAUDE.md §9), so this is a plain copy.
cp assets/logos/favicon.svg web/favicon.svg
