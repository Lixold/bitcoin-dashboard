import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/data/money_display_provider.dart';
import '../../../core/format/percent_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/progress_meter.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/market_snapshot.dart';
import '../domain/trading_volume.dart';
import 'price_statement_parts.dart';

/// How today's trading compares with the days before it.
class VolumeStatement extends StatelessWidget {
  const VolumeStatement({
    super.key,
    required this.volume,
    required this.snapshot,
    required this.freshness,
    required this.now,
  });

  final TradingVolume volume;
  final MarketSnapshot snapshot;
  final PayloadFreshness freshness;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final tone = volume.band.tone;
    final change = volume.changePercent;

    return Statement(
      category: StatementCategory(
        label: l10n.priceVolumeCategory,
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
      verdict: StatementVerdict(
        verdict: volume.verdict.label(l10n),
        badgeLabel: volume.verdict.badge(l10n),
        tone: tone,
        // "Volume" is a word a reader may not take as the value traded,
        // and the window is not obvious: one sentence, so a tooltip.
        infoLabel: l10n.priceVolumeInfoTrigger,
      ),
      // The unit names the real window. A mean over 29 days reads as a
      // 29-day average and nothing on screen calls it a 30-day one
      // (`volume30d.days`, ADR-0005).
      figures: PriceFigure(
        value: '${formatSignedPercent(locale, change)} %',
        unit: change > 0
            ? l10n.priceVolumeUnitAbove(volume.days)
            : change < 0
            ? l10n.priceVolumeUnitBelow(volume.days)
            : l10n.priceVolumeUnitAt(volume.days),
      ),
      evidence: _VolumeEvidence(volume: volume, snapshot: snapshot, tone: tone),
    );
  }
}

/// Today against the mean as two bars on one scale, and the window.
class _VolumeEvidence extends ConsumerWidget {
  const _VolumeEvidence({
    required this.volume,
    required this.snapshot,
    required this.tone,
  });

  final TradingVolume volume;
  final MarketSnapshot snapshot;
  final StatementTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final money = ref.watch(moneyDisplayProvider);
    final currency = snapshot.currency;
    // Both bars on the larger of the two, so the longer one fills the
    // track and their lengths compare by eye.
    final scale = volume.today > volume.mean ? volume.today : volume.mean;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.evidenceMaxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The amounts need the payload's currency to carry a symbol;
          // without it, or while the display currency is still being
          // resolved, the bars are left out rather than drawn unlabelled.
          // The percentage above does not depend on either.
          if (currency != null && !money.isPending) ...[
            _VolumeBar(
              label: l10n.priceVolumeEvidenceToday,
              share: volume.today / scale * 100,
              fill: tone.colorFor(theme.brightness),
              amount: money.formatCompact(locale, volume.today, from: currency),
            ),
            const SizedBox(height: AppSpacing.s3),
            _VolumeBar(
              label: l10n.priceVolumeEvidenceMean(volume.days),
              share: volume.mean / scale * 100,
              fill: AppColors.neutralFor(theme.brightness),
              amount: money.formatCompact(locale, volume.mean, from: currency),
            ),
            const SizedBox(height: AppSpacing.s5),
          ],
          PriceEvidenceRow(
            label: l10n.priceVolumeEvidenceWindow,
            value: volume.isFullWindow
                ? l10n.priceVolumeEvidenceWindowFull(volume.days)
                : l10n.priceVolumeEvidenceWindowShort(
                    volume.days,
                    TradingVolume.fullWindowDays,
                  ),
          ),
        ],
      ),
    );
  }
}

/// One labelled bar: which volume, its length on the shared scale, and
/// the amount.
class _VolumeBar extends StatelessWidget {
  const _VolumeBar({
    required this.label,
    required this.share,
    required this.fill,
    required this.amount,
  });

  final String label;
  final double share;
  final Color fill;
  final String amount;

  /// Width the labels and the amounts reserve, so both bars start and
  /// end on the same pixel.
  static const double labelWidth = 96;
  static const double amountWidth = 72;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = AppTypography.monoValue.copyWith(
      fontSize: 12,
      color: scheme.onSurface,
    );
    return Row(
      children: [
        SizedBox(
          width: labelWidth,
          child: Text(label, overflow: TextOverflow.ellipsis, style: style),
        ),
        const SizedBox(width: AppSpacing.s3),
        Expanded(
          child: ProgressMeter(percent: share, fill: fill, radius: 4),
        ),
        const SizedBox(width: AppSpacing.s3),
        SizedBox(
          width: amountWidth,
          child: Text(
            amount,
            textAlign: TextAlign.right,
            style: style.copyWith(fontFeatures: AppTypography.figureFeatures),
          ),
        ),
      ],
    );
  }
}
