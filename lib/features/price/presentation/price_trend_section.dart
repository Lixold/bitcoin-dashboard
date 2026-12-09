import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/format/money_format.dart';
import '../../../core/format/percent_format.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/time/clock.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/segmented_control.dart';
import '../../../core/widgets/statement.dart';
import '../../../core/widgets/statement_figure.dart';
import '../../../core/widgets/notice_pill.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../settings/data/money_display_provider.dart';
import '../data/history_provider.dart';
import '../domain/market_snapshot.dart';
import '../domain/price_history.dart';
import '../domain/price_range.dart';
import '../domain/price_trend.dart';
import 'price_statement_parts.dart';
import 'price_trend_chart.dart';

/// Which way the price has gone over the range the reader picked.
///
/// **The range strip is part of the statement, not part of the chart.**
/// Picking `1W` instead of `1Y` changes the verdict word, the figure and
/// the sentence, not just what the curve is drawn from — so the control
/// sits above the verdict, in the slot [Statement.selection] exists for.
/// A strip in the chart header would say it only re-draws a picture.
class PriceTrendSection extends ConsumerWidget {
  const PriceTrendSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final range = ref.watch(selectedPriceRangeProvider);
    final historyAsync = ref.watch(historyProvider(range));
    // Read here rather than inside the `data` branch: a `when` callback
    // runs during this build, but a watch that only happens on one branch
    // reads as conditional and is the shape riverpod_lint warns about.
    final now = ref.watch(clockProvider)();
    // Read on every range for the same reason; only `ALL` renders amounts.
    final money = ref.watch(moneyDisplayProvider);

    return historyAsync.when(
      loading: () => _TrendLoading(range: range),
      // The one state where the range strip goes too: the document behind
      // every range comes from the same place, so a reader who could
      // switch would only reach the same failure six times. The retry is
      // the way out.
      error: (_, _) =>
          _TrendError(onRetry: () => ref.invalidate(historyProvider(range))),
      data: (history) =>
          // `ALL` states amounts and draws its axis in them, and while the
          // rates are still on their way no amount can be drawn in the
          // reader's currency: an unconverted one under their symbol is a
          // wrong number. The statement waits with the rest of the screen.
          range == PriceRange.all && money.isPending
          ? _TrendLoading(range: range)
          : _TrendStatement(
              history: history,
              range: range,
              now: now,
              money: money,
            ),
    );
  }
}

/// The movement statement, in each of the four shapes its series can take.
///
/// | series | verdict and figure | evidence |
/// |---|---|---|
/// | full | stated | the curve |
/// | full, past the age threshold | stated | the curve, in neutral |
/// | under [PriceTrend.minPoints] | dropped | the points, dashed |
/// | none at all | dropped | nothing — no empty frame |
///
/// **A short series is not a thin trend, it is no trend.** A line through
/// five points looks exactly like a direction and is not one, so the
/// verdict and the figure fall away together and the sentence says why.
/// The other ranges stay selectable throughout: a strip that disappeared
/// on the one range that is short would strand the reader on it.
class _TrendStatement extends StatelessWidget {
  const _TrendStatement({
    required this.history,
    required this.range,
    required this.now,
    required this.money,
  });

  final PriceHistory history;
  final PriceRange range;
  final DateTime now;
  final MoneyDisplay money;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final freshness = history.freshnessAt(now, range);
    final trend = PriceTrend.from(history);
    final points = history.points.length;
    final tone = trend == null ? StatementTone.warning : trend.band.tone;

    return Statement(
      category: StatementCategory(
        label: l10n.priceTrendCategory,
        // A daily document is current at ten hours old and live at no
        // age: it carries no live dot, and says how often it is written
        // so that "10 h ago" reads as on time rather than as late.
        isLive: freshness == PayloadFreshness.fresh && !range.isDaily,
        trailing: [
          l10n.priceMarketAsOf(priceStamp(locale, history.fetchedAt)),
          priceAge(l10n, history.ageAt(now)),
          if (range.isDaily) l10n.priceTrendUpdatedDaily,
        ],
      ),
      selection: _RangePicker(selected: range),
      notice: _notice(l10n, freshness, trend, points),
      verdict: trend == null
          ? null
          : StatementVerdict(
              verdict: trend.verdict.label(l10n),
              badgeLabel: trend.verdict.badge(l10n),
              tone: tone,
              // Short enough for a tooltip, so the trigger carries the
              // whole explanation rather than promising a sheet.
              infoLabel: l10n.priceTrendInfo,
            ),
      figures: trend == null
          ? null
          : range == PriceRange.all
          ? _amounts(l10n, locale)
          : StatementFigure(
              // The sign belongs to the figure: "9.6 %" over a period
              // does not say which way, and this statement is only about
              // which way.
              value: '${formatSignedPercent(locale, trend.changePercent)} %',
              unit: l10n.priceTrendPeriod(_period(l10n, trend)),
            ),
      // **The insight slot stays empty while there is a verdict.** The
      // word, its badge and the unit under the figure already say what
      // "+21.5 %" means, and a tinted block repeating it would be the
      // third one down this screen — which is what the price screen is
      // meant not to look like. The two market statements below leave
      // the slot empty for the same reason.
      //
      // It is filled only where the verdict is gone: a series too short
      // or too empty to carry a direction has nothing else to explain
      // why nothing is being claimed.
      insight: trend != null
          ? null
          : InsightPill(
              category: l10n.priceTrendSparseCategory,
              text: points == 0
                  ? l10n.priceTrendEmptyInsight
                  // The expected count is what this statement needs, not
                  // what the producer published: the per-range counts
                  // move from day to day, so a reader compared against
                  // one of those would be told they are missing points
                  // nobody promised.
                  : l10n.priceTrendSparseInsight(points, PriceTrend.minPoints),
              tone: tone,
            ),
      // No points, no card. An outlined box with nothing drawn in it is
      // the empty frame CLAUDE.md §5 rules out; the sentence above
      // already says there is nothing to show.
      evidence: points == 0
          ? null
          : PriceTrendChart(
              history: history,
              range: range,
              tone: trend == null
                  ? TrendChartTone.sparse
                  : freshness == PayloadFreshness.fresh
                  ? TrendChartTone.current
                  : TrendChartTone.aged,
              money: money,
            ),
    );
  }

  /// The notices this statement can carry, in the order they are read.
  ///
  /// **Both can be true at once.** A series can be short *and* older than
  /// the threshold, and the two say different things — one about what the
  /// series can support, one about when it was written. Neither replaces
  /// the other, so both are shown.
  Widget? _notice(
    AppL10n l10n,
    PayloadFreshness freshness,
    PriceTrend? trend,
    int points,
  ) {
    final notices = <Widget>[
      if (points == 0)
        NoticePill(
          text: l10n.priceTrendEmptyNotice.toUpperCase(),
          showAlert: true,
        )
      else if (trend == null)
        NoticePill(
          text: l10n
              .priceTrendSparseNotice(points, PriceTrend.minPoints)
              .toUpperCase(),
          showAlert: true,
        ),
      if (freshness != PayloadFreshness.fresh)
        PriceStaleNotice(
          fetchedAt: history.fetchedAt,
          age: history.ageAt(now),
          freshness: freshness,
        ),
    ];

    if (notices.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < notices.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.s3),
          notices[i],
        ],
      ],
    );
  }

  /// The `ALL` figure: where the price is now, and where it started.
  ///
  /// **Two amounts, not a percentage.** From $0.09 to $47,461 is a change
  /// of some +55,000,000 %, a figure that is true and reads as nothing.
  /// The two ends of the series are what the statement claims — "from
  /// under ten cents to today's price" — so they are what it shows, in
  /// the reader's currency, converted before anything else is done with
  /// them.
  ///
  /// The start date is the first week's own date, read in UTC: the weeks
  /// of this document begin on a Monday 00:00 UTC (ADR-0005), and a
  /// reader west of Greenwich would otherwise be told it began on a
  /// Sunday. Without a `currency` on the document there is no amount to
  /// state, and the verdict stands alone.
  Widget? _amounts(AppL10n l10n, String locale) {
    final currency = history.currency;
    if (currency == null) return null;
    final first = history.points.first;
    final last = history.points.last;
    return StatementFigure(
      value: money.format(locale, last.price, from: currency),
      unit: l10n.priceTrendSince(
        DateFormat.yMMMd(locale).format(first.at.toUtc()),
        money.format(locale, first.price, from: currency),
      ),
      unitBelow: true,
    );
  }

  /// The span the change was measured over, said in the unit that reads.
  String _period(AppL10n l10n, PriceTrend trend) => trend.readsInHours
      ? l10n.priceTrendSpanHours(trend.spanHours)
      : l10n.priceTrendSpanDays(trend.spanDays);
}

/// The six ranges, as one connected strip across the statement.
///
/// The labels are translation keys rather than literals: German
/// abbreviates day and year as `T` and `J`, and the placeholder version
/// of this strip shipped them as German literals in code.
class _RangePicker extends ConsumerWidget {
  const _RangePicker({required this.selected});

  final PriceRange selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppL10n.of(context);

    return Semantics(
      container: true,
      // Six two- and three-character labels are not a name a screen reader can
      // announce a group by.
      label: l10n.priceTrendRangeLabel,
      child: AppSegmentedControl<PriceRange>(
        density: SegmentedDensity.compact,
        block: true,
        segments: [
          for (final range in PriceRange.values)
            AppSegment(value: range, label: _label(l10n, range)),
        ],
        selected: selected,
        onSelected: (range) =>
            ref.read(selectedPriceRangeProvider.notifier).select(range),
      ),
    );
  }

  String _label(AppL10n l10n, PriceRange range) => switch (range) {
    PriceRange.oneDay => l10n.priceRange1D,
    PriceRange.oneWeek => l10n.priceRange1W,
    PriceRange.oneMonth => l10n.priceRange1M,
    PriceRange.threeMonths => l10n.priceRange3M,
    PriceRange.oneYear => l10n.priceRange1Y,
    PriceRange.all => l10n.priceRangeAll,
  };
}

/// The movement section while its document is in flight.
///
/// The range strip stays: it is driven by the reader's choice rather than
/// by the payload, and a control that vanished on every tap would flicker
/// once per range switch. The skeletons hold the height the verdict, the
/// sentence and the curve will take, so nothing below moves when the
/// series lands.
class _TrendLoading extends StatelessWidget {
  const _TrendLoading({required this.range});

  final PriceRange range;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);

    return Statement(
      category: StatementCategory(
        label: l10n.priceTrendCategory,
        trailing: [l10n.priceTrendLoadingLabel],
      ),
      selection: _RangePicker(selected: range),
      figures: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LoadingSkeleton(width: 240, height: 34),
          SizedBox(height: AppSpacing.s5),
          LoadingSkeleton(width: 180, height: 44),
        ],
      ),
      evidence: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Statement.evidenceMaxWidth),
        child: LoadingSkeleton(
          height: PriceTrendChart.heightFor(MediaQuery.sizeOf(context).width),
          radius: AppSpacing.cardRadius,
        ),
      ),
    );
  }
}

/// The published history could not be reached and nothing was cached.
///
/// The statement and its range strip go together, and the copy names what
/// still works: the hero above polls Binance, or mempool.space when Binance
/// fails, and is not affected by a CDN document being unreachable.
class _TrendError extends StatelessWidget {
  const _TrendError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return PriceErrorBlock(
      title: l10n.priceTrendErrorTitle,
      body: l10n.priceTrendErrorBody,
      onRetry: onRetry,
    );
  }
}
