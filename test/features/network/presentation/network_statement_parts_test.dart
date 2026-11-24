import 'package:bitcoin_dashboard/core/theme/app_sizes.dart';
import 'package:bitcoin_dashboard/core/theme/app_spacing.dart';
import 'package:bitcoin_dashboard/core/theme/app_typography.dart';
import 'package:bitcoin_dashboard/core/widgets/brand_icon.dart';
import 'package:bitcoin_dashboard/features/network/presentation/network_statement_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the notice pill sizes its glyph and gap from the pill tokens', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NetworkNoticePill(text: 'notice', color: Colors.orange),
        ),
      ),
    );

    final glyph = find.byType(BrandIcon);
    expect(tester.widget<BrandIcon>(glyph).size, AppSizes.pillGlyph);
    expect(tester.getSize(glyph).width, AppSizes.pillGlyph);

    final textLeft = tester.getTopLeft(find.text('NOTICE')).dx;
    final glyphRight = tester.getTopRight(glyph).dx;
    expect(textLeft - glyphRight, AppSpacing.pillGlyphGap);
  });

  testWidgets('the notice pill pads its content from the pill token', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NetworkNoticePill(text: 'notice', color: Colors.orange),
        ),
      ),
    );

    final pill = find.descendant(
      of: find.byType(NetworkNoticePill),
      matching: find.byType(Container),
    );
    final content = find.descendant(of: pill, matching: find.byType(Row));
    // The outline sits inside the padding, so the content starts one
    // border width further in.
    final decoration = tester.widget<Container>(pill).decoration!;
    final border = (decoration as BoxDecoration).border! as Border;
    final inset = AppSpacing.pillPaddingHorizontal + border.left.width;
    expect(tester.getTopLeft(content).dx - tester.getTopLeft(pill).dx, inset);
    expect(tester.getTopRight(pill).dx - tester.getTopRight(content).dx, inset);
  });

  testWidgets('the notice pill tracks its caption from the pill token', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NetworkNoticePill(text: 'notice', color: Colors.orange),
        ),
      ),
    );

    final caption = tester.widget<Text>(find.text('NOTICE'));
    expect(
      caption.style!.letterSpacing,
      AppTypography.pillCaptionLetterSpacing,
    );
  });
}
