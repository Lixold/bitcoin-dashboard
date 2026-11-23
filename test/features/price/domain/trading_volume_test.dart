import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/price/domain/trading_volume.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('boundaries', () {
    test('exactly +25 % is already heavy', () {
      expect(TradingVolume.verdictFor(25), VolumeVerdict.heavy);
    });

    test('a hair under +25 % is still usual', () {
      expect(TradingVolume.verdictFor(24.99), VolumeVerdict.usual);
    });

    test('a hair above −25 % is still usual', () {
      expect(TradingVolume.verdictFor(-24.99), VolumeVerdict.usual);
    });

    test('exactly −25 % is already quiet', () {
      expect(TradingVolume.verdictFor(-25), VolumeVerdict.quiet);
    });

    test('the mean itself is usual', () {
      expect(TradingVolume.verdictFor(0), VolumeVerdict.usual);
    });
  });

  group('derivation', () {
    test('reads the live capture of #182 as usual, 22.6 % above', () {
      // market-volume.json: volume24h 38602982005, volume30d.mean 31492307904.
      final volume = TradingVolume.from(
        today: 38602982005,
        mean: 31492307904,
        days: 30,
      )!;

      expect(volume.changePercent, closeTo(22.58, 0.01));
      expect(volume.verdict, VolumeVerdict.usual);
      expect(volume.isFullWindow, isTrue);
    });

    test('the two banded readings of the design read as drawn', () {
      // Daily readings of 2 Nov and 22 Nov 2026, measured on #182.
      expect(
        TradingVolume.from(today: 17.3e9, mean: 27.8e9, days: 30)!.verdict,
        VolumeVerdict.quiet,
      );
      expect(
        TradingVolume.from(today: 56.8e9, mean: 30.6e9, days: 30)!.verdict,
        VolumeVerdict.heavy,
      );
    });

    test('a window shorter than 30 days is not a full window', () {
      final volume = TradingVolume.from(today: 1, mean: 1, days: 29)!;

      expect(volume.days, 29);
      expect(volume.isFullWindow, isFalse);
    });

    test('no statement without all three figures', () {
      expect(TradingVolume.from(today: null, mean: 1, days: 30), isNull);
      expect(TradingVolume.from(today: 1, mean: null, days: 30), isNull);
      expect(TradingVolume.from(today: 1, mean: 1, days: null), isNull);
    });

    test('no baseline, no comparison', () {
      expect(TradingVolume.from(today: 1, mean: 0, days: 30), isNull);
      expect(TradingVolume.from(today: 1, mean: -1, days: 30), isNull);
      expect(TradingVolume.from(today: -1, mean: 1, days: 30), isNull);
    });

    test('a window the producer does not write is ignored', () {
      expect(TradingVolume.from(today: 1, mean: 1, days: 0), isNull);
      expect(TradingVolume.from(today: 1, mean: 1, days: 31), isNull);
    });
  });

  group('volumeScale', () {
    test('only heavy trading carries a warning', () {
      expect(volumeScale.bandFor(-60).tone, StatementTone.neutral);
      expect(volumeScale.bandFor(0).tone, StatementTone.neutral);
      expect(volumeScale.bandFor(60).tone, StatementTone.warning);
    });

    test('both bounds belong to the outer band', () {
      expect(volumeScale.boundaries, [-25, 25]);
      expect(volumeScale.bands[1].fromIsInclusive, isFalse);
      expect(volumeScale.bands[2].fromIsInclusive, isTrue);
    });

    test('the bands ascend', () {
      final bounds = volumeScale.bands.map((band) => band.from).toList();
      expect(bounds, [...bounds]..sort());
    });
  });
}
