import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_sizes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brand_icon.dart';
import '../../../core/widgets/info_sheet.dart';
import '../../../core/widgets/progress_meter.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../navigation/domain/nav_section.dart';
import '../domain/mining_pool.dart';
import '../domain/network_health_snapshot.dart';
import '../domain/pool_concentration.dart';
import 'pool_share_list.dart';
import 'share_format.dart';

/// Who bundles the hashrate: the largest pool and the top three.
class PoolsStatement extends StatelessWidget {
  const PoolsStatement({
    super.key,
    required this.snapshot,
    required this.stamp,
    required this.isStale,
  });

  final NetworkHealthSnapshot snapshot;

  /// The section's data stamp, formatted once for both statements.
  final String stamp;

  /// Whether the payload is past [stalePayloadAge]. The age hint itself
  /// belongs to the section; this statement reads the flag only to decide
  /// whether it may still claim to be live.
  final bool isStale;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();

    final concentration = PoolConcentration.from(snapshot.pools);
    final sorted = PoolConcentration.sortedByShare(snapshot.pools);
    final topPool = sorted.isEmpty ? null : sorted.first;

    final tone = switch (concentration?.verdict) {
      ConcentrationVerdict.ok => StatementTone.positive,
      ConcentrationVerdict.warning => StatementTone.warning,
      ConcentrationVerdict.critical => StatementTone.negative,
      null => StatementTone.neutral,
    };

    return Statement(
      category: StatementCategory(
        label: l10n.networkPoolsCategory,
        isLive: !isStale,
        trailing: [l10n.networkPoolsAsOf(stamp)],
      ),
      verdict: concentration == null
          ? null
          : StatementVerdict(
              verdict: _verdictLabel(l10n, concentration.verdict),
              badgeLabel: _badgeLabel(l10n, concentration.verdict),
              tone: tone,
              infoLabel: l10n.networkPoolsInfoTrigger,
              onInfo: () => showInfoSheet(
                context,
                title: l10n.networkPoolsInfoTitle,
                body: l10n.networkPoolsInfoBody,
              ),
            ),
      figures: topPool == null
          ? null
          : _Figures(
              topPool: topPool,
              concentration: concentration,
              tone: tone,
              locale: locale,
            ),
      insight: concentration == null
          ? null
          : InsightPill(
              category: concentration.verdict == ConcentrationVerdict.ok
                  ? l10n.networkPoolsInsightCategoryOk
                  : l10n.networkPoolsInsightCategoryAlert,
              text: _insightText(l10n, locale, concentration),
              tone: tone,
            ),
      evidence: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (concentration == null) ...[
            _EmptyNotice(count: snapshot.pools.length),
            const SizedBox(height: AppSpacing.s5),
          ],
          PoolShareList(
            pools: sorted,
            topThreeShare: concentration?.topThreeShare,
            listedShare: sorted.fold<double>(
              0,
              (sum, pool) => sum + pool.hashratePercent,
            ),
            tone: tone,
          ),
        ],
      ),
    );
  }

  String _verdictLabel(AppL10n l10n, ConcentrationVerdict verdict) =>
      switch (verdict) {
        ConcentrationVerdict.ok => l10n.networkPoolsVerdictOk,
        ConcentrationVerdict.warning => l10n.networkPoolsVerdictWarning,
        ConcentrationVerdict.critical => l10n.networkPoolsVerdictCritical,
      };

  String _badgeLabel(AppL10n l10n, ConcentrationVerdict verdict) =>
      switch (verdict) {
        ConcentrationVerdict.ok => l10n.networkPoolsBadgeOk,
        ConcentrationVerdict.warning => l10n.networkPoolsBadgeWarning,
        ConcentrationVerdict.critical => l10n.networkPoolsBadgeCritical,
      };

  String _insightText(
    AppL10n l10n,
    String locale,
    PoolConcentration concentration,
  ) {
    final topOne = formatShare(locale, concentration.topPoolShare);
    final topThree = formatShare(locale, concentration.topThreeShare);
    return switch (concentration.verdict) {
      ConcentrationVerdict.ok => l10n.networkPoolsInsightOk(
        topOne,
        formatThreshold(locale, PoolConcentration.topThreeWarningThreshold),
      ),
      ConcentrationVerdict.warning => l10n.networkPoolsInsightWarning(
        topOne,
        topThree,
      ),
      ConcentrationVerdict.critical => l10n.networkPoolsInsightCritical(
        topOne,
        topThree,
      ),
    };
  }
}

// -- Figures ----------------------------------------------------------------

class _Figures extends StatelessWidget {
  const _Figures({
    required this.topPool,
    required this.concentration,
    required this.tone,
    required this.locale,
  });

  final MiningPool topPool;
  final PoolConcentration? concentration;
  final StatementTone tone;
  final String locale;

  /// Width one figure column needs before a second fits beside it.
  static const double columnBasis = 260;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);

    final topOne = _FigureColumn(
      label: l10n.networkPoolsTopOneLabel,
      value: topPool.hashratePercent,
      subtitle: topPool.name,
      warningThreshold: PoolConcentration.topOneWarningThreshold,
      criticalThreshold: PoolConcentration.topOneCriticalThreshold,
      tone: tone,
      locale: locale,
    );

    // No top-three column when the statement is not formable. It is left
    // out entirely rather than shown with a dash: an em dash where a
    // figure belongs is the placeholder CLAUDE.md §5 rules out.
    final topThree = concentration == null
        ? null
        : _FigureColumn(
            label: l10n.networkPoolsTopThreeLabel,
            value: concentration!.topThreeShare,
            subtitle: concentration!.pools
                .take(PoolConcentration.minimumPools)
                .map((pool) => pool.name)
                .join(' · '),
            warningThreshold: PoolConcentration.topThreeWarningThreshold,
            criticalThreshold: PoolConcentration.topThreeCriticalThreshold,
            tone: tone,
            locale: locale,
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final fitsSideBySide =
            topThree != null &&
            constraints.maxWidth >= columnBasis * 2 + AppSpacing.s6;

        if (!fitsSideBySide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              topOne,
              if (topThree != null) ...[
                const SizedBox(height: AppSpacing.s6),
                topThree,
              ],
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: topOne),
            const SizedBox(width: AppSpacing.s6),
            Expanded(child: topThree),
          ],
        );
      },
    );
  }
}

/// One figure with its meter, thresholds and distance note.
class _FigureColumn extends StatelessWidget {
  const _FigureColumn({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.warningThreshold,
    required this.criticalThreshold,
    required this.tone,
    required this.locale,
  });

  final String label;
  final double value;
  final String subtitle;
  final double warningThreshold;
  final double criticalThreshold;
  final StatementTone tone;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppL10n.of(context);
    final neutral = AppColors.neutralFor(theme.brightness);

    final distance = (value - warningThreshold).abs();
    final note = value <= warningThreshold
        ? l10n.networkPoolsDistanceBelow(
            formatPoints(locale, distance),
            formatThreshold(locale, warningThreshold),
          )
        : l10n.networkPoolsDistanceAbove(
            formatPoints(locale, distance),
            formatThreshold(locale, warningThreshold),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: AppTypography.monoLabel.copyWith(color: neutral),
        ),
        const SizedBox(height: AppSpacing.s2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              formatShare(locale, value),
              style: AppTypography.displayLarge.copyWith(
                color: scheme.onSurface,
                fontFeatures: AppTypography.figureFeatures,
              ),
            ),
            const SizedBox(width: AppSpacing.s2),
            Text(
              '%',
              style: AppTypography.monoValue.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s2),
        Text(
          subtitle,
          style: AppTypography.monoValue.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.s5),
        _ThresholdMeter(
          value: value,
          warningThreshold: warningThreshold,
          criticalThreshold: criticalThreshold,
          fill: tone.colorFor(theme.brightness),
        ),
        const SizedBox(height: AppSpacing.s3),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              l10n
                  .networkPoolsThreshold(
                    formatThreshold(locale, warningThreshold),
                  )
                  .toUpperCase(),
              style: AppTypography.monoLabel.copyWith(color: neutral),
            ),
            Text(
              l10n
                  .networkPoolsCriticalFrom(
                    formatThreshold(locale, criticalThreshold),
                  )
                  .toUpperCase(),
              style: AppTypography.monoLabel.copyWith(color: neutral),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s3),
        Text(
          note.toUpperCase(),
          style: AppTypography.monoLabel.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// The shared [ProgressMeter] with this statement's two threshold ticks
/// drawn over it.
///
/// **The ticks are what make the figure readable as a judgement.** Without
/// them a 57.9 % bar is just over half full; with them it is visibly short
/// of the line where the verdict would change. They stay here rather than
/// in [ProgressMeter] because only a figure that has thresholds has them.
class _ThresholdMeter extends StatelessWidget {
  const _ThresholdMeter({
    required this.value,
    required this.warningThreshold,
    required this.criticalThreshold,
    required this.fill,
  });

  final double value;
  final double warningThreshold;
  final double criticalThreshold;
  final Color fill;

  static const double trackHeight = 10;
  static const double tickOverhang = 4;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SizedBox(
      height: trackHeight + tickOverhang * 2,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: tickOverhang,
                left: 0,
                right: 0,
                child: ProgressMeter(
                  percent: value,
                  fill: fill,
                  height: trackHeight,
                ),
              ),
              _Tick(
                left: width * (warningThreshold / 100),
                color: scheme.onSurface,
              ),
              _Tick(
                left: width * (criticalThreshold / 100),
                color: scheme.onSurfaceVariant.withValues(alpha: 0.55),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick({required this.left, required this.color});

  final double left;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left,
      top: 0,
      bottom: 0,
      child: Container(width: 2, color: color),
    );
  }
}

/// Fewer than three pools: the statement has no substitute value.
class _EmptyNotice extends StatelessWidget {
  const _EmptyNotice({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppL10n.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              BrandIcon(
                NavSection.network,
                size: AppSizes.titleGlyph,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.s3),
              Flexible(
                child: Text(
                  l10n.networkPoolsEmptyTitle,
                  style: AppTypography.displaySmall.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            l10n.networkPoolsEmptyBody(count),
            style: AppTypography.bodyLarge.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
