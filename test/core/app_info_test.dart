import 'dart:io';

import 'package:bitcoin_dashboard/core/app_info.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// The About section states two facts the repository also states
/// elsewhere. Nothing in the app can read them back at runtime, so the
/// duplication is checked here instead of trusted.
///
/// Since #81 the section also opens three of its rows, which adds a
/// second kind of drift to guard: a row that prints one address and hands
/// another to the browser. The tests below hold the printed string and
/// the launched [Uri] together.
///
/// Since #227 the report row opens a prefilled GitHub issue form, which
/// adds a third: a URL that fills a field the form no longer declares.
///
/// Since #225 the Data sources row opens the allowlist in `PRIVACY.md`
/// instead of naming hosts, which adds a fourth: an anchor that points at
/// a heading the file no longer has.
void main() {
  test('the stated version is the version in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)',
      multiLine: true,
    ).firstMatch(pubspec);

    expect(match, isNotNull, reason: 'pubspec.yaml declares no version');
    expect(
      AppInfo.version,
      match!.group(1),
      reason:
          'AppInfo.version and pubspec.yaml have drifted apart — the About '
          'section would state the wrong version',
    );
  });

  test('the stated licence is the licence in LICENSE', () {
    final licence = File('LICENSE').readAsStringSync();

    expect(
      licence,
      contains(AppInfo.licence),
      reason: 'LICENSE does not name ${AppInfo.licence}',
    );
  });

  group('every address the About group opens', () {
    final urls = <String, Uri>{
      'repository': AppInfo.repositoryUrl,
      'report form': AppInfo.reportUrl(platform: 'Web', language: 'en'),
      'licence': AppInfo.licenceUrl,
      'data sources': AppInfo.dataSourcesUrl,
    };

    test('is absolute and reaches GitHub over https', () {
      urls.forEach((name, url) {
        // `hasScheme`, not `Uri.isAbsolute`: that one follows RFC 3986's
        // absolute-URI and is false for any address with a fragment, so
        // it would reject the anchor the data sources row lands on.
        expect(url.hasScheme, isTrue, reason: '$name has no scheme');
        expect(url.scheme, 'https', reason: name);
        expect(url.host, 'github.com', reason: name);
      });
    });

    test('is the address its row prints', () {
      // The report row prints a sentence rather than an address since
      // #227, so the repository row is the only one left to hold to it.
      expect(AppInfo.repositoryUrl.toString(), endsWith(AppInfo.repository));
    });
  });

  test('the licence row opens the licence this build ships under', () {
    // Not opensource.org: the row states the SPDX identifier, and the
    // file behind it is what adds the holder and the year the identifier
    // leaves out.
    expect(AppInfo.licenceUrl.path, endsWith('/LICENSE'));
    expect(
      AppInfo.licenceUrl.toString(),
      startsWith('https://${AppInfo.repository}/'),
      reason: 'the licence of this repository, not a copy somewhere else',
    );
  });

  group('the data sources link', () {
    test('opens PRIVACY.md of this repository at its allowlist', () {
      final url = AppInfo.dataSourcesUrl;

      expect(
        url.toString(),
        startsWith('https://${AppInfo.repository}/'),
        reason: 'the host list of this repository, not a copy elsewhere',
      );
      expect(url.path, endsWith('/PRIVACY.md'));
      expect(url.fragment, 'allowlist');
    });

    test('PRIVACY.md still has the heading the anchor lands on', () {
      // GitHub derives the anchor from the heading text: lower-cased,
      // spaces turned into hyphens. Renaming the heading leaves the link
      // opening the top of the file, which no compiler and no gate sees.
      final privacy = File('PRIVACY.md').readAsStringSync();

      expect(
        RegExp(r'^## Allowlist\s*$', multiLine: true).hasMatch(privacy),
        isTrue,
        reason:
            'PRIVACY.md has no "## Allowlist" heading — the Data sources '
            'row would open the top of the file, not the host list',
      );
    });
  });

  group('the report link', () {
    test('opens the app form of this repository', () {
      final url = AppInfo.reportUrl(platform: 'Web', language: 'en');

      expect(url.scheme, 'https');
      expect(url.host, 'github.com');
      expect(url.path, '/Lixold/bitcoin-dashboard/issues/new');
      expect(url.queryParameters['template'], 'app-report.yml');
      expect(
        url.toString(),
        startsWith('https://${AppInfo.repository}/issues/new?'),
        reason: 'the form of the repository the Source code row names',
      );
    });

    test('carries the stated version and what it is given, nothing else', () {
      final url = AppInfo.reportUrl(platform: 'macOS', language: 'de');

      expect(url.queryParameters, {
        'template': 'app-report.yml',
        'version': AppInfo.version,
        'platform': 'macOS',
        'language': 'de',
      });
    });

    test('encodes what it passes through', () {
      final url = AppInfo.reportUrl(platform: 'A & B', language: 'de-CH');

      expect(url.query, contains('platform=A+%26+B'));
      expect(url.query, contains('language=de-CH'));
      expect(url.queryParameters['platform'], 'A & B');
    });
  });

  group('the platform the report names', () {
    test('is Web in a browser, whatever system the browser runs on', () {
      for (final platform in TargetPlatform.values) {
        expect(
          AppInfo.platformName(isWeb: true, platform: platform),
          'Web',
          reason: '$platform',
        );
      }
    });

    test('names each native platform', () {
      const expected = {
        TargetPlatform.macOS: 'macOS',
        TargetPlatform.windows: 'Windows',
        TargetPlatform.linux: 'Linux',
        TargetPlatform.iOS: 'iOS',
        TargetPlatform.android: 'Android',
        TargetPlatform.fuchsia: 'Fuchsia',
      };
      expected.forEach((platform, name) {
        expect(
          AppInfo.platformName(isWeb: false, platform: platform),
          name,
          reason: '$platform',
        );
      });
    });
  });

  test('the report form declares an input for every value the link fills', () {
    // Not parsed as YAML (`package:yaml` is only a transitive
    // dependency): the form is read for the `type` and `id` of each body
    // item. This relies on the file's two-space body layout; a re-indent
    // fails the test rather than passing it.
    final form = File(
      '.github/ISSUE_TEMPLATE/${AppInfo.reportTemplate}',
    ).readAsStringSync();
    final inputs = <String>{};
    for (final item in form.split(RegExp(r'^  - type: ', multiLine: true))) {
      final type = RegExp(r'^(\w+)').firstMatch(item)?.group(1);
      final id = RegExp(
        r'^    id: (\w+)\s*$',
        multiLine: true,
      ).firstMatch(item)?.group(1);
      if (type == 'input' && id != null) inputs.add(id);
    }

    final filled = AppInfo.reportUrl(
      platform: 'Web',
      language: 'en',
    ).queryParameters.keys.where((key) => key != 'template');

    expect(filled, isNotEmpty);
    for (final id in filled) {
      expect(
        inputs,
        contains(id),
        reason:
            'the link fills `$id`, but ${AppInfo.reportTemplate} declares '
            'no input with that id — the tester would see the field empty',
      );
    }
  });
}
