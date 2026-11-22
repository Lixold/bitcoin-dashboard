import 'dart:ui' show Locale;

import 'package:bitcoin_dashboard/features/settings/domain/locale_defaults.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fixtures.dart';

const List<Locale> _shipped = [Locale('en'), Locale('de')];

LocaleDefaults _resolve(List<Locale> device) =>
    LocaleDefaults.resolve(device, supportedLocales: _shipped);

void main() {
  group('the mapping the issue names', () {
    final cases = <Locale, (String, String)>{
      const Locale('de', 'DE'): ('de', 'EUR'),
      const Locale('de', 'CH'): ('de', 'CHF'),
      const Locale('en', 'US'): ('en', 'USD'),
      const Locale('fr', 'FR'): ('en', 'EUR'),
      const Locale('ja', 'JP'): ('en', 'JPY'),
    };
    for (final MapEntry(key: device, value: (language, currency))
        in cases.entries) {
      test('${device.toLanguageTag()} → $language / $currency', () {
        final result = _resolve([device]);
        expect(result.locale, Locale(language));
        expect(result.fiatCurrency, currency);
      });
    }
  });

  test('the language comes from the first device locale the app ships', () {
    final result = _resolve(const [Locale('fr', 'FR'), Locale('de', 'DE')]);
    expect(result.locale, const Locale('de'));
  });

  test('the currency follows the primary locale, not the language match', () {
    final result = _resolve(const [Locale('fr', 'CH'), Locale('en', 'GB')]);
    expect(result.locale, const Locale('en'));
    expect(result.fiatCurrency, 'CHF');
  });

  test('a region outside the FX set falls back to USD', () {
    expect(_resolve(const [Locale('ru', 'RU')]).fiatCurrency, 'USD');
  });

  test('a locale without a region falls back to USD', () {
    final result = _resolve(const [Locale('de')]);
    expect(result.locale, const Locale('de'));
    expect(result.fiatCurrency, 'USD');
  });

  test('an empty device list falls back to en / USD', () {
    final result = _resolve(const []);
    expect(result.locale, const Locale('en'));
    expect(result.fiatCurrency, 'USD');
  });

  test('a script subtag does not stop the language matching', () {
    final result = _resolve(const [
      Locale.fromSubtags(languageCode: 'de', scriptCode: 'Latn'),
    ]);
    expect(result.locale, const Locale('de'));
  });

  test('every mapped currency is one the FX payload carries', () {
    final meta = loadJsonFixture('fx-rates.json')['_meta'] as Map;
    final published = (meta['currencies'] as List).cast<String>().toSet();
    final mapped = LocaleDefaults.currencyByRegion.values.toSet();
    expect(published, containsAll(mapped));
    expect(published, contains(LocaleDefaults.fallbackCurrency));
  });
}
