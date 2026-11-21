import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Platform-project hygiene, beside the asset check in
/// `asset_hygiene_test.dart` rather than at a mirrored path — CLAUDE.md §3.
///
/// A release build merges only `android/app/src/main/AndroidManifest.xml`.
/// The debug and profile manifests declare `INTERNET` for the Flutter tool,
/// so a debug build — the one CI produces — reaches the network even when
/// the main manifest does not, and the release app silently ends every
/// section in its error state (#125).

const String _mainManifest = 'android/app/src/main/AndroidManifest.xml';

const String _howToFix =
    'Declare <uses-permission android:name="android.permission.INTERNET"/> '
    'as a direct child of <manifest> in $_mainManifest, outside '
    '<application>. The debug and profile manifests do not reach a release '
    'build, so the permission there does not count.';

final RegExp _comment = RegExp('<!--.*?-->', dotAll: true);
final RegExp _internetPermission = RegExp(
  r'''<uses-permission\s[^>]*android:name\s*=\s*["']android\.permission\.INTERNET["'][^>]*/?>''',
);

/// `tools:node="remove"` strips the declaration at manifest merge, so a
/// declaration carrying it does not count either.
final RegExp _removedAtMerge = RegExp(r'''tools:node\s*=\s*["']remove["']''');
final RegExp _application = RegExp(
  r'<application[\s>].*?</application>',
  dotAll: true,
);

/// The manifest without comments and without the `<application>` element,
/// so a commented-out or misplaced declaration does not count.
String _manifestLevel(String source) =>
    source.replaceAll(_comment, '').replaceAll(_application, '');

/// Whether [source] declares `INTERNET` at manifest level in a way that
/// survives the merge into a release build.
bool _declaresInternet(String source) => _internetPermission
    .allMatches(_manifestLevel(source))
    .any((m) => !_removedAtMerge.hasMatch(m.group(0)!));

void main() {
  test('the main Android manifest declares the INTERNET permission', () {
    final manifest = File(_mainManifest);
    expect(
      manifest.existsSync(),
      isTrue,
      reason:
          '$_mainManifest not found — `flutter test` runs from the '
          'package root',
    );

    expect(
      _declaresInternet(manifest.readAsStringSync()),
      isTrue,
      reason: _howToFix,
    );
  });

  group('the check itself', () {
    // Without these the test above could pass for the wrong reason.
    const declared =
        '<manifest>\n'
        '    <uses-permission android:name="android.permission.INTERNET"/>\n'
        '    <application android:label="x"></application>\n'
        '</manifest>\n';

    test('accepts a manifest-level declaration', () {
      expect(_declaresInternet(declared), isTrue);
    });

    test('rejects a manifest without the permission', () {
      const missing =
          '<manifest>\n'
          '    <application android:label="x"></application>\n'
          '</manifest>\n';
      expect(_declaresInternet(missing), isFalse);
    });

    test('rejects a commented-out declaration', () {
      const commented =
          '<manifest>\n'
          '    <!-- <uses-permission '
          'android:name="android.permission.INTERNET"/> -->\n'
          '    <application android:label="x"></application>\n'
          '</manifest>\n';
      expect(_declaresInternet(commented), isFalse);
    });

    test('rejects a declaration inside <application>', () {
      const misplaced =
          '<manifest>\n'
          '    <application android:label="x">\n'
          '        <uses-permission '
          'android:name="android.permission.INTERNET"/>\n'
          '    </application>\n'
          '</manifest>\n';
      expect(_declaresInternet(misplaced), isFalse);
    });

    test('rejects a declaration removed at merge', () {
      const removed =
          '<manifest>\n'
          '    <uses-permission android:name="android.permission.INTERNET" '
          'tools:node="remove"/>\n'
          '    <application android:label="x"></application>\n'
          '</manifest>\n';
      expect(_declaresInternet(removed), isFalse);
    });
  });
}
