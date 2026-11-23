import 'dart:ui' show Locale;

import 'package:bitcoin_dashboard/features/settings/domain/locale_defaults.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fixtures.dart';

const List<Locale> _shipped = [Locale('en'), Locale('de')];

LocaleDefaults _resolve(List<Locale> device) =>
    LocaleDefaults.resolve(device, supportedLocales: _shipped);

void main() {
  group('the mapping the issue names', () {
    // #136 for language and currency, #154 for the region kept.
    final cases = <Locale, (Locale, String)>{
      const Locale('de', 'DE'): (const Locale('de', 'DE'), 'EUR'),
      const Locale('de', 'CH'): (const Locale('de', 'CH'), 'CHF'),
      const Locale('de', 'AT'): (const Locale('de', 'AT'), 'EUR'),
      const Locale('en', 'US'): (const Locale('en', 'US'), 'USD'),
      const Locale('fr', 'FR'): (const Locale('en'), 'EUR'),
      const Locale('ja', 'JP'): (const Locale('en'), 'JPY'),
    };
    for (final MapEntry(key: device, value: (locale, currency))
        in cases.entries) {
      test('${device.toLanguageTag()} → ${locale.toLanguageTag()} / '
          '$currency', () {
        final result = _resolve([device]);
        expect(result.locale, locale);
        expect(result.fiatCurrency, currency);
      });
    }
  });

  test('the language comes from the first device locale the app ships', () {
    final result = _resolve(const [Locale('fr', 'FR'), Locale('de', 'DE')]);
    expect(result.locale, const Locale('de', 'DE'));
  });

  test('the region comes from the locale that supplied the language', () {
    final result = _resolve(const [Locale('fr', 'CH'), Locale('de', 'AT')]);
    expect(result.locale, const Locale('de', 'AT'));
    expect(result.fiatCurrency, 'CHF');
  });

  test('the currency follows the primary locale, not the language match', () {
    final result = _resolve(const [Locale('fr', 'CH'), Locale('en', 'GB')]);
    expect(result.locale, const Locale('en', 'GB'));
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

  group('withDeviceRegion', () {
    test('adds the region of the device locale of the same language', () {
      expect(
        LocaleDefaults.withDeviceRegion(const Locale('de'), const [
          Locale('en', 'GB'),
          Locale('de', 'ch'),
        ]),
        const Locale('de', 'CH'),
      );
    });

    test('borrows no region from another language', () {
      expect(
        LocaleDefaults.withDeviceRegion(const Locale('en'), const [
          Locale('de', 'CH'),
        ]),
        const Locale('en'),
      );
    });

    test('keeps a region that was chosen', () {
      expect(
        LocaleDefaults.withDeviceRegion(const Locale('de', 'DE'), const [
          Locale('de', 'CH'),
        ]),
        const Locale('de', 'DE'),
      );
    });

    test('leaves the locale alone when the device names no region', () {
      expect(
        LocaleDefaults.withDeviceRegion(const Locale('de'), const [
          Locale('de'),
        ]),
        const Locale('de'),
      );
    });
  });

  test('every mapped currency is one the FX payload carries', () {
    final meta = loadJsonFixture('fx-rates.json')['_meta'] as Map;
    final published = (meta['currencies'] as List).cast<String>().toSet();
    final mapped = LocaleDefaults.currencyByRegion.values.toSet();
    expect(published, containsAll(mapped));
    expect(published, contains(LocaleDefaults.fallbackCurrency));
  });
}
