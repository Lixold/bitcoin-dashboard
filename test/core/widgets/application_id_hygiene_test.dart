import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Platform-project hygiene, beside `android_manifest_hygiene_test.dart`
/// rather than at a mirrored path — CLAUDE.md §3.
///
/// A store fixes the application id at the first upload, and on a device a
/// different id is a different app. The platform projects state the id in
/// six places that nothing keeps in step, so the id they state is checked
/// here (#127). The Android release build must also never be signed with
/// the debug key, which the Play Store rejects.

const String _applicationId = 'app.bitcoindashboard';

/// Every place a platform project declares the id, with the declaration
/// as it must read there.
const Map<String, List<String>> _declarations = {
  'android/app/build.gradle.kts': [
    'namespace = "$_applicationId"',
    'applicationId = "$_applicationId"',
  ],
  'android/app/src/main/kotlin/app/bitcoindashboard/MainActivity.kt': [
    'package $_applicationId',
  ],
  'ios/Runner.xcodeproj/project.pbxproj': [
    'PRODUCT_BUNDLE_IDENTIFIER = $_applicationId;',
    'PRODUCT_BUNDLE_IDENTIFIER = $_applicationId.RunnerTests;',
  ],
  'macos/Runner/Configs/AppInfo.xcconfig': [
    'PRODUCT_BUNDLE_IDENTIFIER = $_applicationId',
  ],
  'macos/Runner.xcodeproj/project.pbxproj': [
    'PRODUCT_BUNDLE_IDENTIFIER = $_applicationId.RunnerTests;',
  ],
  'linux/CMakeLists.txt': ['set(APPLICATION_ID "$_applicationId")'],
};

/// Any bundle identifier, application id or package line in those files.
final RegExp _anyId = RegExp(
  r'(?:PRODUCT_BUNDLE_IDENTIFIER\s*=\s*"?|applicationId\s*=\s*"|namespace\s*=\s*"|APPLICATION_ID\s+"|^package\s+)([A-Za-z0-9_.]+)',
  multiLine: true,
);

String _read(String path) {
  final file = File(path);
  expect(
    file.existsSync(),
    isTrue,
    reason: '$path not found — `flutter test` runs from the package root',
  );
  return file.readAsStringSync();
}

void main() {
  test('every platform project declares the one application id', () {
    _declarations.forEach((path, expected) {
      final source = _read(path);
      for (final declaration in expected) {
        expect(
          source,
          contains(declaration),
          reason: '$path must declare `${declaration.trim()}` (#127)',
        );
      }
      for (final match in _anyId.allMatches(source)) {
        final id = match.group(1)!;
        expect(
          id == _applicationId || id == '$_applicationId.RunnerTests',
          isTrue,
          reason:
              '$path declares the id `$id`; every platform uses '
              '`$_applicationId` (docs/deployment/distribution.md)',
        );
      }
    });
  });

  test('no platform project keeps an id from before #127', () {
    const platforms = ['android', 'ios', 'macos', 'linux', 'windows'];
    final oldIds = RegExp(r'app\.bitcoin_dashboard|bitcoinDashboard');
    const generated = ['/build/', '/.gradle/', '/Pods/', '/ephemeral/'];
    for (final platform in platforms) {
      final files = Directory(platform)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => !generated.any(f.path.contains));
      for (final file in files) {
        final String source;
        try {
          source = file.readAsStringSync();
        } on FileSystemException {
          continue; // binary files: icons, the Gradle wrapper jar
        }
        expect(
          oldIds.hasMatch(source),
          isFalse,
          reason: '${file.path} still names an id from before #127',
        );
      }
    }
  });

  test('the Android release build is never signed with the debug key', () {
    final gradle = _read('android/app/build.gradle.kts');

    expect(
      gradle,
      isNot(contains('signingConfigs.getByName("debug")')),
      reason:
          'The Play Store rejects a debug-signed bundle; the release build '
          'reads its key from android/key.properties (#127)',
    );
    expect(gradle, contains('signingConfigs.findByName("release")'));
  });

  test('key.properties.example names the four keys Gradle reads', () {
    final example = _read('android/key.properties.example');

    for (final key in [
      'storeFile',
      'storePassword',
      'keyAlias',
      'keyPassword',
    ]) {
      expect(
        RegExp('^$key=', multiLine: true).hasMatch(example),
        isTrue,
        reason: 'android/key.properties.example lacks `$key=`',
      );
    }
  });
}
