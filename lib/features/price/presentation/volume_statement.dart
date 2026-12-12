import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/percent_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/evidence_row.dart';
import '../../../core/widgets/progress_meter.dart';
import '../../../core/widgets/statement.dart';
import '../../../core/widgets/statement_figure.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../settings/data/money_display_provider.dart';
import '../../../core/market/market_snapshot.dart';
import '../../../core/format/age_format.dart';
import '../../../core/widgets/stale_notice.dart';
import '../domain/trading_volume.dart';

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
      figures: StatementFigure(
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
            _VolumeBars(
              rows: [
                (
                  label: l10n.priceVolumeEvidenceToday,
                  share: volume.today / scale * 100,
                  fill: tone.colorFor(theme.brightness),
                  amount: money.formatCompact(
                    locale,
                    volume.today,
                    from: currency,
                  ),
                ),
                (
                  label: l10n.priceVolumeEvidenceMean(volume.days),
                  share: volume.mean / scale * 100,
                  fill: AppColors.neutralFor(theme.brightness),
                  amount: money.formatCompact(
                    locale,
                    volume.mean,
                    from: currency,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s5),
          ],
          EvidenceRow(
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

/// One bar row: which volume, its length on the shared scale, the amount.
typedef _BarRow = ({String label, double share, Color fill, String amount});

/// The two bars as one table, so both start and end on the same pixel.
///
/// The label and amount columns take the width of their longest entry
/// rather than a fixed one: the mono face differs by platform and the
/// strings by locale ("30-Tage-Schnitt", "38,6 Mrd. CHF"), and a fixed
/// column sized in Chrome's fallback font truncates or wraps on the
/// native targets. The bar gets what is left.
class _VolumeBars extends StatelessWidget {
  const _VolumeBars({required this.rows});

  final List<_BarRow> rows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = AppTypography.monoValue.copyWith(
      fontSize: 12,
      color: scheme.onSurface,
    );
    return Table(
      columnWidths: const {
        0: IntrinsicColumnWidth(),
        1: FlexColumnWidth(),
        2: IntrinsicColumnWidth(),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (var i = 0; i < rows.length; i++)
          TableRow(
            children: [
              Padding(
                padding: EdgeInsets.only(
                  right: AppSpacing.s3,
                  top: i == 0 ? 0 : AppSpacing.s3,
                ),
                child: Text(rows[i].label, softWrap: false, style: style),
              ),
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpacing.s3),
                child: ProgressMeter(
                  percent: rows[i].share,
                  fill: rows[i].fill,
                  radius: 4,
                ),
              ),
              Padding(
                padding: EdgeInsets.only(
                  left: AppSpacing.s3,
                  top: i == 0 ? 0 : AppSpacing.s3,
                ),
                child: Text(
                  rows[i].amount,
                  textAlign: TextAlign.right,
                  softWrap: false,
                  style: style.copyWith(
                    fontFeatures: AppTypography.figureFeatures,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
