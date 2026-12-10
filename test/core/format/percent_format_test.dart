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

  group('formatSignedChangePercent', () {
    test('below 1,000 % keeps one decimal', () {
      expect(formatSignedChangePercent('en', 21.666), '+21.7');
      expect(formatSignedChangePercent('en', -29.34), '−29.3');
      expect(formatSignedChangePercent('en', 999.94), '+999.9');
      expect(formatSignedChangePercent('de', 999.94), '+999,9');
    });

    test('from 1,000 % it is whole and grouped', () {
      expect(formatSignedChangePercent('en', 1000), '+1,000');
      expect(formatSignedChangePercent('de', 1000), '+1.000');
      expect(formatSignedChangePercent('en', 55289974.56), '+55,289,975');
      expect(formatSignedChangePercent('de', 55289974.56), '+55.289.975');
    });

    test('the boundary holds in either direction', () {
      expect(formatSignedChangePercent('en', -999.94), '−999.9');
      expect(formatSignedChangePercent('en', -1000), '−1,000');
    });

    test('a figure that would round to 1,000.0 is already whole', () {
      // `+1,000.0 %` would carry the decimal the rule drops.
      expect(formatSignedChangePercent('en', 999.96), '+1,000');
      expect(changeIsWrittenWhole(999.96), isTrue);
      expect(changeIsWrittenWhole(999.94), isFalse);
      expect(changeIsWrittenWhole(-1000), isTrue);
    });
  });
}
