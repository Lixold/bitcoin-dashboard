import 'package:bitcoin_dashboard/core/theme/app_theme.dart';
import 'package:bitcoin_dashboard/core/widgets/info_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Longer than a line of the sheet, as every real explanation is. The sheet
/// takes the width of its copy up to its cap, so a short body would measure
/// the copy rather than the cap.
final String _body = List.filled(16, 'explanation').join(' ');

/// A button that opens the sheet, on a window wider than the sheet may
/// grow, so the width cap has something to cap.
Widget _harness() => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showInfoSheet(context, title: 'Title', body: _body),
        child: const Text('open'),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_harness());
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the caller\'s title and body', (tester) async {
    await _open(tester);

    expect(find.text('Title'), findsOneWidget);
    expect(find.text(_body), findsOneWidget);
  });

  testWidgets('keeps the sheet geometry the statements had (#118)', (
    tester,
  ) async {
    // The values the network statements wrote out before they shared this
    // sheet. Pinned as numbers on purpose: moving them to tokens must
    // not move a pixel.
    await _open(tester);

    final surface = find
        .ancestor(of: find.text('Title'), matching: find.byType(Material))
        .first;
    expect(tester.getSize(surface).width, 600);

    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    final shape = sheet.shape! as RoundedRectangleBorder;
    final scheme = AppTheme.light().colorScheme;
    expect(
      shape.borderRadius,
      const BorderRadius.vertical(top: Radius.circular(32)),
    );
    expect(shape.side, BorderSide(color: scheme.primary, width: 2));
    expect(sheet.backgroundColor, scheme.surface);
    expect(sheet.showDragHandle, isFalse);
  });

  testWidgets('closes on a tap outside it', (tester) async {
    await _open(tester);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(find.text('Title'), findsNothing);
  });
}
