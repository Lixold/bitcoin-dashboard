import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Asset hygiene, beside the bundling check in `brand_icon_test.dart`
/// rather than at a mirrored path — CLAUDE.md §3.
///
/// A design tool can sign a C2PA manifest into any file it saves, so a
/// pulled glyph can arrive with roughly 14 KB of base64 that renders nothing,
/// ships in the bundle on all five platforms, and changes on every export.
///
/// A glyph set as SVG text asks for a font the app does not bundle, so it
/// renders through the platform's fallback or as a missing-glyph box
/// (#223): every character in a bundled SVG is an outline.
///
/// The boundary this enforces is stated once, in CLAUDE.md §9.

/// What the failure has to tell the next session, because guessing here
/// costs an hour and an SVG optimiser breaks the normalised comparison.
const String _howToFix =
    'Remove the <metadata> element and the xmlns:c2pa attribute on <svg>, '
    'and nothing else. Do not run an SVG optimiser: it rewrites the '
    'serialisation and breaks the normalised comparison against the design '
    'system (CLAUDE.md §9). A design tool can sign a manifest into any '
    'file it saves, so this is a step of every pull, not a one-off.';

final RegExp _c2paNamespace = RegExp(r'xmlns:c2pa\b');
final RegExp _metadataElement = RegExp(r'<metadata[\s>/]');

/// Why a bundled glyph may not set type, for the session that meets the
/// failure (#223).
const String _whyNoText =
    'An SVG text element asks for a font, and the app bundles none for its '
    'glyphs: flutter_svg resolves the characters through whatever fallback '
    'the platform has, which on web arrives after the first frame and on '
    'some Windows or Linux installs never has the character at all, so the '
    'glyph renders as an empty space or a missing-glyph box. Outline the '
    'text in the design system and pull the path (CLAUDE.md §9); do not '
    'bundle a font for it.';

/// Every SVG element that sets type: `<text>` and the two that only live
/// inside one, so a glyph cannot slip through as a lone `<tspan>`.
final RegExp _textElement = RegExp(r'<(text|tspan|textPath)[\s>/]');

void main() {
  test('no bundled asset carries generator metadata', () {
    final assets = Directory('assets');
    expect(
      assets.existsSync(),
      isTrue,
      reason: 'assets/ not found — `flutter test` runs from the package root',
    );

    final files = assets.listSync(recursive: true).whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    // A scan that reads nothing passes for the wrong reason.
    expect(files, isNotEmpty, reason: 'assets/ holds no files to check');

    final offenders = <String>[];
    for (final file in files) {
      // Byte-level, via latin1, so a binary asset is scanned too instead
      // of throwing on a UTF-8 decode.
      final source = latin1.decode(file.readAsBytesSync());
      final found = <String>[
        if (_c2paNamespace.hasMatch(source)) 'xmlns:c2pa',
        if (_metadataElement.hasMatch(source)) '<metadata>',
      ];
      if (found.isNotEmpty) {
        offenders.add('${file.path} carries ${found.join(' and ')}');
      }
    }

    expect(offenders, isEmpty, reason: _howToFix);
  });

  test('no bundled SVG sets a glyph as font text', () {
    final assets = Directory('assets');
    expect(
      assets.existsSync(),
      isTrue,
      reason: 'assets/ not found — `flutter test` runs from the package root',
    );

    final svgs =
        assets
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.toLowerCase().endsWith('.svg'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    // The logos are the files this guards; a scan that reaches none of them
    // passes for the wrong reason.
    expect(
      svgs.map((file) => file.path.replaceAll(r'\', '/')),
      contains(startsWith('assets/logos/')),
      reason: 'the scan found no SVG under assets/logos/',
    );

    final offenders = <String>[
      for (final file in svgs)
        // latin1, as above, so an SVG that is not UTF-8 is still scanned.
        if (_textElement.firstMatch(latin1.decode(file.readAsBytesSync()))
            case final match?)
          '${file.path} carries <${match.group(1)}>',
    ];

    expect(offenders, isEmpty, reason: _whyNoText);
  });
}
