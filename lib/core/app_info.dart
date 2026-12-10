import 'package:flutter/foundation.dart';

/// Facts about the build that the About section states.
///
/// These are identifiers, not copy: they read the same in every locale, so
/// they live here rather than in the ARB files. The sentences around them
/// are localised.
///
/// [version] duplicates `pubspec.yaml`. Flutter cannot read the manifest
/// back at runtime without a plugin, and a plugin for one string is not
/// worth the dependency — `test/core/app_info_test.dart` fails when the
/// two drift apart.
class AppInfo {
  AppInfo._();

  /// Marketing version, without the build number.
  static const String version = '0.1.0';

  /// SPDX identifier of the licence in `LICENSE`.
  static const String licence = 'MIT';

  /// The hosts this build actually opens a connection to, in the order
  /// the About section names them.
  ///
  /// The README and [ADR-0002](docs/adr/0002-data-sources-and-apis.md) list
  /// every source the product will use; naming those here would tell the
  /// user about requests this binary never makes. The `app` rows of the
  /// allowlist in `PRIVACY.md` are the same set, and
  /// `test/core/app_info_test.dart` fails when the two disagree — add a
  /// source to both in the slice that starts calling it.
  static const List<DataSource> sources = [
    DataSource(name: 'Binance Public API', host: 'api.binance.com'),
    DataSource(name: 'mempool.space', host: 'mempool.space'),
    DataSource(name: 'alternative.me', host: 'api.alternative.me'),
    DataSource(
      name: 'data.bitcoin-dashboard.app',
      host: 'data.bitcoin-dashboard.app',
    ),
  ];

  /// The Data sources row: [sources] by name, in their declared order.
  static String get dataSources =>
      sources.map((source) => source.name).join(' · ');

  static const String repository = 'github.com/Lixold/bitcoin-dashboard';

  /// [repository] in the absolute form the platform browser needs.
  ///
  /// Derived from the string the row prints rather than written out a
  /// second time: a row that shows one address and opens another is a lie
  /// no compiler catches, and `test/core/app_info_test.dart` holds the
  /// two ends together. The scheme is added here and not in the widget —
  /// assembling a URL next to a tap handler is how the two drift apart.
  static Uri get repositoryUrl => _https(repository);

  /// The issue form testers report a problem with, in
  /// `.github/ISSUE_TEMPLATE/`.
  static const String reportTemplate = 'app-report.yml';

  /// The address the Report a problem row opens: [reportTemplate] with
  /// the app version, [platform] and [language] already filled in.
  ///
  /// GitHub issue forms read a query parameter into the field whose `id`
  /// it names, so the three keys below are a contract with the form —
  /// `test/core/app_info_test.dart` fails when the form stops declaring
  /// one of them.
  ///
  /// The values reach GitHub as part of the address the browser opens —
  /// signed out, also inside the login redirect. No issue is filed unless
  /// the tester signs in and submits, and every value sits in an editable
  /// field until then.
  ///
  /// [language] is the full tag of the locale the app is drawn in, region
  /// included where the app has one (`de-CH`): the number format follows
  /// the region, so a report about a figure needs it. Nothing else goes
  /// into the URL: no OS version, no device model, no identifier of any
  /// kind.
  ///
  /// Signed out, GitHub answers the address with its login page and
  /// returns to the form afterwards — which is why the row says up front
  /// that an account is needed.
  static Uri reportUrl({required String platform, required String language}) =>
      _https('$repository/issues/new').replace(
        queryParameters: {
          'template': reportTemplate,
          'version': version,
          'platform': platform,
          'language': language,
        },
      );

  /// The platform this build runs on, as the report form names it.
  static String get currentPlatform =>
      platformName(isWeb: kIsWeb, platform: defaultTargetPlatform);

  /// The name the report form gets for [platform], or `Web` in a browser.
  ///
  /// `Fuchsia` is not a release target; it is named only so the switch
  /// stays exhaustive.
  ///
  /// Read from [kIsWeb] and [defaultTargetPlatform] rather than from
  /// `dart:io`, which the web build cannot compile. In a browser
  /// [defaultTargetPlatform] names the visitor's operating system, not
  /// the build, so the web check comes first.
  @visibleForTesting
  static String platformName({
    required bool isWeb,
    required TargetPlatform platform,
  }) {
    if (isWeb) return 'Web';
    return switch (platform) {
      TargetPlatform.macOS => 'macOS',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.iOS => 'iOS',
      TargetPlatform.android => 'Android',
      TargetPlatform.fuchsia => 'Fuchsia',
    };
  }

  /// Where [licence] can be read in full.
  ///
  /// The `LICENSE` file in this repository, not a generic SPDX page: the
  /// file names the copyright holder and the year, which is exactly what
  /// the three letters on the row leave out. It also keeps the About
  /// group pointing at one address that this build is actually published
  /// from.
  static Uri get licenceUrl => _https('$repository/blob/main/LICENSE');

  static Uri _https(String address) => Uri.parse('https://$address');
}

/// One host the app reads, and the name the About section gives it.
///
/// The name is a proper noun and reads the same in every locale, so it is
/// an identifier here rather than ARB copy.
class DataSource {
  const DataSource({required this.name, required this.host});

  /// What the About section prints.
  final String name;

  /// The exact hostname the app connects to, as `PRIVACY.md` lists it.
  final String host;
}
