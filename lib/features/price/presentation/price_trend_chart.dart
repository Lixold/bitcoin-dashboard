import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/format/money_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/linear_price_axis.dart';
import '../domain/log_price_axis.dart';
import '../../../core/history/price_history.dart';
import '../../../core/history/price_range.dart';

/// How the curve should be read, which is the only thing that changes its
/// drawing.
enum TrendChartTone {
  /// A full series from a current payload: the brand accent, solid.
  current,

  /// A full series the app is serving from cache past the age threshold.
  /// Neutral rather than accent — the shape is still true, the last point
  /// is simply not "now" any more, and the live price in the hero is
  /// newer than it.
  aged,

  /// Too few points to carry a direction: amber and dashed, with the
  /// points themselves marked. A solid line through five points looks
  /// exactly like a trend, which is the one thing this state must not do.
  sparse,
}

/// The evidence under the trend statement: the curve, the scale it is
/// read against, how many points it is made of, where it starts and that
/// it ends now.
///
/// **Every range draws a labelled price axis** (#228): dashed gridlines on
/// round amounts in the display currency, each labelled with its amount in
/// a measured gutter at the left. The figure above says how far the price
/// moved; the axis lets the reader check that against the curve without a
/// second figure. The look is the one the long range shipped with (#215),
/// and only where the gridlines fall differs:
///
/// - 1D to 1Y are linear, with three to five gridlines a round step apart
///   ([LinearPriceAxis]);
/// - `ALL` is logarithmic, with a gridline at every power of ten
///   ([LogPriceAxis]), and the title says so, because a reader who takes
///   that curve for a linear one misreads every step of it.
///
/// **No tooltips, no zoom, no pan, no crosshair, no second series.** The
/// gridlines are how an amount is read off the curve, and a finer reading
/// is a question this statement does not ask.
class PriceTrendChart extends StatelessWidget {
  const PriceTrendChart({
    super.key,
    required this.history,
    required this.range,
    required this.tone,
    this.money,
  });

  /// Chart height below [AppSpacing.wideLayoutBreakpoint] and at or above
  /// it. The design gives the wide layout a taller box because the curve
  /// gets wider there and a flat, wide box loses its shape.
  static const double compactHeight = 150;
  static const double wideHeight = 240;

  /// The height a chart takes in a [width]-wide window.
  ///
  /// The loading state asks too: a skeleton that does not hold the height
  /// the curve will take makes the whole screen jump when the series
  /// arrives.
  static double heightFor(double width) =>
      width >= AppSpacing.wideLayoutBreakpoint ? wideHeight : compactHeight;

  /// Stroke width of the curve, and the blur that gives it its glow.
  static const double lineWidth = 2;
  static const double glowBlur = 8;

  final PriceHistory history;
  final PriceRange range;
  final TrendChartTone tone;

  /// The display the axis amounts are read in.
  ///
  /// Without it, or without a `currency` on the document, the curve is
  /// drawn in the published numbers and its gridlines stay unlabelled: an
  /// axis amount under a guessed symbol is a wrong amount.
  final MoneyDisplay? money;

  /// Space between a gridline label and the plot.
  ///
  /// The gutter itself is not a constant: it is measured from the labels
  /// the chart is about to draw ([gutterFor]), because their width depends
  /// on the locale, the currency and the platform's monospace font —
  /// `100000 CHF` in German is half as wide again as `$100K` in English.
  static const double axisLabelGap = AppSpacing.s2;

  /// Width the gridline labels take at the left:
  /// the widest of [labels] laid out on one line in [style], plus
  /// [axisLabelGap], rounded up to a whole pixel.
  static double gutterFor(
    Iterable<String> labels, {
    required TextStyle style,
    required TextScaler textScaler,
    required TextDirection textDirection,
  }) {
    var widest = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: textDirection,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    return (widest + axisLabelGap).ceilToDouble();
  }

  /// Whether the gridlines carry amounts — only
  /// where the document names its currency and a display is given.
  bool get _hasAxisLabels => money != null && history.currency != null;

  /// Whether this chart is drawn on the logarithmic scale.
  bool get isLogarithmic => range.scale == PriceScale.logarithmic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final points = history.points;
    final colour = _colour(theme);
    final width = MediaQuery.sizeOf(context).width;
    final curve = _curve(locale);
    final labelStyle = _gridLabelStyle(theme);
    final labels = curve.labels;
    final gutter = labels == null
        ? 0.0
        : gutterFor(
            labels,
            // The label renders through [Text], which merges its style
            // into the ambient one; measure with the same merge, or the
            // font family the gutter is measured in is not the one drawn.
            style: DefaultTextStyle.of(context).style.merge(labelStyle),
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context),
          );

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.evidenceMaxWidth),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.s4),
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border.all(color: scheme.outline),
          borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    (isLogarithmic
                            ? l10n.priceTrendChartTitleLog
                            : l10n.priceTrendChartTitle)
                        .toUpperCase(),
                    style: AppTypography.monoCaption.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.s3),
                // Read off the series, never from a per-range constant:
                // the counts vary from day to day, and a number that
                // disagrees with the curve beside it is worse than none.
                Text(
                  (range.isDaily
                          ? l10n.priceTrendWeeklyCloses(points.length)
                          : l10n.priceTrendPoints(points.length))
                      .toUpperCase(),
                  style: AppTypography.monoLabel.copyWith(
                    color: AppColors.neutralFor(theme.brightness),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s3),
            SizedBox(
              height: heightFor(width),
              child: LineChart(_data(theme, curve, gutter, labelStyle, colour)),
            ),
            const SizedBox(height: AppSpacing.s2),
            // Under a labelled axis the start label moves in with the
            // curve, so it names the first point rather than the gutter.
            Padding(
              padding: EdgeInsets.only(left: gutter),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      _startLabel(locale, points.first.at),
                      style: _axisStyle(theme),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.s3),
                  Text(
                    l10n.priceTrendNow.toUpperCase(),
                    style: _axisStyle(theme),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  TextStyle _gridLabelStyle(ThemeData theme) => AppTypography.monoLabel
      .copyWith(color: AppColors.neutralFor(theme.brightness));

  TextStyle _axisStyle(ThemeData theme) => AppTypography.monoLabel.copyWith(
    color: AppColors.neutralFor(theme.brightness),
    letterSpacing: 1.1,
  );

  Color _colour(ThemeData theme) => switch (tone) {
    TrendChartTone.current => theme.colorScheme.primary,
    TrendChartTone.aged => AppColors.neutralFor(theme.brightness),
    TrendChartTone.sparse => AppColors.warningFor(theme.brightness),
  };

  /// The x label under the left edge: enough of the start to place it,
  /// and no more.
  ///
  /// A day needs the time, a year needs the year, and the three ranges in
  /// between are unambiguous with a day and a month.
  String _startLabel(String locale, DateTime at) {
    final local = at.toLocal();
    return switch (range) {
      PriceRange.oneDay => DateFormat.MMMd(locale).add_Hm().format(local),
      PriceRange.oneWeek ||
      PriceRange.oneMonth ||
      PriceRange.threeMonths => DateFormat.MMMd(locale).format(local),
      PriceRange.oneYear ||
      PriceRange.all => DateFormat.yMMM(locale).format(local),
    }.toUpperCase();
  }

  /// What the chart draws, in the coordinates it plots: the spots, the
  /// two ends of the plot, the gridlines and — where the gridlines carry
  /// amounts — the label of each.
  ///
  /// **The currency is applied before anything else**, on both scales: the
  /// axis is fitted to the amounts the reader reads, so the gridlines fall
  /// on round amounts of their currency (and on a log scale on its powers
  /// of ten), and the labels are amounts the reader can check against the
  /// figures above.
  _Curve _curve(String locale) {
    final points = history.points;
    final currency = history.currency;
    final display = money;
    double amountOf(double price) => display == null || currency == null
        ? price
        : display.displayedAmount(price, from: currency);
    final labelCurrency = _hasAxisLabels
        ? display!.displayedCurrency(currency!)
        : null;
    final amounts = [for (final point in points) amountOf(point.price)];

    // The x value is the timestamp itself, read from the point rather than
    // counted off its index. The spacing inside a document is nominal —
    // the last interval is always shorter, because the last point is
    // "now" — so an evenly spaced x axis would draw the end of every
    // series slightly wrong (ADR-0005).
    double xOf(int i) => points[i].at.millisecondsSinceEpoch.toDouble();

    // [PriceHistory] keeps only positive, finite prices and the statement
    // draws no chart for an empty series, so either axis always has a
    // point to fit.
    if (isLogarithmic) {
      final axis = LogPriceAxis.fit(amounts)!;
      return _Curve(
        spots: [
          for (var i = 0; i < points.length; i++)
            if (LogPriceAxis.toLog(amounts[i]) case final value?)
              FlSpot(xOf(i), value),
        ],
        minY: axis.minLog,
        maxY: axis.maxLog,
        gridlines: [for (final decade in axis.decades) decade.toDouble()],
        // One decade between two gridlines, in the plotted log values.
        step: 1,
        labels: labelCurrency == null
            ? null
            : [
                for (final decade in axis.decades)
                  LogPriceAxis.tickLabel(
                    decade,
                    locale: locale,
                    currency: labelCurrency,
                  ),
              ],
      );
    }

    final axis = LinearPriceAxis.fit(amounts)!;
    return _Curve(
      spots: [
        for (var i = 0; i < points.length; i++) FlSpot(xOf(i), amounts[i]),
      ],
      minY: axis.min,
      maxY: axis.max,
      gridlines: axis.ticks,
      step: axis.step,
      labels: labelCurrency == null
          ? null
          : axis.labels(locale: locale, currency: labelCurrency),
    );
  }

  LineChartData _data(
    ThemeData theme,
    _Curve curve,
    double gutter,
    TextStyle labelStyle,
    Color colour,
  ) {
    final labels = curve.labels;
    final gridColour = theme.colorScheme.outline;

    return LineChartData(
      minY: curve.minY,
      maxY: curve.maxY,
      minX: curve.spots.first.x,
      maxX: curve.spots.last.x,
      gridData: const FlGridData(show: false),
      extraLinesData: ExtraLinesData(
        // Under the curve: the gridlines are the scale it is read against,
        // not a mark drawn across it.
        extraLinesOnTop: false,
        horizontalLines: [
          for (final y in curve.gridlines)
            HorizontalLine(
              y: y,
              color: gridColour,
              strokeWidth: 1,
              dashArray: const <int>[3, 4],
            ),
        ],
      ),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        bottomTitles: const AxisTitles(),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: labels != null,
            reservedSize: gutter,
            // fl_chart asks for a title at every multiple of the step, the
            // same values the gridlines sit on; [_Curve.labelAt] matches
            // them back with a tolerance for the float arithmetic.
            interval: curve.step,
            minIncluded: false,
            maxIncluded: false,
            getTitlesWidget: (value, meta) {
              final label = curve.labelAt(value);
              if (label == null) return const SizedBox.shrink();
              return SideTitleWidget(
                meta: meta,
                space: axisLabelGap,
                fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: labelStyle,
                ),
              );
            },
          ),
        ),
      ),
      borderData: FlBorderData(show: false),
      // No touch handling: the gridlines are how an amount is read off
      // this curve, and a chart that highlights a point on hover promises
      // a finer reading the design does not give.
      lineTouchData: const LineTouchData(enabled: false),
      lineBarsData: [_bar(curve.spots, colour)],
    );
  }

  LineChartBarData _bar(List<FlSpot> spots, Color colour) => LineChartBarData(
    spots: spots,
    color: colour,
    barWidth: lineWidth,
    // **Never smoothed.** A spline through these points invents
    // prices between them and rounds off exactly the spikes a
    // reader is looking for.
    isCurved: false,
    isStrokeCapRound: true,
    dashArray: tone == TrendChartTone.sparse ? const <int>[6, 10] : null,
    dotData: FlDotData(
      // The points are drawn only where there are few enough to
      // count, which is the state where each one is a fact rather
      // than a pixel.
      show: tone == TrendChartTone.sparse,
      getDotPainter: (spot, percent, bar, index) =>
          FlDotCirclePainter(radius: 3, color: colour, strokeWidth: 0),
    ),
    shadow: Shadow(color: colour.withValues(alpha: 0.45), blurRadius: glowBlur),
  );
}

/// What a chart draws, in the values it plots — prices on a linear range,
/// `log10` of them on the logarithmic one: the curve, the two ends of the
/// plot, the gridlines, and the label of each gridline if they carry any.
class _Curve {
  const _Curve({
    required this.spots,
    required this.minY,
    required this.maxY,
    required this.gridlines,
    required this.step,
    required this.labels,
  });

  final List<FlSpot> spots;
  final double minY;
  final double maxY;

  /// The gridlines, lowest first.
  final List<double> gridlines;

  /// The distance between two gridlines.
  final double step;

  /// The label of each of [gridlines], in the same order, or `null` where
  /// the gridlines stay unlabelled.
  final List<String>? labels;

  /// The label of the gridline at [value], or `null` where none sits there.
  String? labelAt(double value) {
    final labels = this.labels;
    if (labels == null) return null;
    for (var i = 0; i < gridlines.length; i++) {
      if ((gridlines[i] - value).abs() <= step * 1e-6) return labels[i];
    }
    return null;
  }
}
