import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money_display_provider.dart';
import '../../../core/format/percent_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/progress_meter.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/market_dominance.dart';
import '../domain/market_snapshot.dart';
import 'price_statement_parts.dart';

/// How much of the crypto market Bitcoin holds.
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
    final tone = _tone(dominance.verdict);

    return Statement(
      category: StatementCategory(
        label: l10n.priceDominanceCategory,
        isLive: freshness == PayloadFreshness.fresh,
        trailing: [
          l10n.priceMarketAsOf(priceStamp(locale, snapshot.fetchedAt)),
          priceAge(l10n, snapshot.ageAt(now)),
        ],
      ),
      notice: freshness == PayloadFreshness.fresh
          ? null
          : PriceStaleNotice(
              fetchedAt: snapshot.fetchedAt,
              age: snapshot.ageAt(now),
              freshness: freshness,
            ),
      // No info trigger here: the design gives one to the distance, where
      // "all-time high" needs saying, and none to a share of a market.
      verdict: StatementVerdict(
        verdict: _verdictLabel(l10n, dominance.verdict),
        badgeLabel: _badgeLabel(l10n, dominance.verdict),
        tone: tone,
      ),
      figures: PriceFigure(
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

  StatementTone _tone(DominanceVerdict verdict) => switch (verdict) {
    DominanceVerdict.high => StatementTone.positive,
    DominanceVerdict.stable => StatementTone.neutral,
    DominanceVerdict.low => StatementTone.warning,
  };

  String _verdictLabel(AppL10n l10n, DominanceVerdict verdict) =>
      switch (verdict) {
        DominanceVerdict.high => l10n.priceDominanceVerdictHigh,
        DominanceVerdict.stable => l10n.priceDominanceVerdictStable,
        DominanceVerdict.low => l10n.priceDominanceVerdictLow,
      };

  String _badgeLabel(AppL10n l10n, DominanceVerdict verdict) =>
      switch (verdict) {
        DominanceVerdict.high => l10n.priceDominanceBadgeHigh,
        DominanceVerdict.stable => l10n.priceDominanceBadgeStable,
        DominanceVerdict.low => l10n.priceDominanceBadgeLow,
      };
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
            label: l10n.priceDominanceEvidenceBitcoin,
            percent: dominance.share,
            fill: tone.colorFor(theme.brightness),
            locale: locale,
          ),
          const SizedBox(height: AppSpacing.s3),
          _ShareRow(
            label: l10n.priceDominanceEvidenceRest,
            percent: dominance.rest,
            fill: neutral,
            locale: locale,
          ),
          if (marketCap != null && currency != null && !money.isPending) ...[
            const SizedBox(height: AppSpacing.s5),
            PriceEvidenceRow(
              label: l10n.priceDominanceEvidenceMarketCap,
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
