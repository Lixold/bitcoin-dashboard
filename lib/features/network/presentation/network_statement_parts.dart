import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brand_icon.dart';

/// The long explanation behind a verdict's `?` trigger.
///
/// The node and pool statements both explain a term this way, so the sheet
/// is written once and takes the copy from its caller.
Future<void> showNetworkStatementInfo(
  BuildContext context, {
  required String title,
  required String body,
}) {
  final scheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: scheme.surface,
    showDragHandle: false,
    constraints: const BoxConstraints(maxWidth: 600),
    // The app's sheet vocabulary — 32 px top radius, surface ground —
    // plus the accent edge the design gives an explanation, so it does
    // not read as another picker.
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      side: BorderSide(color: scheme.primary, width: 2),
    ),
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s5,
        AppSpacing.s6,
        AppSpacing.s5,
        AppSpacing.s7,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTypography.displayMedium.copyWith(color: scheme.primary),
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            body,
            style: AppTypography.bodyLarge.copyWith(color: scheme.onSurface),
          ),
        ],
      ),
    ),
  );
}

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
          horizontal: 14,
          vertical: AppSpacing.s2,
        ),
        decoration: BoxDecoration(
          border: Border.all(color: color),
          borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            BrandIcon(UiGlyph.alert, size: 16, color: color),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                text.toUpperCase(),
                style: AppTypography.monoCaption.copyWith(
                  color: scheme.onSurface,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
