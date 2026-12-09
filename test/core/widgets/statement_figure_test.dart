import 'package:bitcoin_dashboard/core/widgets/statement_figure.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _figure({bool unitBelow = false}) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 360,
        child: StatementFigure(
          value: r'$97,000',
          unit: 'USD',
          unitBelow: unitBelow,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('sets the unit beside the value by default', (tester) async {
    await tester.pumpWidget(_figure());

    final value = tester.getRect(find.text(r'$97,000'));
    final unit = tester.getRect(find.text('USD'));
    expect(unit.left, greaterThan(value.right));
    expect(unit.top, lessThan(value.bottom));
  });

  testWidgets('sets the unit on its own line under the value on request', (
    tester,
  ) async {
    await tester.pumpWidget(_figure(unitBelow: true));

    final value = tester.getRect(find.text(r'$97,000'));
    final unit = tester.getRect(find.text('USD'));
    expect(unit.top, greaterThanOrEqualTo(value.bottom));
    expect(unit.left, value.left);
  });
}
