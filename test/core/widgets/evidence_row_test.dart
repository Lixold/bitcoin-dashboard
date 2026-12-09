import 'package:bitcoin_dashboard/core/widgets/evidence_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _row({required String label, required String value, double? width}) =>
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: EvidenceRow(label: label, value: value),
          ),
        ),
      ),
    );

void main() {
  testWidgets('sets the label in caps and the value as given', (tester) async {
    await tester.pumpWidget(_row(label: 'Volume, 24 h', value: r'$31.2 bn'));

    expect(find.text('VOLUME, 24 H'), findsOneWidget);
    expect(find.text(r'$31.2 bn'), findsOneWidget);
  });

  testWidgets('puts the label at the start and the value at the end', (
    tester,
  ) async {
    await tester.pumpWidget(_row(label: 'Share', value: '57.4 %', width: 320));

    final row = tester.getRect(find.byType(EvidenceRow));
    expect(tester.getTopLeft(find.text('SHARE')).dx, row.left);
    expect(tester.getTopRight(find.text('57.4 %')).dx, row.right);
  });

  testWidgets('a long label and a long value share a narrow row', (
    tester,
  ) async {
    await tester.pumpWidget(
      _row(
        label: 'Handelsvolumen der letzten 24 Stunden',
        value: r'$31,234,567,890.12',
        width: 200,
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
