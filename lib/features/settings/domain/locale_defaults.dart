import 'dart:ui' show Locale;

/// What the app speaks and counts in when the reader has chosen nothing
/// yet, derived from the device's own locale list (F09.3).
///
/// Pure: it takes the device locales and the locales the app ships as
/// arguments, so the mapping is tested without a platform channel. The
/// stored settings override every value this returns — that precedence
/// lives in `SettingsController`, not here.
class LocaleDefaults {
  const LocaleDefaults({required this.locale, required this.fiatCurrency});

  /// Derives the first-launch language and currency.
  ///
  /// **Language** is the first device locale whose language the app ships,
  /// so a reader whose list is `fr-FR, de-DE` gets German rather than the
  /// fallback. When none matches, [fallbackLocale]. The returned locale
  /// keeps that device locale's region (#154): `de-CH` stays `de-CH`, so
  /// numbers and dates are written the Swiss way while the translations
  /// still come from `app_de.arb` — see [withDeviceRegion].
  ///
  /// **Currency** follows the region of the reader's *primary* device
  /// locale, not of the locale that supplied the language: the region says
  /// where the reader is, and a French speaker in Switzerland counts in
  /// francs whichever language the app ends up in. When the primary locale
  /// carries no region, or its region's currency is not one the app can
  /// convert into, [fallbackCurrency].
  factory LocaleDefaults.resolve(
    List<Locale> deviceLocales, {
    required List<Locale> supportedLocales,
  }) {
    final supportedLanguages = {
      for (final locale in supportedLocales) locale.languageCode,
    };
    final language = deviceLocales
        .map((locale) => locale.languageCode)
        .where(supportedLanguages.contains)
        .firstOrNull;

    final region = deviceLocales.firstOrNull?.countryCode?.toUpperCase();

    return LocaleDefaults(
      locale: language == null
          ? fallbackLocale
          : withDeviceRegion(Locale(language), deviceLocales),
      fiatCurrency: currencyByRegion[region] ?? fallbackCurrency,
    );
  }

  /// [locale] with the region of the first device locale that speaks its
  /// language, or [locale] unchanged.
  ///
  /// The region only steers formatting: `intl` and the Material
  /// localisations look `de_CH` up first and fall back to `de` where they
  /// hold nothing for the region, and `AppL10n` resolves by language, so
  /// every region is kept rather than a curated list (#154, decision 1).
  /// A [locale] that already names a region is returned as it is — that
  /// region was chosen, not detected. The region comes from a device
  /// locale of the *same* language only: an English UI on a `de-CH`
  /// device keeps English formatting, because `en_CH` is a combination
  /// the reader never asked for.
  static Locale withDeviceRegion(Locale locale, List<Locale> deviceLocales) {
    if (locale.countryCode != null && locale.countryCode!.isNotEmpty) {
      return locale;
    }
    final region = deviceLocales
        .where((device) => device.languageCode == locale.languageCode)
        .map((device) => device.countryCode)
        .firstOrNull;
    if (region == null || region.isEmpty) return locale;
    return Locale(locale.languageCode, region.toUpperCase());
  }

  /// The language when the device speaks none the app ships (#136).
  static const Locale fallbackLocale = Locale('en');

  /// The currency when the device's region has none the app converts
  /// into (#136).
  static const String fallbackCurrency = 'USD';

  /// ISO 3166-1 alpha-2 region → ISO 4217 currency.
  ///
  /// **Only currencies the FX payload carries.** `fx-rates.json` holds the
  /// ECB reference set; a region whose currency is outside it (Russia,
  /// Argentina, Nigeria, …) is left out on purpose and lands on
  /// [fallbackCurrency] rather than on a code no rate can honour.
  /// `locale_defaults_test.dart` holds every value here against the
  /// captured payload, so a currency the ECB drops fails the suite rather
  /// than a reader's first launch. The table in
  /// `docs/features/internationalisation.md` is the same list in prose.
  static const Map<String, String> currencyByRegion = {
    // Euro area (21 members since Bulgaria joined on 1 January 2026) and
    // the four microstates that use the euro by agreement.
    'AT': 'EUR', 'BE': 'EUR', 'BG': 'EUR', 'CY': 'EUR', 'DE': 'EUR',
    'EE': 'EUR', 'ES': 'EUR', 'FI': 'EUR', 'FR': 'EUR', 'GR': 'EUR',
    'HR': 'EUR', 'IE': 'EUR', 'IT': 'EUR', 'LT': 'EUR', 'LU': 'EUR',
    'LV': 'EUR', 'MT': 'EUR', 'NL': 'EUR', 'PT': 'EUR', 'SI': 'EUR',
    'SK': 'EUR', 'AD': 'EUR', 'MC': 'EUR', 'SM': 'EUR', 'VA': 'EUR',
    // Swiss franc.
    'CH': 'CHF', 'LI': 'CHF',
    // US dollar.
    'US': 'USD', 'PR': 'USD', 'EC': 'USD', 'SV': 'USD', 'PA': 'USD',
    // One region, one currency.
    'AU': 'AUD', 'BR': 'BRL', 'CA': 'CAD', 'CN': 'CNY', 'CZ': 'CZK',
    'DK': 'DKK', 'GB': 'GBP', 'HK': 'HKD', 'HU': 'HUF', 'ID': 'IDR',
    'IL': 'ILS', 'IN': 'INR', 'IS': 'ISK', 'JP': 'JPY', 'KR': 'KRW',
    'MX': 'MXN', 'MY': 'MYR', 'NO': 'NOK', 'NZ': 'NZD', 'PH': 'PHP',
    'PL': 'PLN', 'RO': 'RON', 'SE': 'SEK', 'SG': 'SGD', 'TH': 'THB',
    'TR': 'TRY', 'ZA': 'ZAR',
  };

  final Locale locale;

  /// ISO 4217 code.
  final String fiatCurrency;
}
