import 'package:bitcoin_dashboard/features/market/domain/average_band.dart';
import 'package:bitcoin_dashboard/features/market/domain/long_term_average.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_history.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fixtures.dart';

/// `history-ALL.json` as the CDN served it on 2026-12-08 21:29 UTC: 856
/// weekly closes, the last at 47 461 USD.
final PriceHistory _live = PriceHistory.fromJson(
  loadJsonFixture('history-ALL.json'),
);

void main() {
  group('on the captured payload', () {
    final reading = LongTermAverage.from(_live)!;

    test('takes the price from the last point', () {
      expect(reading.price, 47461);
    });

    test('averages the last 200 weekly closes, the current week included', () {
      final closes = _live.points.map((point) => point.price).toList();
      final last200 = closes.sublist(closes.length - 200);
      final expected = last200.reduce((a, b) => a + b) / 200;
      expect(reading.average, closeTo(expected, 1e-9));
      expect(reading.average, closeTo(68610.875, 1e-6));
    });

    test('states the distance the issue measured on the live file', () {
      expect(reading.distancePercent, closeTo(-30.83, 0.01));
      expect(reading.band.key, AverageBand.belowAverage);
    });

    test('counts every close the file publishes', () {
      expect(reading.closes, 856);
    });
  });

  group('the computation', () {
    test('a price equal to the average is a distance of zero', () {
      final reading = LongTermAverage.fromCloses(List.filled(200, 100))!;
      expect(reading.average, 100);
      expect(reading.distancePercent, 0);
      expect(reading.band.key, AverageBand.nearAverage);
    });

    test('is (price / average − 1) × 100', () {
      // 199 closes at 100 and one at 300: the mean is 101, the price 300.
      final closes = <double>[...List<double>.filled(199, 100), 300];
      final reading = LongTermAverage.fromCloses(closes)!;
      expect(reading.average, 101);
      expect(reading.distancePercent, closeTo((300 / 101 - 1) * 100, 1e-9));
    });

    test('ignores every close older than the last 200', () {
      // Fifty ancient closes at a million change nothing.
      final closes = <double>[
        ...List<double>.filled(50, 1000000),
        ...List<double>.filled(200, 50),
      ];
      final reading = LongTermAverage.fromCloses(closes)!;
      expect(reading.average, 50);
      expect(reading.closes, 250);
    });

    test('reads the band at full precision, not at the rounded figure', () {
      // −0.4 % rounds to "0" on screen and is still below the average.
      final closes = <double>[...List<double>.filled(199, 100), 99.6];
      final reading = LongTermAverage.fromCloses(closes)!;
      expect(reading.distancePercent, lessThan(0));
      expect(reading.band.key, AverageBand.belowAverage);
    });
  });

  group('too little history', () {
    test('199 closes give no reading', () {
      expect(LongTermAverage.fromCloses(List.filled(199, 100)), isNull);
    });

    test('exactly 200 closes are enough', () {
      expect(LongTermAverage.fromCloses(List.filled(200, 100)), isNotNull);
    });

    test('an empty series gives no reading', () {
      expect(LongTermAverage.fromCloses(const []), isNull);
      expect(
        LongTermAverage.from(
          PriceHistory(fetchedAt: DateTime.utc(2026, 12, 8), points: const []),
        ),
        isNull,
      );
    });
  });
}
