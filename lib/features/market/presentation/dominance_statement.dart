import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/age_format.dart';
import '../../../core/format/percent_format.dart';
import '../../../core/market/market_provider.dart';
import '../../../core/market/market_snapshot.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/time/clock.dart';
import '../../../core/widgets/evidence_row.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/progress_meter.dart';
import '../../../core/widgets/stale_notice.dart';
import '../../../core/widgets/statement.dart';
import '../../../core/widgets/statement_figure.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../settings/data/money_display_provider.dart';
import '../domain/market_dominance.dart';
import 'market_error_block.dart';

/// How much of the crypto market Bitcoin holds, on the Market screen
/// (#30, moved here from the price screen in #226).
///
/// Four shapes: loading, error, the reading — with a line on its age when
/// it is stale — and nothing at all when the payload carries no share.
/// The share comes from `market.json` through [marketProvider], the same
/// document the price screen reads its distance to the high and its
/// trading volume from; this section is that provider's second consumer.
class DominanceSection extends ConsumerWidget {
  const DominanceSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshotAsync = ref.watch(marketProvider);
    // Read here rather than inside the `data` branch, so neither watch is
    // conditional. The age is a comparison against now, and a test has to
    // be able to say which now it means.
    final now = ref.watch(clockProvider)();

    return snapshotAsync.when(
      loading: () => const DominanceLoading(),
      error: (_, _) {
        final l10n = AppL10n.of(context);
        return MarketErrorBlock(
          category: l10n.marketDominanceCategory,
          title: l10n.marketDominanceErrorTitle,
          body: l10n.marketDominanceErrorBody,
          retryLabel: l10n.marketDominanceRetry,
          onRetry: () => ref.invalidate(marketProvider),
        );
      },
      data: (snapshot) {
        final dominance = MarketDominance.from(snapshot.btcDominance);
        // No share, no statement: no dash, no empty frame, no substitute
        // line.
        if (dominance == null) return const SizedBox.shrink();
        return DominanceStatement(
          dominance: dominance,
          snapshot: snapshot,
          freshness: snapshot.freshnessAt(now),
          now: now,
        );
      },
    );
  }
}

/// The statement's shape while the market snapshot is on its way: an
/// eyebrow, a verdict, a figure, and the two bars. No verdict word, no
/// number, never a zero.
class DominanceLoading extends StatelessWidget {
  const DominanceLoading({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return Statement(
      category: StatementCategory(
        label: l10n.marketDominanceCategory,
        trailing: [l10n.marketDominanceLoadingLabel],
      ),
      figures: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The verdict's place, so the screen does not jump when the
          // word arrives.
          LoadingSkeleton(width: 240, height: 34),
          SizedBox(height: AppSpacing.s5),
          LoadingSkeleton(width: 140, height: 44),
        ],
      ),
      evidence: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Statement.evidenceMaxWidth),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LoadingSkeleton(height: 10),
            SizedBox(height: AppSpacing.s3),
            LoadingSkeleton(height: 10),
            SizedBox(height: AppSpacing.s5),
            LoadingSkeleton(width: 180, height: 10),
          ],
        ),
      ),
    );
  }
}

/// The reading itself, for a share the payload carries.
class DominanceStatement extends StatelessWidget {
  const DominanceStatement({
    super.key,
    required this.dominance,
    required this.snapshot,
    required this.freshness,
    required this.now,
  });

  final MarketDominance dominance;
  final MarketSnapshot snapshot;
  final PayloadFreshness freshness;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final tone = dominance.band.tone;

    return Statement(
      category: StatementCategory(
        label: l10n.marketDominanceCategory,
        isLive: freshness == PayloadFreshness.fresh,
        trailing: [
          l10n.dataAsOf(formatStamp(locale, snapshot.fetchedAt)),
          formatAge(l10n, snapshot.ageAt(now)),
        ],
      ),
      notice: freshness == PayloadFreshness.fresh
          ? null
          : StaleNotice(
              fetchedAt: snapshot.fetchedAt,
              age: snapshot.ageAt(now),
              freshness: freshness,
            ),
      // No info trigger here: the design gives one to the distance, where
      // "all-time high" needs saying, and none to a share of a market.
      verdict: StatementVerdict(
        verdict: dominance.verdict.label(l10n),
        badgeLabel: dominance.verdict.badge(l10n),
        tone: tone,
      ),
      figures: StatementFigure(
        value: formatPercent(locale, dominance.share),
        unit: '%',
      ),
      evidence: _DominanceEvidence(
        dominance: dominance,
        snapshot: snapshot,
        tone: tone,
      ),
    );
  }
}

/// The two bars, and the size the share is a share of.
class _DominanceEvidence extends ConsumerWidget {
  const _DominanceEvidence({
    required this.dominance,
    required this.snapshot,
    required this.tone,
  });

  final MarketDominance dominance;
  final MarketSnapshot snapshot;
  final StatementTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final neutral = AppColors.neutralFor(theme.brightness);
    final money = ref.watch(moneyDisplayProvider);
    final marketCap = snapshot.marketCap;
    final currency = snapshot.currency;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.evidenceMaxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ShareRow(
            label: l10n.marketDominanceEvidenceBitcoin,
            percent: dominance.share,
            fill: tone.colorFor(theme.brightness),
            locale: locale,
          ),
          const SizedBox(height: AppSpacing.s3),
          _ShareRow(
            label: l10n.marketDominanceEvidenceRest,
            percent: dominance.rest,
            fill: neutral,
            locale: locale,
          ),
          if (marketCap != null && currency != null && !money.isPending) ...[
            const SizedBox(height: AppSpacing.s5),
            EvidenceRow(
              label: l10n.marketDominanceEvidenceMarketCap,
              // Short form: twelve digits are not read, they are
              // squinted at. `intl` owns the suffix, which differs by
              // more than the word between English and German.
              value: money.formatCompact(locale, marketCap, from: currency),
            ),
          ],
        ],
      ),
    );
  }
}

/// One labelled bar: who, how much of the whole, and the figure.
class _ShareRow extends StatelessWidget {
  const _ShareRow({
    required this.label,
    required this.percent,
    required this.fill,
    required this.locale,
  });

  final String label;
  final double percent;
  final Color fill;
  final String locale;

  /// Width the two labels and the two figures reserve, so both bars start
  /// and end on the same pixel and are comparable by eye.
  static const double labelWidth = 76;
  static const double figureWidth = 64;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: labelWidth,
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.monoValue.copyWith(
              fontSize: 12,
              color: scheme.onSurface,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.s3),
        Expanded(
          child: ProgressMeter(percent: percent, fill: fill, radius: 4),
        ),
        const SizedBox(width: AppSpacing.s3),
        SizedBox(
          width: figureWidth,
          child: Text(
            '${formatPercent(locale, percent)} %',
            textAlign: TextAlign.right,
            style: AppTypography.monoValue.copyWith(
              fontSize: 12,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}
