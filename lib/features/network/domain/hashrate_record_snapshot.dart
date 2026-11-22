import '../../../core/bands/band_scale.dart';
import 'hashrate_record.dart';
import 'hashrate_snapshot.dart';

/// Daily points the series must carry before it is read as the whole
/// history (decision 8 of #120). The full series has more than 6,500; a
/// body with fewer than 1,000 is not the payload the record is taken from.
const int hashrateRecordMinimumPoints = 1000;

/// Days in the window both sides of the comparison are averaged over.
const int hashrateRecordWindowDays = hashrateWindowDays;

/// Seconds between two daily points of the series.
const int _secondsPerDay = 86400;

/// Trailing points that must be one day apart and ascending: the current,
/// partial day and the seven complete ones the current mean is taken on.
const int _checkedTail = hashrateRecordWindowDays + 1;

/// How far `currentHashrate` may sit from the last week's mean before the
/// reading is taken to be in another unit or broken (decision 8).
const double _plausibleFactor = 3;

/// One reading of `GET /api/v1/mining/hashrate/all` on mempool.space
/// (#120, ADR-0005): the current 7-day mean against the highest 7-day
/// mean the series has ever held.
///
/// Holds those two means, the days they cover and nothing else of the
/// series. `difficulty`, `currentDifficulty` and `currentHashrate` arrive
/// too; `currentHashrate` is read only to check the payload's unit and is
/// not kept — a spot reading against a mean mixes two kinds of figure
/// (decision 2).
class HashrateRecordSnapshot {
  const HashrateRecordSnapshot({
    required this.currentAverage,
    required this.currentStart,
    required this.currentEnd,
    required this.recordAverage,
    required this.recordStart,
    required this.recordEnd,
    required this.observedAt,
  });

  /// Parses the endpoint's body.
  ///
  /// **Every recent hashrate is beyond a signed 64-bit integer, and the
  /// payload does not say so.** One body carries digit-only integers of up
  /// to 21 digits, exponent floats and, in the early years, plain floats.
  /// Dart decodes an integer literal above `2^63-1` as a `double` and one
  /// at or below it as an `int`, so every value is read as [num] and
  /// converted with `toDouble()` here; nothing above the model casts a
  /// hashrate to `int` (as in #116).
  ///
  /// **Both sides are 7-day means (decision 2).** The last point carries
  /// the current UTC day and may be partial, so it is dropped; the current
  /// level is the mean of the seven complete days before it. The record is
  /// the highest mean of seven consecutive daily points — each one day
  /// after the one before — anywhere in the series. A window across the
  /// series' one irregular gap, the first two points of 2009, is not seven
  /// consecutive days and is skipped. The highest single day is not used:
  /// it is a spike, not a level the network held.
  ///
  /// Throws [FormatException] when the series has fewer than
  /// [hashrateRecordMinimumPoints] points, when its timestamps do not
  /// ascend, when its last eight points are not one day apart, when a
  /// value is missing or not a finite non-negative number, or when
  /// `currentHashrate` is not within a factor of three of the current
  /// mean (decision 8). A half-parsed reading would put a record on screen
  /// that nobody published, so the whole reading fails and the screen
  /// shows its error state.
  factory HashrateRecordSnapshot.fromJson(
    Map<String, dynamic> json, {
    required DateTime observedAt,
  }) {
    final series = json['hashrates'];
    if (series is! List) {
      throw const FormatException('mempool.space: "hashrates" is not a list');
    }
    if (series.length < hashrateRecordMinimumPoints) {
      throw FormatException(
        'mempool.space: "hashrates" has ${series.length} points, '
        'fewer than $hashrateRecordMinimumPoints',
      );
    }

    final points = [for (final point in series) _Point.fromJson(point)];
    for (var i = 1; i < points.length; i++) {
      if (points[i].timestamp <= points[i - 1].timestamp) {
        throw const FormatException(
          'mempool.space: "hashrates" timestamps do not ascend',
        );
      }
    }
    for (var i = points.length - _checkedTail + 1; i < points.length; i++) {
      if (points[i].timestamp - points[i - 1].timestamp != _secondsPerDay) {
        throw const FormatException(
          'mempool.space: the last "hashrates" points are not one day apart',
        );
      }
    }

    // Drop the current, possibly partial, day.
    final complete = points.sublist(0, points.length - 1);
    final currentEndIndex = complete.length - 1;
    final currentAverage = _windowMean(complete, currentEndIndex)!;
    if (currentAverage <= 0) {
      throw const FormatException(
        'mempool.space: the last seven complete days average no hashrate',
      );
    }

    final current = json['currentHashrate'];
    if (current is! num || current.isNaN || current.isInfinite) {
      throw const FormatException(
        'mempool.space: "currentHashrate" is not a number',
      );
    }
    final ratio = current.toDouble() / currentAverage;
    if (ratio > _plausibleFactor || ratio < 1 / _plausibleFactor) {
      throw const FormatException(
        'mempool.space: "currentHashrate" is not within a factor of three '
        'of the last week',
      );
    }

    // The current week is one of the windows, so the record is never below
    // it. A tie with this week keeps this week; among earlier weeks of the
    // same mean, the first to reach it keeps the record.
    var recordAverage = currentAverage;
    var recordEndIndex = currentEndIndex;
    for (var end = hashrateRecordWindowDays - 1; end < currentEndIndex; end++) {
      final mean = _windowMean(complete, end);
      if (mean != null && mean > recordAverage) {
        recordAverage = mean;
        recordEndIndex = end;
      }
    }

    return HashrateRecordSnapshot(
      currentAverage: currentAverage,
      currentStart:
          complete[currentEndIndex - hashrateRecordWindowDays + 1].day,
      currentEnd: complete[currentEndIndex].day,
      recordAverage: recordAverage,
      recordStart: complete[recordEndIndex - hashrateRecordWindowDays + 1].day,
      recordEnd: complete[recordEndIndex].day,
      observedAt: observedAt,
    );
  }

  /// The mean of the last seven complete daily values, in H/s.
  final double currentAverage;

  /// The first and last day of the current week, as UTC midnights.
  final DateTime currentStart;
  final DateTime currentEnd;

  /// The highest mean of seven consecutive daily values, in H/s.
  final double recordAverage;

  /// The first and last day of the record week, as UTC midnights. The
  /// record is named by [recordEnd], the day its window ended.
  final DateTime recordStart;
  final DateTime recordEnd;

  /// When this app received the reading.
  final DateTime observedAt;

  /// The current mean's distance to the record, in percent, signed: zero
  /// at the record, negative below it.
  double get distancePercent => (currentAverage / recordAverage - 1) * 100;

  /// The distance as the reader sees it: rounded to one decimal.
  double get shownDistancePercent =>
      HashrateSnapshot.shownChange(distancePercent);

  /// Where the hashrate stands, read on [shownDistancePercent] so the
  /// verdict can never contradict the figure beside it: a raw −3.04 %
  /// shows as "3.0" and reads "at record".
  Band<HashrateRecord> get band =>
      hashrateRecordScale.bandFor(shownDistancePercent);

  /// The mean of the seven points ending at [end], or null when they are
  /// not seven consecutive days.
  static double? _windowMean(List<_Point> points, int end) {
    final start = end - hashrateRecordWindowDays + 1;
    var sum = 0.0;
    for (var i = start; i <= end; i++) {
      if (i > start &&
          points[i].timestamp - points[i - 1].timestamp != _secondsPerDay) {
        return null;
      }
      sum += points[i].hashrate;
    }
    return sum / hashrateRecordWindowDays;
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
    final hashrate = json['avgHashrate'];
    // Zero is a real reading: the first days of 2009 carry it.
    if (hashrate is! num ||
        hashrate.isNaN ||
        hashrate.isInfinite ||
        hashrate < 0) {
      throw const FormatException(
        'mempool.space: "avgHashrate" is not a non-negative number',
      );
    }
    return _Point(timestamp, hashrate.toDouble());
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
