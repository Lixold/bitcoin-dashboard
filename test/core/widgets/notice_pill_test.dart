import 'package:bitcoin_dashboard/core/theme/app_colors.dart';
import 'package:bitcoin_dashboard/core/theme/app_spacing.dart';
import 'package:bitcoin_dashboard/core/theme/app_typography.dart';
import 'package:bitcoin_dashboard/core/widgets/notice_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final showAlert in [false, true]) {
    testWidgets('the notice pill pads its content from the pill token '
        '(alert glyph: $showAlert)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoticePill(text: 'NOTICE', showAlert: showAlert),
          ),
        ),
      );

      final pill = find.descendant(
        of: find.byType(NoticePill),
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
        home: Scaffold(body: NoticePill(text: 'NOTICE')),
      ),
    );

    final caption = tester.widget<Text>(find.text('NOTICE'));
    expect(
      caption.style!.letterSpacing,
      AppTypography.pillCaptionLetterSpacing,
    );
  });

  group('the tone decides outline and text colour', () {
    Future<(Border, Color?)> pump(WidgetTester tester, NoticeTone tone) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NoticePill(text: 'NOTICE', tone: tone),
          ),
        ),
      );
      final pill = find.descendant(
        of: find.byType(NoticePill),
        matching: find.byType(Container),
      );
      final decoration =
          tester.widget<Container>(pill).decoration! as BoxDecoration;
      final caption = tester.widget<Text>(find.text('NOTICE'));
      return (decoration.border! as Border, caption.style!.color);
    }

    testWidgets('a warning sits in the amber outline', (tester) async {
      final (border, text) = await pump(tester, NoticeTone.warning);
      final scheme = Theme.of(
        tester.element(find.byType(NoticePill)),
      ).colorScheme;

      expect(border.left.color, AppColors.warningFor(Brightness.light));
      expect(text, scheme.onSurface);
    });

    testWidgets('a neutral notice sits in the neutral pair', (tester) async {
      final (border, text) = await pump(tester, NoticeTone.neutral);
      final scheme = Theme.of(
        tester.element(find.byType(NoticePill)),
      ).colorScheme;

      expect(border.left.color, scheme.outline);
      expect(text, scheme.onSurfaceVariant);
    });
  });
}
