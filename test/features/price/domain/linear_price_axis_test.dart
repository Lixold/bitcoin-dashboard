import 'package:bitcoin_dashboard/features/price/domain/linear_price_axis.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_history.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fixtures.dart';

/// The 1D capture's prices: 55,636.71 to 60,656.78 dollars.
List<double> _oneDay() => [
  for (final point in PriceHistory.fromJson(
    loadJsonFixture('history-1D.json'),
  ).points)
    point.price,
];

/// What `intl` sets between a German amount and its symbol.
const String _nbsp = '\u00a0';

/// The rate in `fx-rates.json` (ECB, 2026-09-10) from dollars into euros.
const double _usdToEur = 0.86088154;

void main() {
  group('fit', () {
    test('pads the span by the same share on both sides', () {
      final axis = LinearPriceAxis.fit(const [100, 200])!;

      expect(axis.min, closeTo(92, 1e-9));
      expect(axis.max, closeTo(208, 1e-9));
    });

    test('a flat series is drawn in the middle of a nominal range', () {
      final axis = LinearPriceAxis.fit(const [50000, 50000])!;

      // One per cent of the price plus one unit either way.
      expect(axis.min, closeTo(49499, 1e-9));
      expect(axis.max, closeTo(50501, 1e-9));
      expect(axis.ticks.length, inInclusiveRange(3, 5));
    });

    test('skips what is not a number, and fits nothing to nothing', () {
      final axis = LinearPriceAxis.fit(const [double.nan, 100, 200])!;
      expect(axis.min, closeTo(92, 1e-9));
      expect(LinearPriceAxis.fit(const [double.infinity]), isNull);
      expect(LinearPriceAxis.fit(const []), isNull);
    });

    test('the 1D capture gets three gridlines two thousand dollars apart', () {
      final axis = LinearPriceAxis.fit(_oneDay())!;

      expect(axis.step, 2000);
      expect(axis.ticks, [56000, 58000, 60000]);
      for (final tick in axis.ticks) {
        expect(tick, inInclusiveRange(axis.min, axis.max));
      }
    });
  });

  group('stepFor', () {
    test('steps are 1, 2, 2.5 or 5 times a power of ten', () {
      for (final (min, max) in const [
        (0.0, 7.0),
        (55235.0, 61058.0),
        (1000.0, 1001.0),
        (47000.0, 130000.0),
        (0.12, 0.19),
      ]) {
        final step = LinearPriceAxis.stepFor(min, max);
        var mantissa = step;
        while (mantissa >= 10) {
          mantissa /= 10;
        }
        while (mantissa < 1) {
          mantissa *= 10;
        }
        expect(
          [1, 2, 2.5, 5].any((m) => (mantissa - m).abs() < 1e-9),
          isTrue,
          reason: '$step for $min–$max',
        );
      }
    });

    test('always three to five gridlines inside the plot', () {
      // Both sides of every change of step: spans from one unit to a
      // million in steps of 0.7 %, each at several offsets, so that every
      // alignment of the plot against the step is met.
      var checked = 0;
      for (var span = 1.0; span < 1e6; span *= 1.007) {
        for (final offset in const [0.0, 0.13, 0.5, 0.77, 0.999]) {
          final min = 50000 + offset * span;
          final max = min + span;
          final ticks = LinearPriceAxis.ticksWithin(
            min,
            max,
            LinearPriceAxis.stepFor(min, max),
          );
          expect(
            ticks.length,
            inInclusiveRange(
              LinearPriceAxis.minTicks,
              LinearPriceAxis.maxTicks,
            ),
            reason: 'span $span at offset $offset',
          );
          checked++;
        }
      }
      expect(checked, greaterThan(9000));
    });

    test('picks the smallest step that keeps to five', () {
      // From 0 to 7: a step of 1 gives eight lines, 2 gives four.
      expect(LinearPriceAxis.stepFor(0, 7), 2);
      // From 0 to 10: 2 gives six lines (0…10), 2.5 gives five.
      expect(LinearPriceAxis.stepFor(0, 10), 2.5);
    });
  });

  group('ticksWithin', () {
    test('a gridline on the edge of the plot stays on it', () {
      expect(LinearPriceAxis.ticksWithin(0.3, 0.9, 0.1).length, 7);
      expect(LinearPriceAxis.ticksWithin(56000, 60000, 2000), [
        56000,
        58000,
        60000,
      ]);
    });
  });

  group('labels', () {
    test('a wide step reads in the short form', () {
      final axis = LinearPriceAxis.fit(_oneDay())!;

      expect(axis.labels(locale: 'en', currency: 'USD'), [
        r'$56K',
        r'$58K',
        r'$60K',
      ]);
      // German abbreviates only from a million on, so below it the axis
      // writes the grouped whole amount (#256), never `56000 $`.
      expect(axis.labels(locale: 'de', currency: 'USD'), [
        '56.000$_nbsp\$',
        '58.000$_nbsp\$',
        '60.000$_nbsp\$',
      ]);
    });

    test('the 1D capture labels every gridline differently, in every '
        'locale and currency', () {
      for (final rate in const [1.0, _usdToEur]) {
        final axis = LinearPriceAxis.fit([
          for (final price in _oneDay()) price * rate,
        ])!;
        for (final locale in const ['en', 'de']) {
          for (final currency in const ['USD', 'EUR']) {
            final labels = axis.labels(locale: locale, currency: currency);
            expect(
              labels.toSet(),
              hasLength(labels.length),
              reason: '$locale $currency at $rate: $labels',
            );
          }
        }
      }
    });

    test('a narrow step that the short form would round reads whole', () {
      // 45,700 to 45,900: five gridlines 50 apart. The short form would write
      // 45,750 as `€45.8K` — a gridline labelled with an amount it is not
      // on — so every label is the whole amount instead.
      final axis = LinearPriceAxis.fit(const [45710, 45890])!;
      expect(axis.step, 50);

      expect(axis.labels(locale: 'de', currency: 'EUR'), [
        '45.700$_nbsp€',
        '45.750$_nbsp€',
        '45.800$_nbsp€',
        '45.850$_nbsp€',
        '45.900$_nbsp€',
      ]);
      expect(axis.labels(locale: 'en', currency: 'EUR'), [
        '€45,700',
        '€45,750',
        '€45,800',
        '€45,850',
        '€45,900',
      ]);
    });

    test('one form for the whole axis, even where one label could be '
        'shorter', () {
      // 45,800 alone would read `$45.8K`; beside 45,750 it reads whole.
      final labels = LinearPriceAxis.fit(const [
        45710,
        45890,
      ])!.labels(locale: 'en', currency: 'USD');
      expect(labels, contains(r'$45,800'));
      expect(labels.where((label) => label.contains('K')), isEmpty);
    });

    test('an axis across a million in German is written whole all the way '
        'up, not in two forms', () {
      // German abbreviates only from a million on: `950.000 kr` beside
      // `1 Mio. kr` would read as two scales (#256).
      final axis = LinearPriceAxis.fit(const [900000, 1100000])!;
      expect(axis.ticks, [900000, 950000, 1000000, 1050000, 1100000]);

      expect(axis.labels(locale: 'de', currency: 'SEK'), [
        '900.000${_nbsp}kr',
        '950.000${_nbsp}kr',
        '1.000.000${_nbsp}kr',
        '1.050.000${_nbsp}kr',
        '1.100.000${_nbsp}kr',
      ]);
      // English abbreviates on both sides of the million, in one form.
      expect(axis.labels(locale: 'en', currency: 'SEK'), [
        'kr900K',
        'kr950K',
        'kr1M',
        'kr1.05M',
        'kr1.1M',
      ]);
    });

    test('below one unit the amount keeps its decimals', () {
      final axis = LinearPriceAxis.fit(const [0.121, 0.189])!;
      final labels = axis.labels(locale: 'en', currency: 'USD');

      expect(labels.toSet(), hasLength(labels.length));
      expect(labels, everyElement(startsWith(r'$0.')));
    });
  });
}
