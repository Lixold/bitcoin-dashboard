import 'package:bitcoin_dashboard/core/format/money_format.dart';
import 'package:bitcoin_dashboard/core/fx/fx_rates.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_origin.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_tick.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../../support/fixtures.dart';

/// The rate document the CDN served, published Thursday 10 September 2026
/// at 16:15 UTC.
final FxRates _rates = FxRates.fromJson(loadJsonFixture('fx-rates.json'));

/// The evening of the day the rate was published.
final DateTime _sameDay = DateTime.utc(2026, 9, 10, 20, 30);

/// Two days on, a Saturday: the rate is not from today, so its weekday is
/// named.
final DateTime _twoDaysOn = DateTime.utc(2026, 9, 12, 11);

final PriceTick _binance = PriceTick(
  symbol: 'BTCUSDT',
  price: 96442.5,
  observedAt: DateTime.utc(2026, 9, 10, 20, 29),
  source: PriceSource.binance,
);

final PriceTick _mempool = PriceTick(
  symbol: PriceTick.mempoolSymbol,
  price: 96400,
  observedAt: DateTime.utc(2026, 9, 10, 20, 25),
  source: PriceSource.mempool,
);

MoneyDisplay _money(String wanted, {FxRates? rates, bool isLoading = false}) =>
    MoneyDisplay.resolve(wanted: wanted, rates: rates, isLoading: isLoading);

final MoneyDisplay _inEuros = _money('EUR', rates: _rates);
final MoneyDisplay _inDollars = _money('USD', rates: _rates);
final MoneyDisplay _unavailable = _money('EUR');
final MoneyDisplay _pending = _money('EUR', isLoading: true);

PriceOriginSentence? _sentence(
  PriceTick tick,
  MoneyDisplay money, {
  String locale = 'en',
  DateTime? now,
}) => PriceOriginSentence.of(
  l10n: lookupAppL10n(Locale(locale)),
  locale: locale,
  tick: tick,
  money: money,
  now: now ?? _sameDay,
);

void main() {
  // The app gets its date symbols from the localisation delegates; a unit
  // test without a widget tree loads them itself.
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('de');
  });

  group('PriceOrigin.of — pair × state', () {
    test('a converted amount is converted, whichever market it came from', () {
      expect(PriceOrigin.of(_binance, _inEuros), PriceOrigin.converted);
      expect(PriceOrigin.of(_mempool, _inEuros), PriceOrigin.converted);
    });

    test('dollars from the stablecoin market say why that needs no '
        'conversion', () {
      expect(
        PriceOrigin.of(_binance, _inDollars),
        PriceOrigin.stablecoinAsDollar,
      );
    });

    test('dollars from a dollar market only name the market', () {
      expect(PriceOrigin.of(_mempool, _inDollars), PriceOrigin.market);
    });

    test('a conversion that could not be made only names the market', () {
      // The amber notice beside it says the conversion failed; claiming
      // "no conversion is needed" would contradict it.
      expect(PriceOrigin.of(_binance, _unavailable), PriceOrigin.market);
      expect(PriceOrigin.of(_mempool, _unavailable), PriceOrigin.market);
    });

    test('while the rates are on their way there is nothing to explain', () {
      expect(PriceOrigin.of(_binance, _pending), isNull);
      expect(_sentence(_binance, _pending), isNull);
    });
  });

  group('the sentence in English', () {
    test('converted, with a rate from today: the date without a weekday', () {
      final sentence = _sentence(_binance, _inEuros)!;
      expect(sentence.category, 'Conversion');
      expect(
        sentence.text,
        'The price comes from the BTC/USDT market on Binance and is '
        "converted into EUR with the European Central Bank's reference "
        'rates of September 10, 2026.',
      );
    });

    test('converted, with an older rate: the weekday explains the gap', () {
      final sentence = _sentence(_mempool, _inEuros, now: _twoDaysOn)!;
      expect(
        sentence.text,
        'The price comes from the BTC/USD market on mempool.space and is '
        "converted into EUR with the European Central Bank's reference "
        'rates of Thursday, September 10, 2026.',
      );
    });

    test('a stale rate still dates itself in the sentence', () {
      // Five days on: the amber notice warns, the sentence still says
      // which rate converted the amount.
      final sentence = _sentence(
        _binance,
        _inEuros,
        now: DateTime.utc(2026, 9, 15, 20),
      )!;
      expect(sentence.category, 'Conversion');
      expect(sentence.text, endsWith('rates of Thursday, September 10, 2026.'));
    });

    test('source currency from the stablecoin market', () {
      final sentence = _sentence(_binance, _inDollars)!;
      expect(sentence.category, 'Source');
      expect(
        sentence.text,
        'The price comes from the BTC/USDT market on Binance. USDT is '
        'pegged to the US dollar and shown as USD, so no conversion is '
        'needed.',
      );
    });

    test('source currency from a dollar market: the first sentence only', () {
      final sentence = _sentence(_mempool, _inDollars)!;
      expect(sentence.category, 'Source');
      expect(
        sentence.text,
        'The price comes from the BTC/USD market on mempool.space.',
      );
    });

    test('conversion unavailable: the market, and no claim about it', () {
      final sentence = _sentence(_binance, _unavailable)!;
      expect(sentence.category, 'Source');
      expect(
        sentence.text,
        'The price comes from the BTC/USDT market on Binance.',
      );
    });
  });

  group('the sentence in German', () {
    test('converted, with a rate from today', () {
      final sentence = _sentence(_binance, _inEuros, locale: 'de')!;
      expect(sentence.category, 'Umrechnung');
      expect(
        sentence.text,
        'Der Kurs stammt aus dem Markt BTC/USDT bei Binance und wird mit den '
        'Referenzkursen der Europäischen Zentralbank vom 10. September 2026 '
        'in EUR umgerechnet.',
      );
    });

    test('converted, with an older rate', () {
      final sentence = _sentence(
        _binance,
        _inEuros,
        locale: 'de',
        now: _twoDaysOn,
      )!;
      expect(sentence.text, contains('vom Donnerstag, 10. September 2026 '));
    });

    test('source currency from the stablecoin market', () {
      final sentence = _sentence(_binance, _inDollars, locale: 'de')!;
      expect(sentence.category, 'Herkunft');
      expect(
        sentence.text,
        'Der Kurs stammt aus dem Markt BTC/USDT bei Binance. USDT ist an den '
        'US-Dollar gekoppelt und wird als USD angezeigt; eine Umrechnung ist '
        'nicht nötig.',
      );
    });

    test('source currency from a dollar market', () {
      final sentence = _sentence(_mempool, _inDollars, locale: 'de')!;
      expect(
        sentence.text,
        'Der Kurs stammt aus dem Markt BTC/USD bei mempool.space.',
      );
    });
  });
}
