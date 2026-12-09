import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// The headline number of a statement and the unit that says what it
/// counts.
class StatementFigure extends StatelessWidget {
  const StatementFigure({
    super.key,
    required this.value,
    required this.unit,
    this.unitBelow = false,
  });

  final String value;
  final String unit;

  /// Sets the unit on its own line under the value rather than beside it.
  ///
  /// For a unit that is a phrase rather than a word — the `ALL` range's
  /// "since Jul 19, 2010, from $0.09" — beside an amount: the two together
  /// are wider than a phone, and a phrase squeezed into what the amount
  /// leaves over wraps to a column of single words.
  final bool unitBelow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (unitBelow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: AppTypography.displayLarge.copyWith(
              color: scheme.onSurface,
              fontFeatures: AppTypography.figureFeatures,
            ),
          ),
          const SizedBox(height: AppSpacing.s1),
          Text(
            unit,
            style: AppTypography.monoValue.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          value,
          style: AppTypography.displayLarge.copyWith(
            color: scheme.onSurface,
            fontFeatures: AppTypography.figureFeatures,
          ),
        ),
        const SizedBox(width: AppSpacing.s2),
        Flexible(
          child: Text(
            unit,
            style: AppTypography.monoValue.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
