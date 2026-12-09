import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/market/domain/average_band.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations_de.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations_en.dart';
import 'package:flutter_test/flutter_test.dart';

AverageBand _bandFor(double distance) =>
    averageDistanceScale.bandFor(distance).key;

void main() {
  group('the four boundaries, from both sides (decision 3 of #35)', () {
    test('−0.01 % is still below the average, 0 % is already near it', () {
      expect(_bandFor(-0.01), AverageBand.belowAverage);
      expect(_bandFor(0), AverageBand.nearAverage);
    });

    test('49.99 % is still near the average, 50 % is the usual premium', () {
      expect(_bandFor(49.99), AverageBand.nearAverage);
      expect(_bandFor(50), AverageBand.usual);
    });

    test('149.99 % is still usual, 150 % is already stretched', () {
      expect(_bandFor(149.99), AverageBand.usual);
      expect(_bandFor(150), AverageBand.stretched);
    });

    test('299.99 % is still stretched, 300 % is already extreme', () {
      expect(_bandFor(299.99), AverageBand.stretched);
      expect(_bandFor(300), AverageBand.extreme);
    });

    test('the floor and the open top land in the outer bands', () {
      // −100 % is a price of zero, which the parser drops; nothing below it
      // can be measured, and nothing above the last bound is out of range.
      expect(_bandFor(-99.9), AverageBand.belowAverage);
      expect(_bandFor(1244), AverageBand.extreme);
    });
  });

  group('the measurements the issue names', () {
    test('read in the bands the issue expects', () {
      expect(_bandFor(-30.8), AverageBand.belowAverage); // 2026-12-08
      expect(_bandFor(72), AverageBand.usual); // median since 2018
      expect(_bandFor(144), AverageBand.usual); // 2024-12 peak
      expect(_bandFor(235), AverageBand.stretched); // 90th percentile
      expect(_bandFor(478), AverageBand.extreme); // 2021-03 peak
    });
  });

  group('tone', () {
    test('follows the matrix of decision 3', () {
      expect(averageDistanceScale.bandFor(-10).tone, StatementTone.negative);
      expect(averageDistanceScale.bandFor(10).tone, StatementTone.neutral);
      expect(averageDistanceScale.bandFor(100).tone, StatementTone.positive);
      expect(averageDistanceScale.bandFor(200).tone, StatementTone.warning);
      expect(averageDistanceScale.bandFor(400).tone, StatementTone.negative);
    });
  });

  group('the scale itself', () {
    test('covers all five bands, ascending, every bound inclusive', () {
      final bands = averageDistanceScale.bands;
      expect(bands.map((band) => band.key), AverageBand.values);
      for (var i = 1; i < bands.length; i++) {
        expect(bands[i].from, greaterThan(bands[i - 1].from));
      }
      expect(bands.every((band) => band.fromIsInclusive), isTrue);
      expect(averageDistanceScale.boundaries, [0, 50, 150, 300]);
    });
  });

  group('copy', () {
    test('every band has a label and a claim in both languages', () {
      for (final l10n in [AppL10nEn(), AppL10nDe()]) {
        for (final band in AverageBand.values) {
          expect(band.label(l10n), isNotEmpty);
          expect(band.claim(l10n), isNotEmpty);
        }
      }
    });

    test('no two bands share a label', () {
      final l10n = AppL10nEn();
      final labels = AverageBand.values.map((band) => band.label(l10n));
      expect(labels.toSet(), hasLength(AverageBand.values.length));
    });

    test('no claim tells the reader to buy, sell or hold', () {
      // Valuation, not advice: the claims describe the price against its
      // history. A verb addressed to the reader is the line they must not
      // cross.
      final advice = RegExp(
        r'\b(buy|sell|hold|kauf|verkauf|halte)',
        caseSensitive: false,
      );
      for (final l10n in [AppL10nEn(), AppL10nDe()]) {
        for (final band in AverageBand.values) {
          expect(band.claim(l10n), isNot(matches(advice)), reason: '$band');
        }
      }
    });
  });
}
