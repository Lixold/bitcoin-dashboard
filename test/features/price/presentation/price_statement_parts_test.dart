import 'package:bitcoin_dashboard/core/theme/app_spacing.dart';
import 'package:bitcoin_dashboard/core/theme/app_typography.dart';
import 'package:bitcoin_dashboard/features/price/presentation/price_statement_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final showAlert in [false, true]) {
    testWidgets('the notice pill pads its content from the pill token '
        '(alert glyph: $showAlert)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PriceNoticePill(text: 'NOTICE', showAlert: showAlert),
          ),
        ),
      );

      final pill = find.descendant(
        of: find.byType(PriceNoticePill),
        matching: find.byType(Container),
      );
      final content = find.descendant(of: pill, matching: find.byType(Row));
      // The outline sits inside the padding, so the content starts one
      // border width further in.
      final decoration = tester.widget<Container>(pill).decoration!;
      final border = (decoration as BoxDecoration).border! as Border;
      final inset = AppSpacing.pillPaddingHorizontal + border.left.width;
      expect(tester.getTopLeft(content).dx - tester.getTopLeft(pill).dx, inset);
      expect(
        tester.getTopRight(pill).dx - tester.getTopRight(content).dx,
        inset,
      );
    });
  }

  testWidgets('the notice pill tracks its caption from the pill token', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PriceNoticePill(text: 'NOTICE')),
      ),
    );

    final caption = tester.widget<Text>(find.text('NOTICE'));
    expect(
      caption.style!.letterSpacing,
      AppTypography.pillCaptionLetterSpacing,
    );
  });
}
