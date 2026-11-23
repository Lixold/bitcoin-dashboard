import 'package:bitcoin_dashboard/core/theme/app_sizes.dart';
import 'package:bitcoin_dashboard/core/theme/app_spacing.dart';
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
}
