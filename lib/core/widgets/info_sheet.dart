import 'package:flutter/material.dart';

import '../theme/app_sizes.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// The long explanation behind a verdict's `?` trigger.
///
/// Every statement that explains a term does it this way, so the sheet is
/// written once and takes its copy from the caller: the app's sheet
/// vocabulary — [AppSizes.sheetRadius] top radius, surface ground — plus
/// the accent edge the design gives an explanation, so it does not read as
/// another picker.
Future<void> showInfoSheet(
  BuildContext context, {
  required String title,
  required String body,
}) {
  final scheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: scheme.surface,
    showDragHandle: false,
    constraints: const BoxConstraints(maxWidth: AppSizes.sheetMaxWidth),
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppSizes.sheetRadius),
      ),
      side: BorderSide(color: scheme.primary, width: AppSizes.accentEdge),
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
