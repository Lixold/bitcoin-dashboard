import '../../../core/bands/band_scale.dart';
import 'hashrate_trend.dart';

/// Days in each of the two windows the weekly trend compares.
const int hashrateWindowDays = 7;

/// Daily points the window must carry: two complete weeks plus the
/// current, possibly partial, day that is dropped (decision 1 of #116).
const int hashrateMinimumPoints = 2 * hashrateWindowDays + 1;

/// Hashes per second in one exahash per second, the unit the statement
/// shows.
const double hashesPerExahash = 1e18;

/// Seconds between two daily points of the series.
const int _secondsPerDay = 86400;

/// How far `currentHashrate` may sit from the last week's mean before the
/// reading is taken to be in another unit or broken (decision 7 of #116).
const double _plausibleFactor = 3;

/// One reading of `GET /api/v1/mining/hashrate/1m` on mempool.space
/// (#116, ADR-0005).
///
/// Holds the current reading and the two 7-day means the weekly trend
/// compares — nothing else of the series. `difficulty` and
/// `currentDifficulty` arrive too and are ignored on purpose: the
/// difficulty statement reads its own endpoint (#46).
class HashrateSnapshot {
  const HashrateSnapshot({
    required this.currentHashrate,
    required this.lastWeekAverage,
    required this.previousWeekAverage,
    required this.lastWeekStart,
    required this.lastWeekEnd,
    required this.previousWeekStart,
    required this.previousWeekEnd,
    required this.observedAt,
  });

  /// Parses the endpoint's body.
  ///
  /// **Every hashrate is beyond a signed 64-bit integer, and the payload
  /// does not say so.** Around 1e21 H/s, the same field arrives as a
  /// digit-only integer literal (`867196770427240300000`) on some days and
  /// as an exponent float (`1.093159018523595e+21`) on others. Each is
  /// read as [num] and converted with `toDouble()` here, the one place it
  /// happens; nothing above the model ever casts a hashrate to `int`.
  ///
  /// **The trend is a mean against a mean (decision 1).** The last point
  /// carries the current UTC day and may be partial, so it is dropped; the
  /// mean of the seven complete days before it is compared with the mean
  /// of the seven before those.
  ///
  /// Throws [FormatException] when the series is shorter than
  /// [hashrateMinimumPoints], when its points are not one day apart and
  /// ascending, when a value is missing, not a finite positive number, or
  /// when `currentHashrate` is not within a factor of three of the last
  /// week's mean (decision 7). A half-parsed reading would put a trend on
  /// screen that nobody published, so the whole reading fails and the
  /// screen shows its error state.
  factory HashrateSnapshot.fromJson(
    Map<String, dynamic> json, {
    required DateTime observedAt,
  }) {
    final series = json['hashrates'];
    if (series is! List) {
      throw const FormatException('mempool.space: "hashrates" is not a list');
    }
    if (series.length < hashrateMinimumPoints) {
      throw FormatException(
        'mempool.space: "hashrates" has ${series.length} points, '
        'fewer than $hashrateMinimumPoints',
      );
    }

    final points = [for (final point in series) _Point.fromJson(point)];
    for (var i = 1; i < points.length; i++) {
      if (points[i].timestamp - points[i - 1].timestamp != _secondsPerDay) {
        throw const FormatException(
          'mempool.space: "hashrates" points are not one day apart and '
          'ascending',
        );
      }
    }

    // Drop the current, possibly partial, day; keep the 14 before it.
    final complete = points.sublist(
      points.length - hashrateMinimumPoints,
      points.length - 1,
    );
    final previousWeek = complete.sublist(0, hashrateWindowDays);
    final lastWeek = complete.sublist(hashrateWindowDays);

    final current = _hashrate(json['currentHashrate'], 'currentHashrate');
    final lastWeekAverage = _mean(lastWeek);
    final ratio = current / lastWeekAverage;
    if (ratio > _plausibleFactor || ratio < 1 / _plausibleFactor) {
      throw const FormatException(
        'mempool.space: "currentHashrate" is not within a factor of three '
        'of the last week',
      );
    }

    return HashrateSnapshot(
      currentHashrate: current,
      lastWeekAverage: lastWeekAverage,
      previousWeekAverage: _mean(previousWeek),
      lastWeekStart: lastWeek.first.day,
      lastWeekEnd: lastWeek.last.day,
      previousWeekStart: previousWeek.first.day,
      previousWeekEnd: previousWeek.last.day,
      observedAt: observedAt,
    );
  }

  /// The current reading, in H/s: mempool.space's estimate from the most
  /// recent blocks.
  final double currentHashrate;

  /// The mean of the last seven complete daily values, in H/s.
  final double lastWeekAverage;

  /// The mean of the seven complete days before those, in H/s.
  final double previousWeekAverage;

  /// The first and last complete day of the last week, as UTC midnights.
  final DateTime lastWeekStart;
  final DateTime lastWeekEnd;

  /// The first and last day of the week before, as UTC midnights.
  final DateTime previousWeekStart;
  final DateTime previousWeekEnd;

  /// When this app received the reading. The endpoint's own timestamps are
  /// day boundaries, not the time of the reading.
  final DateTime observedAt;

  /// The change of the last week's mean against the week before, in
  /// percent, signed.
  double get changePercent => (lastWeekAverage / previousWeekAverage - 1) * 100;

  /// The change as the reader sees it: rounded to one decimal.
  double get shownChangePercent => shownChange(changePercent);

  /// Which way the hashrate went, read on [shownChangePercent] so the
  /// verdict can never contradict the figure beside it: a raw +3.04 %
  /// shows as "3.0" and reads "held", not "rose" (as in #46).
  Band<HashrateTrend> get trend =>
      hashrateTrendScale.bandFor(shownChangePercent);

  /// [percent] rounded to one decimal, halves away from zero.
  static double shownChange(double percent) => (percent * 10).round() / 10;

  static double _mean(List<_Point> points) =>
      points.fold<double>(0, (sum, point) => sum + point.hashrate) /
      points.length;

  static double _hashrate(Object? value, String field) {
    if (value is! num || value.isNaN || value.isInfinite || value <= 0) {
      throw FormatException('mempool.space: "$field" is not a positive number');
    }
    return value.toDouble();
  }
}

/// One daily point of the series.
class _Point {
  const _Point(this.timestamp, this.hashrate);

  factory _Point.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      throw const FormatException(
        'mempool.space: a "hashrates" point is not an object',
      );
    }
    final timestamp = json['timestamp'];
    if (timestamp is! int) {
      throw const FormatException(
        'mempool.space: a "hashrates" timestamp is not whole seconds',
      );
    }
    return _Point(
      timestamp,
      HashrateSnapshot._hashrate(json['avgHashrate'], 'avgHashrate'),
    );
  }

  /// Seconds since the epoch, at 00:00 UTC of the day.
  final int timestamp;

  /// The day's average hashrate, in H/s.
  final double hashrate;

  DateTime get day => DateTime.fromMillisecondsSinceEpoch(
    timestamp * Duration.millisecondsPerSecond,
    isUtc: true,
  );
}
