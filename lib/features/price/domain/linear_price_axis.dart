import 'dart:math' show ln10, log, pow;

import '../../../core/format/money_format.dart';

/// The vertical axis of a curve drawn on a linear price scale — the
/// counterpart of `LogPriceAxis` for the five ranges up to a year (#228).
///
/// It does what that class does for the logarithmic range, without a
/// widget: the range the plot spans, which round amounts fall inside it,
/// and what each of those gridlines is labelled with. The chart only draws
/// what it is given.
///
/// **Every value in here is already in the display currency.** The caller
/// converts first and fits second, so the gridlines fall on round amounts
/// of the currency the reader sees: 50,000 dollars is 43,044 euros, and a
/// gridline there would be labelled with an amount nobody would pick.
class LinearPriceAxis {
  const LinearPriceAxis({
    required this.min,
    required this.max,
    required this.step,
    required this.ticks,
  });

  /// Fits the axis around [prices], every one of them in the display
  /// currency.
  ///
  /// A price that is not a finite number is skipped. Returns `null` when
  /// nothing is left to fit.
  ///
  /// The plot is padded the way the linear chart has always padded it:
  /// [padding] of the span on both sides, so neither the lowest nor the
  /// highest point sits on the edge. A flat series has no span to take a
  /// share of, and gets one per cent of its price plus one unit either
  /// way, which draws the flat line in the middle.
  static LinearPriceAxis? fit(Iterable<double> prices) {
    double? low;
    double? high;
    for (final price in prices) {
      if (!price.isFinite) continue;
      if (low == null || price < low) low = price;
      if (high == null || price > high) high = price;
    }
    if (low == null || high == null) return null;

    final pad = high == low ? high.abs() * 0.01 + 1 : (high - low) * padding;
    final min = low - pad;
    final max = high + pad;
    final step = stepFor(min, max);
    return LinearPriceAxis(
      min: min,
      max: max,
      step: step,
      ticks: ticksWithin(min, max, step),
    );
  }

  /// Share of the span added above the highest and below the lowest point.
  static const double padding = 0.08;

  /// Fewest and most gridlines inside the plot.
  ///
  /// Fewer than three is not a scale — two lines say where two amounts
  /// are, not how far apart a step is. More than five crowds a 150-pixel
  /// chart until the labels touch.
  static const int minTicks = 3;
  static const int maxTicks = 5;

  /// The mantissas of a round step, in ascending order: 1, 2, 2.5 and 5
  /// times a power of ten.
  static const List<double> _mantissas = [1, 2, 2.5, 5];

  /// Relative slack for the floating-point error of `k × step`: a gridline
  /// that lies on the edge of the plot must not fall off it for that.
  static const double _epsilon = 1e-9;

  /// The lower and upper end of the plot, in the display currency.
  final double min;
  final double max;

  /// The distance between two gridlines.
  final double step;

  /// The gridlines inside the plot, lowest first — every multiple of
  /// [step] between [min] and [max].
  final List<double> ticks;

  /// The smallest round step that puts at most [maxTicks] gridlines
  /// between [min] and [max].
  ///
  /// **That step always puts at least [minTicks] there too.** The search
  /// starts at a tenth of a power of ten below the span, where there are
  /// at least ten gridlines, and walks up the 1–2–2.5–5 series. The step
  /// it stops at is at most twice the one before, whose gridlines were six
  /// or more; where it doubles, every other one of them is still a
  /// multiple, and the one place it does not (2 → 2.5) the span is at
  /// least ten steps of 2, so four of 2.5. The unit test walks both sides
  /// of every change of step to keep that true.
  static double stepFor(double min, double max) {
    final span = max - min;
    if (!(span > 0)) return 1;
    var exponent = (log(span) / ln10).floor() - 1;
    while (true) {
      for (final mantissa in _mantissas) {
        final step = mantissa * pow(10, exponent);
        if (ticksWithin(min, max, step).length <= maxTicks) return step;
      }
      exponent++;
    }
  }

  /// Every multiple of [step] between [min] and [max], both inclusive.
  static List<double> ticksWithin(double min, double max, double step) {
    final first = (min / step - _epsilon).ceil();
    final last = (max / step + _epsilon).floor();
    return [for (var k = first; k <= last; k++) k * step];
  }

  /// The label of every gridline, in [ticks] order, in [currency] and the
  /// reader's [locale].
  ///
  /// **The axis form where it says the exact amount, tells every gridline
  /// apart and reads the same all the way up; otherwise the whole
  /// amount.** The axis form is [formatMoneyAxis]: the short form where
  /// the locale abbreviates, the grouped whole amount where it does not
  /// (German `56.000 €`, #256). `$46K` reads at a glance on a year whose
  /// gridlines are 25,000 apart, but on a narrow day whose gridlines are
  /// 250 apart the short form rounds 45,750 to `$45.8K` and writes the same
  /// `46K` under two lines. There the whole amount without decimals is the
  /// one that is true: `45.750 €`. Below one unit, where a whole amount
  /// would be zero, the full amount with its decimals.
  ///
  /// All gridlines are labelled in one form — an axis that switches form
  /// half-way up reads as two scales. German abbreviates only from a
  /// million on, so an axis across that line (`950.000 kr`, `1 Mio. kr`)
  /// is written whole all the way up instead: `950.000 kr`, `1.000.000 kr`.
  List<String> labels({required String locale, required String currency}) {
    final whole = [
      for (final tick in ticks) formatMoneyWhole(locale, tick, currency),
    ];
    final short = [
      for (final tick in ticks) formatMoneyAxis(locale, tick, currency),
    ];
    final abbreviated = [
      for (var i = 0; i < ticks.length; i++) short[i] != whole[i],
    ];
    final uniform =
        abbreviated.every((value) => value) ||
        abbreviated.every((value) => !value);
    if (uniform && ticks.every(_compactIsExact) && _distinct(short)) {
      return short;
    }

    if (ticks.every(_isWhole) && _distinct(whole)) return whole;

    return [for (final tick in ticks) formatMoney(locale, tick, currency)];
  }

  /// Whether the short form writes [amount] without rounding it.
  ///
  /// `intl` writes the short form to three significant digits (`$45.5K`,
  /// `$1.25M`), so an amount is exact there when it has no more than three.
  static bool _compactIsExact(double amount) {
    if (amount == 0) return true;
    final magnitude = (log(amount.abs()) / ln10).floor();
    final scaled = amount / pow(10, magnitude - 2);
    return (scaled - scaled.roundToDouble()).abs() < 1e-6;
  }

  static bool _isWhole(double amount) =>
      (amount - amount.roundToDouble()).abs() < 1e-6;

  static bool _distinct(List<String> labels) =>
      labels.toSet().length == labels.length;
}
