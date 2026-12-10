import 'dart:math' show ln10, log;

import 'package:bitcoin_dashboard/features/price/domain/log_price_axis.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_history.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fixtures.dart';

double _log10(double value) => log(value) / ln10;

void main() {
  group('toLog and fromLog', () {
    test('a price maps to its base-10 logarithm and back', () {
      expect(LogPriceAxis.toLog(1000), closeTo(3, 1e-12));
      expect(LogPriceAxis.toLog(0.1), closeTo(-1, 1e-12));
      expect(LogPriceAxis.fromLog(3), closeTo(1000, 1e-9));
      expect(LogPriceAxis.fromLog(-1), closeTo(0.1, 1e-15));
      expect(
        LogPriceAxis.fromLog(LogPriceAxis.toLog(47461)!),
        closeTo(47461, 1e-6),
      );
    });

    test('a price with no logarithm maps to nothing', () {
      // history-ALL.json carries no such price, and PriceHistory drops
      // one before it gets here; this is the second guard.
      expect(LogPriceAxis.toLog(0), isNull);
      expect(LogPriceAxis.toLog(-1), isNull);
      expect(LogPriceAxis.toLog(double.nan), isNull);
      expect(LogPriceAxis.toLog(double.infinity), isNull);
    });
  });

  group('decadesWithin', () {
    test('lists every power of ten inside the range, lowest first', () {
      expect(LogPriceAxis.decadesWithin(-1.8, 5.6), [-1, 0, 1, 2, 3, 4, 5]);
    });

    test('a bound that is a power of ten counts as inside', () {
      expect(LogPriceAxis.decadesWithin(1, 3), [1, 2, 3]);
      // log10(1000) is 2.9999999999999996 in floating point. The gridline
      // at $1,000 must not fall off an axis that ends there.
      expect(LogPriceAxis.decadesWithin(_log10(10), _log10(1000)), [1, 2, 3]);
    });

    test('a range inside one decade holds no gridline', () {
      expect(LogPriceAxis.decadesWithin(4.1, 4.9), isEmpty);
    });
  });

  group('fit', () {
    test('pads the span by the same share on both sides', () {
      final axis = LogPriceAxis.fit(const [1, 10000])!;

      // Four decades, 8 % of them either way.
      expect(axis.minLog, closeTo(-0.32, 1e-12));
      expect(axis.maxLog, closeTo(4.32, 1e-12));
      expect(axis.decades, [0, 1, 2, 3, 4]);
    });

    test('a flat series gets half a decade either way', () {
      final axis = LogPriceAxis.fit(const [100, 100])!;

      expect(axis.minLog, closeTo(1.5, 1e-12));
      expect(axis.maxLog, closeTo(2.5, 1e-12));
      expect(axis.decades, [2]);
    });

    test('skips what has no logarithm, and fits nothing to nothing', () {
      expect(LogPriceAxis.fit(const [0, -5, 10, 100])!.decades, [1, 2]);
      expect(LogPriceAxis.fit(const [0, -5]), isNull);
      expect(LogPriceAxis.fit(const []), isNull);
    });

    test('the captured series spans ten cents to a hundred thousand '
        'dollars', () {
      final history = PriceHistory.fromJson(
        loadJsonFixture('history-ALL.json'),
      );
      final axis = LogPriceAxis.fit([
        for (final point in history.points) point.price,
      ])!;

      // $0.0505 in the week of 2010-07-26 to $123,270 in 2025: the gridlines are the
      // seven the issue names, $0.10 to $100K, and none outside them.
      expect(axis.decades, [-1, 0, 1, 2, 3, 4, 5]);
      // The 2010 start and today both sit clear of the floor and the top.
      final start = _fraction(axis, _log10(history.points.first.price));
      final today = _fraction(axis, _log10(history.points.last.price));
      expect(start, greaterThan(0.08));
      expect(today, lessThan(0.95));
      expect(today, greaterThan(start));
    });

    test('a converted series moves the gridlines with the currency', () {
      // 1 USD = 0.922 EUR: the conversion is applied to the amounts before
      // the axis is fitted, so the gridlines are powers of ten in euros.
      const rate = 0.922;
      final axis = LogPriceAxis.fit(const [0.0505 * rate, 123270 * rate])!;

      expect(axis.minLog, lessThan(_log10(0.0505 * rate)));
      expect(axis.decades, [-1, 0, 1, 2, 3, 4, 5]);
    });
  });

  group('tickLabel', () {
    test('labels a gridline as an amount, never as an exponent', () {
      String en(int decade) =>
          LogPriceAxis.tickLabel(decade, locale: 'en', currency: 'usd');

      expect(en(-1), r'$0.10');
      expect(en(0), r'$1.00');
      expect(en(2), r'$100');
      expect(en(3), r'$1K');
      expect(en(5), r'$100K');
    });

    test('follows the locale and the display currency', () {
      String de(int decade) =>
          LogPriceAxis.tickLabel(decade, locale: 'de', currency: 'EUR');

      expect(de(-1), '0,10 €');
      expect(de(2), '100 €');
      expect(de(6), '1 Mio. €');
    });

    test('in German the amounts below a million are grouped', () {
      // intl's German short form only abbreviates from a million on, and
      // below it writes `1000 €` without a separator (#256).
      String de(int decade) =>
          LogPriceAxis.tickLabel(decade, locale: 'de', currency: 'EUR');

      expect(de(3), '1.000 €');
      expect(de(4), '10.000 €');
      expect(de(5), '100.000 €');
    });
  });
}

/// Where [value] — already a `log10` — sits between the floor and the top
/// of [axis]: 0 on the floor, 1 at the top.
double _fraction(LogPriceAxis axis, double value) =>
    (value - axis.minLog) / (axis.maxLog - axis.minLog);
