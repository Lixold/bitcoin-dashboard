import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_sizes.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'brand_icon.dart';

/// Whether a notice reports something the reader should act on.
///
/// The amber outline is what makes a remark register at a glance, which is
/// why not every remark may have it: a rate that is simply from Friday is
/// the normal case, and a screen that flags it every weekend teaches the
/// reader to ignore the colour when it does mean something.
enum NoticeTone {
  /// States a fact about the figures — where the rate is from, that no
  /// conversion was needed. Outline and text sit in the neutral pair.
  neutral,

  /// Something is old or missing. Amber outline, as everything that
  /// qualifies a figure has been so far.
  warning,
}

/// The lozenge every notice under a statement is set in: an outline, mono
/// caps, and the alert glyph when the state has earned it.
///
/// Every statement can qualify its figures. One shape for all of them is
/// what keeps "this is three quarters of an hour old" and "this series is
/// too short" reading as the same *kind* of remark, told apart by what
/// they say rather than by how they look.
class NoticePill extends StatelessWidget {
  const NoticePill({
    super.key,
    required this.text,
    this.tone = NoticeTone.warning,
    this.showAlert = false,
  });

  /// Already localised and already upper-cased by its caller — the copy
  /// differs per notice and so does where the casing belongs.
  final String text;

  /// Whether the remark is a warning or a statement of fact.
  final NoticeTone tone;

  /// The glyph is the second stage, not decoration: it marks the notices
  /// that mean something is wrong rather than merely old.
  final bool showAlert;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final warning = AppColors.warningFor(theme.brightness);
    final isWarning = tone == NoticeTone.warning;

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.pillPaddingHorizontal,
          vertical: AppSpacing.s2,
        ),
        decoration: BoxDecoration(
          border: Border.all(color: isWarning ? warning : scheme.outline),
          borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showAlert) ...[
              BrandIcon(
                UiGlyph.alert,
                size: AppSizes.pillGlyph,
                color: warning,
              ),
              const SizedBox(width: AppSpacing.pillGlyphGap),
            ],
            Flexible(
              child: Text(
                text,
                style: AppTypography.monoCaption.copyWith(
                  color: isWarning ? scheme.onSurface : scheme.onSurfaceVariant,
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
