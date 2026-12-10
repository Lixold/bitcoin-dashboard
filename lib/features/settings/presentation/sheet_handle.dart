import 'package:flutter/material.dart';

import '../../../core/theme/app_sizes.dart';
import '../../../core/theme/app_spacing.dart';

/// The drag handle at the top of a picker sheet: a short bar, centred.
///
/// The pickers lay their content out in a column that stretches every
/// child to the sheet's width, so a bar given a width of its own is
/// stretched across the sheet with them (#248). The handle therefore
/// centres itself and sizes the bar inside that, rather than trusting the
/// column to leave its width alone. Both pickers draw it from here, so the
/// two cannot drift apart again.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s5),
      child: Center(
        child: SizedBox(
          width: AppSizes.sheetHandleWidth,
          height: AppSizes.sheetHandleHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.outline,
              borderRadius: BorderRadius.circular(
                AppSizes.sheetHandleHeight / 2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
