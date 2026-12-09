import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// One `label · value` line under a statement.
class EvidenceRow extends StatelessWidget {
  const EvidenceRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outline)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label.toUpperCase(),
              style: AppTypography.monoLabel.copyWith(
                color: AppColors.neutralFor(theme.brightness),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.s4),
          // Both halves flex. A German label is longer than its English
          // counterpart and an amount is longer than a share, so a fixed
          // side would push the other off the row on a narrow phone.
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppTypography.monoValue.copyWith(
                fontSize: 12,
                color: scheme.onSurface,
                fontFeatures: AppTypography.figureFeatures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
