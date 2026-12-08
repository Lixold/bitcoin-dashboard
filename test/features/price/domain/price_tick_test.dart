import 'package:bitcoin_dashboard/features/price/domain/price_tick.dart';
import 'package:flutter_test/flutter_test.dart';

PriceTick _tick(String symbol) => PriceTick(
  symbol: symbol,
  price: 78679.4,
  observedAt: DateTime.utc(2026, 9, 9, 19),
  source: PriceSource.binance,
);

void main() {
  group('quote currency', () {
    test('the dollar stablecoin reports as dollars', () {
      // `intl` has no symbol for USDT, so a reader would be shown the
      // letters in front of a price that is dollars in every way that
      // matters to them.
      expect(_tick('BTCUSDT').quoteCurrency, 'USD');
    });

    test('another quote currency comes through as itself', () {
      expect(_tick('BTCEUR').quoteCurrency, 'EUR');
    });

    test('an unrecognised pair reports its tail rather than guessing', () {
      expect(_tick('BTCXYZ').quoteCurrency, 'XYZ');
    });
  });

  group('from mempool.space', () {
    test('reads USD as the price and time as the moment', () {
      final tick = PriceTick.fromMempoolPrices({
        'time': 1796762703,
        'USD': 47635,
        'EUR': 43838,
      });

      expect(tick.source, PriceSource.mempool);
      expect(tick.symbol, 'BTCUSD');
      expect(tick.price, 47635.0);
      expect(tick.observedAt, DateTime.utc(2026, 12, 8, 20, 45, 3));
    });

    test('a fractional USD is read as it is', () {
      final tick = PriceTick.fromMempoolPrices({'time': 0, 'USD': 47635.5});
      expect(tick.price, 47635.5);
    });

    test(
      'a missing, non-numeric or non-positive field is a FormatException',
      () {
        for (final json in <Map<String, dynamic>>[
          {'time': 1796762703},
          {'USD': 47635},
          {'time': '1796762703', 'USD': 47635},
          {'time': 1796762703, 'USD': '47635'},
          {'time': 1796762703, 'USD': 0},
          {'time': 1796762703, 'USD': -1},
        ]) {
          expect(
            () => PriceTick.fromMempoolPrices(json),
            throwsA(isA<FormatException>()),
            reason: '$json',
          );
        }
      },
    );
  });

  group('pair', () {
    test('keeps USDT, unlike the quote currency', () {
      // The currency symbol answers "which money"; the pair answers
      // "which market", where USDT and USD are not the same.
      expect(_tick('BTCUSDT').pair, 'BTC/USDT');
      expect(_tick('BTCUSD').pair, 'BTC/USD');
    });

    test('a symbol that is not a BTC pair is shown as it is', () {
      expect(_tick('ETHUSDT').pair, 'ETHUSDT');
      expect(_tick('BTC').pair, 'BTC');
    });
  });

  group('source', () {
    test('only mempool.space dates its own price', () {
      expect(PriceSource.binance.statesItsOwnTime, isFalse);
      expect(PriceSource.mempool.statesItsOwnTime, isTrue);
    });

    test('names are the proper names the reader knows', () {
      expect(PriceSource.binance.displayName, 'Binance');
      expect(PriceSource.mempool.displayName, 'mempool.space');
    });
  });

  group('ageAt', () {
    test('is the time since the observation', () {
      expect(
        _tick('BTCUSD').ageAt(DateTime.utc(2026, 9, 9, 19, 4)),
        const Duration(minutes: 4),
      );
    });

    test('is never negative when the device clock lags the source', () {
      expect(
        _tick('BTCUSD').ageAt(DateTime.utc(2026, 9, 9, 18, 59, 30)),
        Duration.zero,
      );
    });
  });
}
