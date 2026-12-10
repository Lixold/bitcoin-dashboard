import 'package:bitcoin_dashboard/core/theme/app_sizes.dart';
import 'package:bitcoin_dashboard/core/theme/app_theme.dart';
import 'package:bitcoin_dashboard/features/settings/presentation/sheet_handle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The bar the handle draws, as opposed to the row it centres itself in.
Finder get _bar => find.descendant(
  of: find.byType(SheetHandle),
  matching: find.byType(DecoratedBox),
);

void main() {
  testWidgets('stays a short centred bar in a column that stretches it', (
    tester,
  ) async {
    // The pickers' own layout (#248): a column that stretches every child
    // to its width, here 390 px wide.
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [SheetHandle()],
            ),
          ),
        ),
      ),
    );

    expect(
      tester.getSize(_bar),
      const Size(AppSizes.sheetHandleWidth, AppSizes.sheetHandleHeight),
    );
    expect(
      tester.getCenter(_bar).dx,
      tester.getCenter(find.byType(SheetHandle)).dx,
    );
  });

  testWidgets('is drawn in the outline colour with rounded ends', (
    tester,
  ) async {
    final theme = AppTheme.light();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: const Center(child: SheetHandle()),
      ),
    );

    final decoration =
        tester.widget<DecoratedBox>(_bar).decoration as BoxDecoration;
    expect(decoration.color, theme.colorScheme.outline);
    expect(
      decoration.borderRadius,
      BorderRadius.circular(AppSizes.sheetHandleHeight / 2),
    );
  });
}
