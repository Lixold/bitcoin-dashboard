import 'package:bitcoin_dashboard/core/bands/band_scale.dart';
import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:flutter_test/flutter_test.dart';

enum _Level { calm, watch, alarm }

/// A scale with one inclusive and one exclusive bound, so both readings
/// of "on the line" are covered by the same fixture.
const BandScale<_Level> _scale = BandScale<_Level>(<Band<_Level>>[
  Band(_Level.calm, from: 0, tone: StatementTone.positive),
  Band(
    _Level.watch,
    from: 40,
    fromIsInclusive: false,
    tone: StatementTone.warning,
  ),
  Band(_Level.alarm, from: 80, tone: StatementTone.negative),
]);

void main() {
  group('bandFor', () {
    test('an inclusive bound belongs to the band above it', () {
      expect(_scale.bandFor(80).key, _Level.alarm);
      expect(_scale.bandFor(79.99).key, _Level.watch);
    });

    test('an exclusive bound belongs to the band below it', () {
      // The distinction #68 writes as "> 40 %": exactly 40.0 is not yet
      // the next level, a hair above it is.
      expect(_scale.bandFor(40).key, _Level.calm);
      expect(_scale.bandFor(40.0001).key, _Level.watch);
    });

    test('a value under the lowest bound still lands in a band', () {
      // The scale is total: the lowest band catches everything below it,
      // so no caller has to handle "no band".
      expect(_scale.bandFor(-12).key, _Level.calm);
    });

    test('the tone travels with the band', () {
      expect(_scale.bandFor(90).tone, StatementTone.negative);
      expect(_scale.bandFor(50).tone, StatementTone.warning);
      expect(_scale.bandFor(0).tone, StatementTone.positive);
    });
  });

  group('bounds', () {
    test('upperBoundOf is the next band down the list', () {
      expect(_scale.upperBoundOf(_scale.bands.first), 40);
      expect(_scale.upperBoundOf(_scale.bands[1]), 80);
    });

    test('the last band is unbounded', () {
      // A ceiling is a property of the axis that draws the scale, not of
      // the classification — the distance to the all-time high has none.
      expect(_scale.upperBoundOf(_scale.bands.last), isNull);
    });

    test('boundaries are the interior bounds only', () {
      // Where the verdict changes. The lowest band's `from` is where the
      // scale starts, not a line a reading crosses.
      expect(_scale.boundaries, [40, 80]);
    });
  });
}
