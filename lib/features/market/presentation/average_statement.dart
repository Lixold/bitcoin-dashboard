import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/format/money_format.dart';
import '../../../core/format/percent_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/time/clock.dart';
import '../../../core/widgets/evidence_row.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/notice_pill.dart';
import '../../../core/widgets/statement.dart';
import '../../../core/widgets/statement_figure.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../settings/data/money_display_provider.dart';
import '../data/average_provider.dart';
import '../domain/long_term_average.dart';
import 'market_error_block.dart';

/// How far the price sits above or below its 200-week average, and what
/// that distance has meant historically (F02.3, #35).
///
/// Five shapes, one per state of decision 6: loading, error, too little
/// history, and the reading — with a line on its age when it is stale.
class AverageSection extends ConsumerWidget {
  const AverageSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readingAsync = ref.watch(longTermAverageProvider);
    // Read here rather than inside the `data` branch, so neither watch is
    // conditional.
    final now = ref.watch(clockProvider)();
    final money = ref.watch(moneyDisplayProvider);

    return readingAsync.when(
      loading: () => const AverageLoading(),
      error: (_, _) {
        final l10n = AppL10n.of(context);
        return MarketErrorBlock(
          category: l10n.marketAverageCategory,
          title: l10n.marketAverageErrorTitle,
          body: l10n.marketAverageErrorBody,
          retryLabel: l10n.marketAverageRetry,
          onRetry: () => ref.invalidate(longTermAverageProvider),
        );
      },
      // The statement states two amounts, and while the rates are still on
      // their way neither can be drawn in the reader's currency: an
      // unconverted one under their symbol is a wrong number. It waits with
      // the price screen's trend statement, which has the same rule.
      data: (reading) => money.isPending
          ? const AverageLoading()
          : AverageStatement(reading: reading, now: now, money: money),
    );
  }
}

/// The statement itself, for a reading the provider has delivered.
class AverageStatement extends StatelessWidget {
  const AverageStatement({
    super.key,
    required this.reading,
    required this.now,
    required this.money,
  });

  final AverageReading reading;
  final DateTime now;
  final MoneyDisplay money;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final history = reading.history;
    final average = reading.average;
    final stale = reading.isStaleAt(now);

    final notices = <Widget>[
      if (average == null)
        NoticePill(
          text: l10n
              .marketAverageShortNotice(
                history.points.length,
                LongTermAverage.window,
              )
              .toUpperCase(),
          showAlert: true,
        ),
      if (stale)
        NoticePill(
          text: l10n
              .marketAverageStaleNotice(
                _age(l10n, history.ageAt(now)),
                _date(locale, history.fetchedAt),
              )
              .toUpperCase(),
          showAlert: history.ageAt(now) > averageStaleAge,
        ),
    ];

    return Statement(
      category: StatementCategory(
        label: l10n.marketAverageCategory,
        // No live dot: the document is rewritten once a day, and a dot
        // over it would claim a liveness it does not have.
        trailing: [
          l10n.marketAverageAsOf(_date(locale, history.fetchedAt)),
          l10n.marketAverageUpdatedDaily,
        ],
      ),
      notice: notices.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < notices.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.s3),
                  notices[i],
                ],
              ],
            ),
      verdict: average == null
          ? null
          : StatementVerdict(
              verdict: average.band.key.label(l10n),
              tone: average.band.tone,
              // No badge: the verdict is already the band's own name.
              infoLabel: l10n.marketAverageInfo,
            ),
      figures: average == null
          ? null
          : StatementFigure(
              value:
                  '${formatSignedWholePercent(locale, average.distancePercent)} %',
              unit: l10n.marketAverageUnit,
              unitBelow: true,
            ),
      insight: average == null
          ? InsightPill(
              category: l10n.marketAverageShortCategory,
              text: l10n.marketAverageShortInsight(
                LongTermAverage.window,
                history.points.length,
              ),
              tone: StatementTone.warning,
            )
          : InsightPill(
              category: l10n.marketAverageInsightCategory,
              text: average.band.key.claim(l10n),
              tone: average.band.tone,
            ),
      evidence: average == null
          ? null
          : _Evidence(
              average: average,
              currency: history.currency,
              money: money,
              locale: locale,
            ),
    );
  }
}

/// The two amounts the distance is computed from, and how many closes the
/// average spans.
class _Evidence extends StatelessWidget {
  const _Evidence({
    required this.average,
    required this.currency,
    required this.money,
    required this.locale,
  });

  final LongTermAverage average;

  /// The currency the document publishes its prices in, or `null` when it
  /// does not say. Without it no amount can be stated under any symbol, so
  /// the two rows are left out and the count stays.
  final String? currency;
  final MoneyDisplay money;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppL10n.of(context);
    final from = currency;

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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                l10n.marketAverageEvidenceTitle.toUpperCase(),
                style: AppTypography.monoCaption.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ),
            if (from != null) ...[
              EvidenceRow(
                label: l10n.marketAveragePriceLabel,
                value: money.format(locale, average.price, from: from),
              ),
              EvidenceRow(
                label: l10n.marketAverageAverageLabel,
                value: money.format(locale, average.average, from: from),
              ),
            ],
            Container(
              padding: const EdgeInsets.only(top: 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: scheme.outline)),
              ),
              child: Text(
                l10n.marketAverageSource(
                  LongTermAverage.window,
                  average.closes,
                ),
                style: AppTypography.monoLabel.copyWith(
                  color: AppColors.neutralFor(theme.brightness),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The statement's shape while the history — or the rate that converts it
/// — is on its way.
class AverageLoading extends StatelessWidget {
  const AverageLoading({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return Statement(
      category: StatementCategory(
        label: l10n.marketAverageCategory,
        trailing: [l10n.marketAverageLoadingLabel],
      ),
      figures: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The verdict's place, then the figure's, so nothing below jumps
          // when they arrive.
          LoadingSkeleton(width: 220, height: 34),
          SizedBox(height: AppSpacing.s5),
          LoadingSkeleton(width: 150, height: 40),
        ],
      ),
      insight: const LoadingSkeleton(height: 72),
      evidence: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Statement.evidenceMaxWidth),
        child: const LoadingSkeleton(
          height: 150,
          radius: AppSpacing.cardRadius,
        ),
      ),
    );
  }
}

// -- Formatting -------------------------------------------------------------

/// The date of the data: the producer's `fetchedAt`, on the reader's own
/// calendar. It is a moment, not a calendar day, so it is converted to
/// local time before the day is read off it.
String _date(String locale, DateTime fetchedAt) =>
    DateFormat.yMMMd(locale).format(fetchedAt.toLocal());

/// How old the data is, in the largest unit that still says something.
String _age(AppL10n l10n, Duration age) {
  if (age.inHours < 1) return l10n.marketAverageAgeJustNow;
  if (age.inDays < 1) return l10n.marketAverageAgeHours(age.inHours);
  return l10n.marketAverageAgeDays(age.inDays);
}
