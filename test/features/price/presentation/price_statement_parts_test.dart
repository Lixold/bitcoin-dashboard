import 'package:bitcoin_dashboard/features/price/presentation/price_statement_parts.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('priceAge', () {
    final en = lookupAppL10n(const Locale('en'));
    final de = lookupAppL10n(const Locale('de'));

    test('says "just now" for an age under a minute', () {
      expect(priceAge(en, Duration.zero), 'just now');
      expect(priceAge(en, const Duration(seconds: 59)), 'just now');
      expect(priceAge(de, const Duration(seconds: 59)), 'gerade eben');
    });

    test('counts minutes from the first full minute', () {
      expect(priceAge(en, const Duration(minutes: 1)), '1 min ago');
      expect(priceAge(de, const Duration(minutes: 1)), 'vor 1 Min.');
      expect(
        priceAge(en, const Duration(minutes: 59, seconds: 59)),
        '59 min ago',
      );
    });

    test('switches to hours at an hour and to days at a day', () {
      expect(priceAge(en, const Duration(hours: 1)), '1 h ago');
      expect(priceAge(en, const Duration(hours: 23, minutes: 59)), '23 h ago');
      expect(priceAge(en, const Duration(days: 1)), '1 d ago');
    });

    test('a source clock ahead of the device reads as "just now"', () {
      expect(priceAge(en, const Duration(seconds: -30)), 'just now');
      expect(priceAge(en, const Duration(minutes: -3)), 'just now');
    });
  });
}
