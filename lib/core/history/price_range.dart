import '../market/market_snapshot.dart';

/// How a range's curve is scaled vertically.
enum PriceScale {
  /// Price against height, as shipped for every range up to a year.
  linear,

  /// `log10(price)` against height, with gridlines at powers of ten
  /// (`LogPriceAxis`). Over a series that spans five orders of magnitude a
  /// linear axis draws everything before the last few years as a flat line
  /// on the floor.
  logarithmic,
}

/// The six ranges the published history covers.
///
/// **The key is the file name, and the file name is case-sensitive.**
/// `history-1D.json` is served, `history-1d.json` returns 404, so the
/// upper-case spelling is the value rather than something [path] derives
/// from a lower-case name.
///
/// The first five come out of `cron-history`'s fifteen-minute run.
/// [all] is the long-range series since 2010 (#44, #215): one weekly close
/// per point, rewritten once a day, and read from `history-ALL.json` alone
/// — it never falls back to, or splices in, the five shorter ranges.
enum PriceRange {
  oneDay('1D'),
  oneWeek('1W'),
  oneMonth('1M'),
  threeMonths('3M'),
  oneYear('1Y'),
  all('ALL');

  const PriceRange(this.key);

  /// The document's `range` field, and the upper-case part of its name.
  final String key;

  /// Path of this range's document under `CdnClient.host`.
  String get path => 'data/history-$key.json';

  /// Entry name inside the shared CDN cache box — one per range, so a
  /// switch back and forth costs no second request.
  ///
  /// Hyphenated like the two entries already in that box (`market`,
  /// `network-health`): the box is one namespace and reads better for it.
  String get cacheKey => 'history-$key';

  /// How the curve of this range is scaled.
  ///
  /// Only [all] is logarithmic: the five shorter ranges move within a
  /// factor of two or three, where a linear axis is the honest one.
  PriceScale get scale =>
      this == all ? PriceScale.logarithmic : PriceScale.linear;

  /// Whether the producer rewrites this range's document once a day
  /// rather than every fifteen minutes.
  ///
  /// The statement reads it to say "updated daily" in place of the live
  /// dot: a file that is ten hours old is current for this range, and a
  /// pulsing dot over it would claim a liveness it does not have.
  bool get isDaily => this == all;

  /// Age past which this range's document is stale.
  ///
  /// The five fast ranges share `market.json`'s 45 minutes — one producer,
  /// one run. [all] is rewritten once a day, so a healthy file is up to
  /// about 24 h 15 min old (ADR-0005); it takes the 26 hours the other
  /// daily documents use, `stalePayloadAge` in the network feature.
  Duration get staleAge => isDaily ? const Duration(hours: 26) : marketStaleAge;

  /// Age past which the stale hint gains the alert glyph.
  ///
  /// For [all] that is 48 hours — the watchdog's `ALL_MAX_AGE`, one
  /// certainly missed rewrite and most of a second. The day the fast
  /// ranges use would be exactly where a healthy daily file already sits.
  Duration get longStaleAge =>
      isDaily ? const Duration(hours: 48) : marketLongStaleAge;
}
