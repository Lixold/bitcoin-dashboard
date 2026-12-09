import 'dart:math' show ln10, log, pow;

import '../../../core/format/money_format.dart';

/// The vertical axis of a curve drawn on a logarithmic price scale.
///
/// fl_chart has no logarithmic axis, so the chart plots `log10(price)` and
/// this class does everything that mapping needs, without a widget: a
/// price into the plotted value, the range the plot spans, which powers of
/// ten fall inside it, and the amount each of those gridlines is labelled
/// with. The chart only draws what it is given.
///
/// **Every value in here is already in the display currency.** The caller
/// converts first and takes the log second (#215): the gridlines sit at
/// powers of ten of the currency the reader sees, and a power of ten in
/// dollars is not one in euros.
class LogPriceAxis {
  const LogPriceAxis({
    required this.minLog,
    required this.maxLog,
    required this.decades,
  });

  /// Fits the axis around [prices], every one of them in the display
  /// currency.
  ///
  /// A price that is not a positive finite number has no logarithm and is
  /// skipped — `PriceHistory` already drops those, so this is the second
  /// guard, not the first. Returns `null` when nothing is left to fit.
  ///
  /// The span is padded by [padding] of itself on both sides, the same
  /// share the linear chart pads by, so neither the lowest nor the highest
  /// point sits on the edge of the plot. A series with one distinct price
  /// gets half a decade either way: there is no span to take a share of,
  /// and a flat line belongs in the middle.
  static LogPriceAxis? fit(Iterable<double> prices) {
    double? low;
    double? high;
    for (final price in prices) {
      final value = toLog(price);
      if (value == null) continue;
      if (low == null || value < low) low = value;
      if (high == null || value > high) high = value;
    }
    if (low == null || high == null) return null;

    final span = high - low;
    final pad = span == 0 ? 0.5 : span * padding;
    final minLog = low - pad;
    final maxLog = high + pad;
    return LogPriceAxis(
      minLog: minLog,
      maxLog: maxLog,
      decades: decadesWithin(minLog, maxLog),
    );
  }

  /// Share of the span added above the highest and below the lowest point.
  static const double padding = 0.08;

  /// Slack for the floating-point error of a logarithm: `log10(1000)` is
  /// 2.9999999999999996, and a gridline must not fall off the axis for it.
  static const double _epsilon = 1e-9;

  /// The lower and upper end of the plot, as `log10` of a price.
  final double minLog;
  final double maxLog;

  /// The exponents `n` whose gridline `10^n` lies inside the plot, lowest
  /// first. Only those are drawn — a gridline outside the series' range
  /// would stretch the axis to reach a price the series never had.
  final List<int> decades;

  /// `log10(price)`, or `null` for a price that has no logarithm.
  static double? toLog(double price) {
    if (!price.isFinite || price <= 0) return null;
    return log(price) / ln10;
  }

  /// The price a plotted value stands for: `10^value`.
  static double fromLog(double value) => pow(10, value).toDouble();

  /// The exponents of every power of ten between [minLog] and [maxLog],
  /// both inclusive.
  static List<int> decadesWithin(double minLog, double maxLog) => [
    for (
      var exponent = (minLog - _epsilon).ceil();
      exponent <= (maxLog + _epsilon).floor();
      exponent++
    )
      exponent,
  ];

  /// The label of the gridline at `10^decade`, in [currency] and the
  /// reader's [locale].
  ///
  /// **An amount, never an exponent.** Below one unit it is the full
  /// amount (`$0.10`), from one unit on the short form `intl` writes for
  /// the locale (`$1.00`, `$1K`, `$100K`; German `1000 $`, `1 Mio. $`) —
  /// the formatters every other amount in the app goes through.
  static String tickLabel(
    int decade, {
    required String locale,
    required String currency,
  }) {
    final amount = fromLog(decade.toDouble());
    return amount < 1
        ? formatMoney(locale, amount, currency)
        : formatMoneyCompact(locale, amount, currency);
  }

  /// Where [value] — already a `log10` — sits between the floor and the
  /// top of the plot: 0 on the floor, 1 at the top.
  double fraction(double value) => (value - minLog) / (maxLog - minLog);
}
