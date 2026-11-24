import 'package:flutter/material.dart';

import '../../../core/theme/app_sizes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brand_icon.dart';

// -- Notices ----------------------------------------------------------------

/// The capsule both notices on this screen are set in: a bordered pill,
/// an alert glyph in the notice's own colour, one line of mono caption.
///
/// Deliberately not an error in either use. The section's age hint sits
/// above figures that are still worth reading, and the node statement's
/// missing-comparison hint sits above a figure that is current.
class NetworkNoticePill extends StatelessWidget {
  const NetworkNoticePill({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.pillPaddingHorizontal,
          vertical: AppSpacing.s2,
        ),
        decoration: BoxDecoration(
          border: Border.all(color: color),
          borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            BrandIcon(UiGlyph.alert, size: AppSizes.pillGlyph, color: color),
            const SizedBox(width: AppSpacing.pillGlyphGap),
            Flexible(
              child: Text(
                text.toUpperCase(),
                style: AppTypography.monoCaption.copyWith(
                  color: scheme.onSurface,
                  letterSpacing: AppTypography.pillCaptionLetterSpacing,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
