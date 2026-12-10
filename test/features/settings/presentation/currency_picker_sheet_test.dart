import 'package:bitcoin_dashboard/core/fx/fx_provider.dart';
import 'package:bitcoin_dashboard/core/theme/app_colors.dart';
import 'package:bitcoin_dashboard/core/theme/app_sizes.dart';
import 'package:bitcoin_dashboard/core/fx/fx_rates.dart';
import 'package:bitcoin_dashboard/core/widgets/loading_skeleton.dart';
import 'package:bitcoin_dashboard/features/settings/data/settings_controller.dart';
import 'package:bitcoin_dashboard/features/settings/presentation/currency_picker_sheet.dart';
import 'package:bitcoin_dashboard/features/settings/presentation/sheet_handle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';

/// The sheet is opened rather than pumped directly: what it puts on screen
/// is only half of it — the other half is that it closes on a choice and
/// leaves the preference behind.
Future<void> _openSheet(
  WidgetTester tester, {
  required List<Override> overrides,
  Locale locale = const Locale('en'),
}) async {
  await pumpApp(
    tester,
    locale: locale,
    overrides: overrides,
    child: Builder(
      builder: (context) => TextButton(
        onPressed: () => CurrencyPickerSheet.show(context),
        child: const Text('open'),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Override _ratesAre(FxRates rates) =>
    fxRatesProvider.overrideWith(asyncData(rates));

FxRates _published() => FxRates.fromJson(loadJsonFixture('fx-rates.json'));

/// Reads or writes the stored preference through the controller that owns
/// the box, so the test never has to know the key it is kept under.
Future<void> _choose(String code) async {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await container
      .read(settingsControllerProvider.notifier)
      .setFiatCurrency(code);
}

String _stored() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container.read(settingsControllerProvider).fiatCurrency;
}

void main() {
  setUpTestHive(inMemory: true, clearBetweenTests: true);

  testWidgets('lists what the published rates can reach', (tester) async {
    await _openSheet(tester, overrides: [_ratesAre(_published())]);

    expect(find.text('Choose a currency'), findsOneWidget);
    // All thirty, in the order the producer lists them. The first is on
    // screen; the rest are in the list behind it.
    expect(find.text('AUD'), findsOneWidget);
    expect(find.text('EUR'), findsOneWidget);
    expect(
      find.text('BTC'),
      findsNothing,
      reason: 'this picker sets the fiat unit, not the crypto one',
    );
  });

  testWidgets('the drag handle is a short bar, not the width of the sheet', (
    tester,
  ) async {
    useView(tester, TestView.phone);
    await _openSheet(tester, overrides: [_ratesAre(_published())]);

    final bar = find.descendant(
      of: find.byType(SheetHandle),
      matching: find.byType(DecoratedBox),
    );
    expect(
      tester.getSize(bar),
      const Size(AppSizes.sheetHandleWidth, AppSizes.sheetHandleHeight),
    );
    expect(
      tester.getCenter(bar).dx,
      tester.getCenter(find.byType(CurrencyPickerSheet)).dx,
    );
  });

  testWidgets('shows the symbol each code will set amounts in', (tester) async {
    await _openSheet(tester, overrides: [_ratesAre(_published())]);

    // Eight of the thirty share the dollar sign, so the code leads and
    // the symbol follows it rather than standing on its own.
    expect(
      find.descendant(
        of: find.byType(CurrencyPickerSheet),
        matching: find.text('€'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('choosing a currency stores it and closes', (tester) async {
    await _openSheet(tester, overrides: [_ratesAre(_published())]);

    // Thirty rows do not fit in the sheet, and EUR is the eighth: the
    // list has to be brought to it before it can be tapped.
    await tester.ensureVisible(find.text('EUR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('EUR'));
    await tester.pumpAndSettle();

    expect(find.byType(CurrencyPickerSheet), findsNothing);
    expect(_stored(), 'EUR');
  });

  testWidgets('marks the currency already set', (tester) async {
    await _choose('EUR');

    await _openSheet(tester, overrides: [_ratesAre(_published())]);

    // Marked the way the rest of the system marks a current choice: the
    // label turns `primary`. The glyph set has no check mark.
    expect(
      tester.widget<Text>(find.text('EUR')).style?.color,
      AppColors.primary,
    );
    expect(
      tester.widget<Text>(find.text('AUD')).style?.color,
      AppColors.darkOnSurface,
    );
  });

  testWidgets('holds the space while the list is being fetched', (
    tester,
  ) async {
    await _openSheet(
      tester,
      overrides: [fxRatesProvider.overrideWith(asyncLoading())],
    );

    expect(find.byType(LoadingSkeleton), findsWidgets);
    expect(find.text('AUD'), findsNothing);
  });

  testWidgets('says so when there is no list to show', (tester) async {
    await _openSheet(
      tester,
      overrides: [
        fxRatesProvider.overrideWith(asyncError(Exception('offline'))),
      ],
    );

    expect(
      find.textContaining('currency list could not be loaded'),
      findsOneWidget,
    );
    expect(find.byType(LoadingSkeleton), findsNothing);
  });

  testWidgets('a document quoting nothing reads the same as none', (
    tester,
  ) async {
    // Both leave the reader with nothing to pick, and the remedy for both
    // is the same — so they are not told apart on screen.
    final empty = FxRates.fromJson(const <String, dynamic>{
      '_meta': <String, dynamic>{'fetchedAt': '2026-09-10T16:15:46+00:00'},
    });

    await _openSheet(tester, overrides: [_ratesAre(empty)]);

    expect(
      find.textContaining('currency list could not be loaded'),
      findsOneWidget,
    );
  });

  testWidgets('the unavailable line is localised', (tester) async {
    await _openSheet(
      locale: const Locale('de'),
      tester,
      overrides: [
        fxRatesProvider.overrideWith(asyncError(Exception('offline'))),
      ],
    );

    expect(find.textContaining('Währungsliste'), findsOneWidget);
  });

  group('search', () {
    Finder field() => find.descendant(
      of: find.byType(CurrencyPickerSheet),
      matching: find.byType(TextField),
    );

    testWidgets('names each currency in the language on screen', (
      tester,
    ) async {
      await _openSheet(tester, overrides: [_ratesAre(_published())]);
      expect(find.text('Australian dollar'), findsOneWidget);
    });

    testWidgets('names are localised', (tester) async {
      await _openSheet(
        tester,
        locale: const Locale('de'),
        overrides: [_ratesAre(_published())],
      );

      expect(find.text('Australischer Dollar'), findsOneWidget);
      expect(find.text('Code oder Name suchen'), findsOneWidget);
    });

    testWidgets('the field does not take focus when the sheet opens', (
      tester,
    ) async {
      await _openSheet(tester, overrides: [_ratesAre(_published())]);

      // On a phone the keyboard would cover half the list on every open.
      expect(tester.widget<TextField>(field()).autofocus, isFalse);
      expect(
        tester.testTextInput.isVisible,
        isFalse,
        reason: 'no keyboard until the reader taps the field',
      );
    });

    testWidgets('typing part of a name narrows the list to it', (tester) async {
      await _openSheet(tester, overrides: [_ratesAre(_published())]);

      await tester.enterText(field(), 'fran');
      await tester.pump();

      expect(find.text('Swiss franc'), findsOneWidget);
      expect(find.text('AUD'), findsNothing);
      expect(find.text('Australian dollar'), findsNothing);
    });

    testWidgets('typing a code finds it, whatever its case', (tester) async {
      await _openSheet(tester, overrides: [_ratesAre(_published())]);

      await tester.enterText(field(), 'jpy');
      await tester.pump();

      expect(find.text('JPY'), findsOneWidget);
      expect(find.text('Japanese yen'), findsOneWidget);
      expect(find.text('AUD'), findsNothing);
    });

    testWidgets('several matches keep the order the producer lists them in', (
      tester,
    ) async {
      await _openSheet(
        tester,
        locale: const Locale('de'),
        overrides: [_ratesAre(_published())],
      );

      await tester.enterText(field(), 'krone');
      await tester.pump();

      final shown = [
        for (final code in ['CZK', 'DKK', 'ISK', 'NOK', 'SEK'])
          tester.getTopLeft(find.text(code)).dy,
      ];
      expect(shown, orderedEquals([...shown]..sort()));
      expect(find.text('EUR'), findsNothing);
    });

    testWidgets('says so when nothing matches, instead of an empty list', (
      tester,
    ) async {
      await _openSheet(tester, overrides: [_ratesAre(_published())]);

      await tester.enterText(field(), 'xyz');
      await tester.pump();

      expect(find.text('No currency matches “xyz”.'), findsOneWidget);
      expect(find.byType(ListView), findsNothing);
    });

    testWidgets('the no-match line is localised', (tester) async {
      await _openSheet(
        tester,
        locale: const Locale('de'),
        overrides: [_ratesAre(_published())],
      );

      await tester.enterText(field(), 'xyz');
      await tester.pump();

      expect(find.text('Keine Währung passt zu „xyz“.'), findsOneWidget);
    });

    testWidgets('clearing the field brings the whole list back', (
      tester,
    ) async {
      await _openSheet(tester, overrides: [_ratesAre(_published())]);

      await tester.enterText(field(), 'xyz');
      await tester.pump();
      await tester.enterText(field(), '');
      await tester.pump();

      expect(find.text('AUD'), findsOneWidget);
      expect(find.textContaining('No currency matches'), findsNothing);
    });

    testWidgets('Enter chooses the one currency left and closes', (
      tester,
    ) async {
      await _openSheet(tester, overrides: [_ratesAre(_published())]);

      await tester.enterText(field(), 'fran');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.byType(CurrencyPickerSheet), findsNothing);
      expect(_stored(), 'CHF');
    });

    testWidgets('Enter does not guess between several matches', (tester) async {
      await _choose('EUR');
      await _openSheet(tester, overrides: [_ratesAre(_published())]);

      await tester.enterText(field(), 'dollar');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.byType(CurrencyPickerSheet), findsOneWidget);
      expect(_stored(), 'EUR');
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
        reason: 'the reader can go on typing',
      );
    });

    testWidgets('a code the app has no name for is listed and found', (
      tester,
    ) async {
      // The producer may publish a code before a release names it.
      final json = loadJsonFixture('fx-rates.json');
      final meta = json['_meta'] as Map<String, dynamic>;
      final usd = json['USD'] as Map<String, dynamic>;
      final withGold = <String, dynamic>{
        ...json,
        '_meta': <String, dynamic>{
          ...meta,
          'currencies': [...meta['currencies'] as List<dynamic>, 'XAU'],
        },
        'USD': <String, dynamic>{...usd, 'XAU': 0.0003},
      };
      final rates = FxRates.fromJson(withGold);
      expect(rates.currencies, contains('XAU'));

      await _openSheet(tester, overrides: [_ratesAre(rates)]);
      await tester.enterText(field(), 'xau');
      await tester.pump();

      // The code, and the symbol intl falls back to — the code again. The
      // name between them is left empty rather than invented.
      expect(find.text('XAU'), findsNWidgets(2));
      expect(find.text('AUD'), findsNothing);
    });

    testWidgets('the field stays but is disabled while the list loads', (
      tester,
    ) async {
      await _openSheet(
        tester,
        overrides: [fxRatesProvider.overrideWith(asyncLoading())],
      );

      expect(tester.widget<TextField>(field()).enabled, isFalse);
      expect(
        find.ancestor(of: field(), matching: find.byType(Opacity)),
        findsOneWidget,
        reason: 'hint, fill and outline recede together',
      );
      expect(find.byType(LoadingSkeleton), findsWidgets);
    });

    testWidgets('the sheet stays as tall as what it holds while loading', (
      tester,
    ) async {
      const screen = Size(390, 844);
      useView(tester, screen);
      await _openSheet(
        tester,
        overrides: [fxRatesProvider.overrideWith(asyncLoading())],
      );

      // Five skeleton rows under the field, not a sheet pulled up to the
      // top of the screen.
      expect(
        tester.getSize(find.byType(CurrencyPickerSheet)).height,
        lessThan(screen.height / 2),
      );
    });

    testWidgets('the field is disabled when there is no list to search', (
      tester,
    ) async {
      await _openSheet(
        tester,
        overrides: [
          fxRatesProvider.overrideWith(asyncError(Exception('offline'))),
        ],
      );

      expect(tester.widget<TextField>(field()).enabled, isFalse);
      expect(
        find.textContaining('currency list could not be loaded'),
        findsOneWidget,
      );
    });

    testWidgets('the sheet rides above the keyboard and the list fits the '
        'space left', (tester) async {
      const screen = Size(390, 844);
      const keyboard = 300.0;
      useView(tester, screen);
      await _openSheet(tester, overrides: [_ratesAre(_published())]);

      tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      final list = tester.getRect(
        find.descendant(
          of: find.byType(CurrencyPickerSheet),
          matching: find.byType(ListView),
        ),
      );
      expect(
        list.bottom,
        lessThanOrEqualTo(screen.height - keyboard),
        reason: 'the list sits above the keyboard, not under it',
      );
      expect(
        list.height,
        lessThanOrEqualTo(
          (screen.height - keyboard) * CurrencyPickerSheet.maxHeightFactor,
        ),
      );
      expect(tester.getRect(field()).top, greaterThanOrEqualTo(0));
    });
  });
}
