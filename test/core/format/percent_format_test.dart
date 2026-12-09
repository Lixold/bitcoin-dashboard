import 'package:bitcoin_dashboard/core/format/percent_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatSignedWholePercent', () {
    test('rounds to a whole number and carries the sign', () {
      expect(formatSignedWholePercent('en', -30.83), '−31');
      expect(formatSignedWholePercent('en', 65.7), '+66');
    });

    test('uses U+2212 for the minus, never a hyphen', () {
      expect(formatSignedWholePercent('en', -5), contains('−'));
      expect(formatSignedWholePercent('en', -5), isNot(contains('-')));
    });

    test('a figure that rounds to zero takes no sign', () {
      expect(formatSignedWholePercent('en', -0.4), '0');
      expect(formatSignedWholePercent('en', 0.4), '0');
      expect(formatSignedWholePercent('en', 0), '0');
    });

    test('groups digits in the reader\'s locale', () {
      expect(formatSignedWholePercent('en', 1244), '+1,244');
      expect(formatSignedWholePercent('de', 1244), '+1.244');
    });
  });
}
