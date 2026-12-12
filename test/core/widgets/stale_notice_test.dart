import 'package:bitcoin_dashboard/core/format/age_format.dart';
import 'package:bitcoin_dashboard/core/market/market_snapshot.dart';
import 'package:bitcoin_dashboard/core/widgets/notice_pill.dart';
import 'package:bitcoin_dashboard/core/widgets/stale_notice.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fetchedAt = DateTime.utc(2026, 12, 10, 8, 30);
  const age = Duration(hours: 3);

  Future<NoticePill> pump(
    WidgetTester tester,
    PayloadFreshness freshness, {
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppL10n.localizationsDelegates,
        supportedLocales: AppL10n.supportedLocales,
        home: Scaffold(
          body: StaleNotice(
            fetchedAt: fetchedAt,
            age: age,
            freshness: freshness,
          ),
        ),
      ),
    );
    return tester.widget<NoticePill>(find.byType(NoticePill));
  }

  testWidgets('says the age and the stamp, upper-cased, in the locale', (
    tester,
  ) async {
    for (final locale in const [Locale('en'), Locale('de')]) {
      final pill = await pump(tester, PayloadFreshness.stale, locale: locale);
      final l10n = lookupAppL10n(locale);
      final tag = locale.toLanguageTag();

      expect(
        pill.text,
        l10n
            .dataStaleNotice(formatAge(l10n, age), formatStamp(tag, fetchedAt))
            .toUpperCase(),
      );
    }
  });

  testWidgets('gains the alert glyph only when long stale', (tester) async {
    expect((await pump(tester, PayloadFreshness.stale)).showAlert, isFalse);
    expect((await pump(tester, PayloadFreshness.longStale)).showAlert, isTrue);
  });
}
