import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// Platform icon hygiene, beside the asset hygiene checks rather than at a
/// mirrored path — CLAUDE.md §3.
///
/// `flutter create` writes the Flutter logo into every platform project,
/// and nothing replaced it for as long as the brand mark existed: the tab,
/// the Dock and the launcher all showed the template (#230). The icons are
/// now written from `assets/logos/app-icon.svg` by
/// `tools/app-icons/render.sh`; this test fails when one of them is missing
/// or is the template again.

const String _howToFix =
    'Run tools/app-icons/render.sh from the repository root. It renders the '
    'sources from assets/logos/ and writes every platform icon; '
    'tools/app-icons/README.md says what it needs.';

/// SHA-256 prefixes of the template icons `flutter create` wrote, recorded
/// at c458b3c before they were replaced.
const Map<String, String> _templatePrefixes = {
  '7ab2525f4b86b65d': 'web/favicon.png',
  '3dce99077602f704': 'web/icons/Icon-192.png',
  '3c34e1f298d0c9ea': 'android mipmap-xxxhdpi/ic_launcher.png',
  '7770183009e91411': 'iOS Icon-App-1024x1024@1x.png',
  '6232e5815af17e25': 'macOS app_icon_1024.png',
  'c098d3fc85cacff9': 'windows app_icon.ico',
};

/// Every icon file a platform project ships, as the issue lists them.
const List<String> _platformIcons = [
  'web/favicon.png',
  'web/favicon.svg',
  'web/icons/Icon-192.png',
  'web/icons/Icon-512.png',
  'web/icons/Icon-maskable-192.png',
  'web/icons/Icon-maskable-512.png',
  'android/app/src/main/res/mipmap-mdpi/ic_launcher.png',
  'android/app/src/main/res/mipmap-hdpi/ic_launcher.png',
  'android/app/src/main/res/mipmap-xhdpi/ic_launcher.png',
  'android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png',
  'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png',
  'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml',
  'android/app/src/main/res/drawable-xxxhdpi/ic_launcher_foreground.png',
  'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png',
  'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png',
  'windows/runner/resources/app_icon.ico',
];

void main() {
  test('every platform icon exists', () {
    final missing = [
      for (final path in _platformIcons)
        if (!File(path).existsSync()) path,
    ];

    expect(missing, isEmpty, reason: _howToFix);
  });

  test('no platform icon is the Flutter template', () {
    final offenders = <String>[];
    for (final path in _platformIcons) {
      final file = File(path);
      if (!file.existsSync()) continue; // reported by the test above
      final prefix = sha256
          .convert(file.readAsBytesSync())
          .toString()
          .substring(0, 16);
      if (_templatePrefixes[prefix] case final template?) {
        offenders.add('$path is the template $template');
      }
    }

    expect(offenders, isEmpty, reason: _howToFix);
  });

  test('the web tab icon is the brand favicon', () {
    final index = File('web/index.html').readAsStringSync();
    expect(
      index,
      contains('<link rel="icon" type="image/svg+xml"'),
      reason: 'web/index.html no longer offers the SVG favicon',
    );
    expect(
      index,
      contains('href="favicon.svg"'),
      reason: 'web/index.html no longer links web/favicon.svg',
    );

    // A plain copy of the pulled mark, so a pull that changes the mark and
    // a forgotten render.sh show up here instead of in a stale tab.
    expect(
      File('web/favicon.svg').readAsStringSync(),
      File('assets/logos/favicon.svg').readAsStringSync(),
      reason:
          'web/favicon.svg differs from assets/logos/favicon.svg. '
          '$_howToFix',
    );
  });

  // The browser draws the tab icon on its own chrome, light or dark, and a
  // favicon cannot follow the colour scheme: the design system's asset
  // store strips <style>, so a prefers-color-scheme rule does not survive
  // a pull. A transparent favicon whose ₿ is the surface colour therefore
  // disappears on dark chrome (#244). The mark brings its own surface
  // instead, and draws the ₿ in a colour that is not that surface.
  test('the favicon carries its own surface', () {
    final svg = File('assets/logos/favicon.svg').readAsStringSync();

    final viewBox = RegExp(
      r'viewBox="0 0 (\d+(?:\.\d+)?) (\d+(?:\.\d+)?)"',
    ).firstMatch(svg);
    expect(viewBox, isNotNull, reason: 'favicon.svg has no 0-origin viewBox');

    final surface = RegExp(
      r'<rect\b[^>]*\bfill="(#[0-9a-fA-F]{6})"[^>]*>',
    ).firstMatch(svg);
    expect(
      surface,
      isNotNull,
      reason:
          'assets/logos/favicon.svg draws no surface of its own, so its ₿ '
          'can vanish against dark browser chrome (#244)',
    );
    final rect = surface!.group(0)!;
    expect(rect, contains('width="${viewBox!.group(1)}"'));
    expect(rect, contains('height="${viewBox.group(2)}"'));
    expect(
      rect,
      isNot(matches(RegExp(r'\b(opacity|fill-opacity|x|y)="'))),
      reason: 'the surface must be opaque and cover the whole favicon',
    );

    final surfaceColour = surface.group(1)!.toLowerCase();
    final inks = [
      for (final m in RegExp(
        r'<path\b[^>]*\bfill="(#[0-9a-fA-F]{6})"',
      ).allMatches(svg))
        m.group(1)!.toLowerCase(),
    ];
    expect(inks, isNotEmpty, reason: 'favicon.svg draws no ₿');
    expect(
      inks,
      everyElement(isNot(surfaceColour)),
      reason: 'the ₿ is drawn in the colour of the surface it sits on',
    );
  });
}
