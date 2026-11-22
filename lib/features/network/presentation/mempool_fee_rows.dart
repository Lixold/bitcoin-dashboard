import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/mempool_snapshot.dart';

/// A fee in sat/vB: whole numbers stay whole, a fractional rate keeps up
/// to two decimals.
String mempoolFeeFigure(String locale, double fee) =>
    (NumberFormat.decimalPattern(
      locale,
    )..maximumFractionDigits = 2).format(fee);

/// The evidence: the other two fees, each labelled by what it buys, and
/// the source.
///
/// `hourFee` is not repeated here — the sentence already names it.
class MempoolFeeRows extends StatelessWidget {
  const MempoolFeeRows({
    super.key,
    required this.snapshot,
    required this.locale,
  });

  final MempoolSnapshot snapshot;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppL10n.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.mempoolFeesTitle.toUpperCase(),
            style: AppTypography.monoLabel.copyWith(
              color: AppColors.neutralFor(theme.brightness),
            ),
          ),
          const SizedBox(height: AppSpacing.s2),
          _FeeRow(
            label: l10n.mempoolFeeNextBlock,
            fee: mempoolFeeFigure(locale, snapshot.fastestFee),
          ),
          _FeeRow(
            label: l10n.mempoolFeeNoPromise,
            fee: mempoolFeeFigure(locale, snapshot.economyFee),
            isLast: true,
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            l10n.mempoolSource.toUpperCase(),
            style: AppTypography.monoCaption.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _FeeRow extends StatelessWidget {
  const _FeeRow({required this.label, required this.fee, this.isLast = false});

  final String label;
  final String fee;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppL10n.of(context);
    final rule = BorderSide(color: scheme.outline);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s3),
      decoration: BoxDecoration(
        border: Border(top: rule, bottom: isLast ? rule : BorderSide.none),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.bodyMedium.copyWith(color: scheme.onSurface),
            ),
          ),
          Text(
            fee,
            style: AppTypography.displaySmall.copyWith(
              color: scheme.onSurface,
              fontFeatures: AppTypography.figureFeatures,
            ),
          ),
          const SizedBox(width: AppSpacing.s2),
          Text(
            l10n.mempoolFeeUnit,
            style: AppTypography.monoValue.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
