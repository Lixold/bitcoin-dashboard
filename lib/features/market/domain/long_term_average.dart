import '../../../core/bands/band_scale.dart';
import '../../../core/history/price_history.dart';
import 'average_band.dart';

/// How far the price sits above or below its 200-week average (F02.3,
/// #35).
///
/// Computed in the app from `history-ALL.json` — one weekly close per
/// point, the current week's latest price last — as pure logic, so every
/// number on the statement can be tested without a wire:
///
/// - **price:** the last point of the series;
/// - **average:** the arithmetic mean of the last [window] points, the
///   current week included;
/// - **distance:** `(price / average − 1) × 100`.
///
/// **Fewer than [window] points is no reading.** [from] returns `null`
/// then, and the screen says why instead of averaging what it has: a mean
/// over 150 weeks is a different figure under the same name.
class LongTermAverage {
  const LongTermAverage({
    required this.price,
    required this.average,
    required this.closes,
  });

  /// How many weekly closes the average spans: 200 weeks, about four
  /// years.
  static const int window = 200;

  /// The reading for [history], or `null` when it holds fewer than
  /// [window] points.
  static LongTermAverage? from(PriceHistory history) =>
      fromCloses([for (final point in history.points) point.price]);

  /// The reading for [closes], oldest first, or `null` when there are
  /// fewer than [window] of them.
  static LongTermAverage? fromCloses(List<double> closes) {
    if (closes.length < window) return null;
    var sum = 0.0;
    for (final close in closes.skip(closes.length - window)) {
      sum += close;
    }
    return LongTermAverage(
      price: closes.last,
      average: sum / window,
      closes: closes.length,
    );
  }

  /// The latest price, in the currency its document publishes.
  final double price;

  /// The mean of the last [window] weekly closes, in the same currency.
  final double average;

  /// How many weekly closes the published series holds in all.
  final int closes;

  /// `(price / average − 1) × 100` — the same in every currency, because
  /// both amounts are converted by the same rate.
  double get distancePercent => (price / average - 1) * 100;

  /// The band [distancePercent] falls into, read on
  /// [averageDistanceScale] at full precision — never on the rounded
  /// figure the screen shows.
  Band<AverageBand> get band => averageDistanceScale.bandFor(distancePercent);
}
