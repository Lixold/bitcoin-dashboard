import 'package:bitcoin_dashboard/core/fx/fx_rates.dart';
import 'package:bitcoin_dashboard/features/settings/domain/currency_search.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';

final AppL10n _en = lookupAppL10n(const Locale('en'));
final AppL10n _de = lookupAppL10n(const Locale('de'));

/// The thirty codes as the captured `fx-rates.json` offers them.
List<String> _published() =>
    FxRates.fromJson(loadJsonFixture('fx-rates.json')).currencies;

List<String> _search(String query, AppL10n l10n) =>
    matchCurrencies(_published(), query, (code) => currencyName(code, l10n));

void main() {
  group('currencyName', () {
    test('every code the captured payload offers has a name in both '
        'languages', () {
      // The producer can publish a code before a release names it, and the
      // sheet copes with that — but a code the app already knows must not
      // lose its name unnoticed.
      final codes = _published();
      expect(codes, hasLength(30));
      for (final code in codes) {
        expect(currencyName(code, _en), isNotNull, reason: '$code in en');
        expect(currencyName(code, _de), isNotNull, reason: '$code in de');
        expect(currencyName(code, _en), isNotEmpty, reason: '$code in en');
        expect(currencyName(code, _de), isNotEmpty, reason: '$code in de');
      }
    });

    test('follows the language on screen', () {
      expect(currencyName('CHF', _en), 'Swiss franc');
      expect(currencyName('CHF', _de), 'Schweizer Franken');
    });

    test('is null for a code the app has no name for', () {
      expect(currencyName('XAU', _en), isNull);
    });
  });

  group('foldForSearch', () {
    test('lowers the case', () {
      expect(foldForSearch('Swiss FRANC'), 'swiss franc');
    });

    test('drops diacritics, including the letters NFD would not split', () {
      expect(foldForSearch('Isländische'), 'islandische');
      expect(foldForSearch('Złoty'), 'zloty');
      expect(foldForSearch('króna'), 'krona');
      expect(foldForSearch('Türkische'), 'turkische');
    });

    test('writes out the ligatures', () {
      expect(foldForSearch('Straße'), 'strasse');
    });

    test('leaves letters outside the table as they are', () {
      expect(foldForSearch('₪ ¥'), '₪ ¥');
    });
  });

  group('matchCurrencies', () {
    test('an empty or blank query keeps the whole list', () {
      expect(_search('', _en), _published());
      expect(_search('   ', _en), _published());
    });

    test('matches the code, whatever its case', () {
      expect(_search('chf', _en), ['CHF']);
      expect(_search('JPY', _en), ['JPY']);
    });

    test('matches a part of the name in the language on screen', () {
      expect(_search('fran', _en), ['CHF']);
      expect(_search('yen', _en), ['JPY']);
      expect(_search('Franken', _de), ['CHF']);
    });

    test('does not match the name in a language not on screen', () {
      expect(_search('Franken', _en), isEmpty);
    });

    test('ignores diacritics on either side', () {
      expect(_search('zloty', _en), ['PLN']);
      expect(_search('islandische', _de), ['ISK']);
      // An accent typed by the reader is folded too: "króna" finds the
      // Swedish krona as well as the Icelandic króna.
      expect(_search('króna', _en), ['ISK', 'SEK']);
    });

    test('keeps the producer order', () {
      expect(_search('krone', _de), ['CZK', 'DKK', 'ISK', 'NOK', 'SEK']);
      expect(_search('dollar', _en), [
        'AUD',
        'CAD',
        'HKD',
        'NZD',
        'SGD',
        'USD',
      ]);
    });

    test('code and name may both match without listing a row twice', () {
      // "eur" is the code and the name of the euro.
      expect(_search('eur', _en), ['EUR']);
    });

    test('a code without a name is found by its code, not hidden', () {
      final codes = [..._published(), 'XAU'];
      String? nameOf(String code) => currencyName(code, _en);

      expect(matchCurrencies(codes, '', nameOf), contains('XAU'));
      expect(matchCurrencies(codes, 'xa', nameOf), ['XAU']);
      expect(matchCurrencies(codes, 'gold', nameOf), isEmpty);
    });

    test('a query nothing contains matches nothing', () {
      expect(_search('xyz', _en), isEmpty);
    });
  });
}
