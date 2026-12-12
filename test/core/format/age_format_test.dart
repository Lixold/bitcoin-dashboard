import 'package:bitcoin_dashboard/core/format/age_format.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatAge', () {
    final en = lookupAppL10n(const Locale('en'));
    final de = lookupAppL10n(const Locale('de'));

    test('says "just now" for an age under a minute', () {
      expect(formatAge(en, Duration.zero), 'just now');
      expect(formatAge(en, const Duration(seconds: 59)), 'just now');
      expect(formatAge(de, const Duration(seconds: 59)), 'gerade eben');
    });

    test('counts minutes from the first full minute', () {
      expect(formatAge(en, const Duration(minutes: 1)), '1 min ago');
      expect(formatAge(de, const Duration(minutes: 1)), 'vor 1 Min.');
      expect(
        formatAge(en, const Duration(minutes: 59, seconds: 59)),
        '59 min ago',
      );
    });

    test('switches to hours at an hour and to days at a day', () {
      expect(formatAge(en, const Duration(hours: 1)), '1 h ago');
      expect(formatAge(en, const Duration(hours: 23, minutes: 59)), '23 h ago');
      expect(formatAge(en, const Duration(days: 1)), '1 d ago');
    });

    test('a source clock ahead of the device reads as "just now"', () {
      expect(formatAge(en, const Duration(seconds: -30)), 'just now');
      expect(formatAge(en, const Duration(minutes: -3)), 'just now');
    });
  });
}
