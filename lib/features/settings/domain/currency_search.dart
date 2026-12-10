import '../../../l10n/generated/app_localizations.dart';

/// The name of the currency [code] in the language on screen, or `null`
/// when this app has no name for it yet.
///
/// **One ARB key per code, resolved here.** `intl` formats amounts in
/// every currency but has no localised currency *names*, so the names
/// live in the ARB files like every other string, and this switch is the
/// one place that maps a code onto its key — no widget assembles a name.
///
/// **A code without a name is not an error.** The list of codes is the
/// producer's (`fx-rates.json`), not this app's, and the ECB can start
/// quoting a currency before a release names it. Such a code is still
/// offered and still found by its code; only its name is missing. A test
/// holds the captured payload against this switch, so a known code cannot
/// lose its name unnoticed.
String? currencyName(String code, AppL10n l10n) => switch (code) {
  'AUD' => l10n.currencyNameAud,
  'BRL' => l10n.currencyNameBrl,
  'CAD' => l10n.currencyNameCad,
  'CHF' => l10n.currencyNameChf,
  'CNY' => l10n.currencyNameCny,
  'CZK' => l10n.currencyNameCzk,
  'DKK' => l10n.currencyNameDkk,
  'EUR' => l10n.currencyNameEur,
  'GBP' => l10n.currencyNameGbp,
  'HKD' => l10n.currencyNameHkd,
  'HUF' => l10n.currencyNameHuf,
  'IDR' => l10n.currencyNameIdr,
  'ILS' => l10n.currencyNameIls,
  'INR' => l10n.currencyNameInr,
  'ISK' => l10n.currencyNameIsk,
  'JPY' => l10n.currencyNameJpy,
  'KRW' => l10n.currencyNameKrw,
  'MXN' => l10n.currencyNameMxn,
  'MYR' => l10n.currencyNameMyr,
  'NOK' => l10n.currencyNameNok,
  'NZD' => l10n.currencyNameNzd,
  'PHP' => l10n.currencyNamePhp,
  'PLN' => l10n.currencyNamePln,
  'RON' => l10n.currencyNameRon,
  'SEK' => l10n.currencyNameSek,
  'SGD' => l10n.currencyNameSgd,
  'THB' => l10n.currencyNameThb,
  'TRY' => l10n.currencyNameTry,
  'USD' => l10n.currencyNameUsd,
  'ZAR' => l10n.currencyNameZar,
  _ => null,
};

/// The codes in [codes] whose code or name contains [query].
///
/// The match ignores case and diacritics ([foldForSearch]), so "zloty"
/// finds "Złoty" and "islandische" finds "Isländische Krone". [nameOf]
/// gives a code's name in the language on screen, or `null` for a code
/// without one — that code is then matched by its code alone, never
/// hidden.
///
/// **The producer's order is kept.** No ranking, no "selected first": the
/// list narrows in place, so a row the reader has already seen does not
/// move as they type.
///
/// A query that is empty, or only white space, matches every code.
List<String> matchCurrencies(
  List<String> codes,
  String query,
  String? Function(String code) nameOf,
) {
  final needle = foldForSearch(query.trim());
  if (needle.isEmpty) return codes;
  return [
    for (final code in codes)
      if (foldForSearch(code).contains(needle) ||
          foldForSearch(nameOf(code) ?? '').contains(needle))
        code,
  ];
}

/// [text] in lower case, with every Latin letter that carries a diacritic
/// replaced by its base letter, and `ß`, `æ` and `œ` written out.
///
/// Dart has no Unicode decomposition in its core library, so the letters
/// are listed. The table covers Latin-1 and Latin Extended-A, which holds
/// every letter of the currency names in the shipped languages with room
/// to spare; a letter outside it is compared as it is.
String foldForSearch(String text) {
  final lower = text.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    out.write(_folded[char] ?? char);
  }
  return out.toString();
}

// One base letter per line; the empty trailing comments keep the formatter
// from setting every entry on a line of its own.
const Map<String, String> _folded = <String, String>{
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a', //
  'ă': 'a', 'ą': 'a', 'æ': 'ae', //
  'ç': 'c', 'ć': 'c', 'ĉ': 'c', 'ċ': 'c', 'č': 'c', //
  'ď': 'd', 'đ': 'd', 'ð': 'd', //
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ĕ': 'e', 'ė': 'e', //
  'ę': 'e', 'ě': 'e', //
  'ĝ': 'g', 'ğ': 'g', 'ġ': 'g', 'ģ': 'g', //
  'ĥ': 'h', 'ħ': 'h', //
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ĩ': 'i', 'ī': 'i', 'ĭ': 'i', //
  'į': 'i', 'ı': 'i', //
  'ĵ': 'j', 'ķ': 'k', //
  'ĺ': 'l', 'ļ': 'l', 'ľ': 'l', 'ŀ': 'l', 'ł': 'l', //
  'ñ': 'n', 'ń': 'n', 'ņ': 'n', 'ň': 'n', //
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o', //
  'ŏ': 'o', 'ő': 'o', 'œ': 'oe', //
  'ŕ': 'r', 'ŗ': 'r', 'ř': 'r', //
  'ś': 's', 'ŝ': 's', 'ş': 's', 'š': 's', 'ß': 'ss', //
  'ţ': 't', 'ť': 't', 'ŧ': 't', 'þ': 'th', //
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ũ': 'u', 'ū': 'u', 'ŭ': 'u', //
  'ů': 'u', 'ű': 'u', 'ų': 'u', //
  'ŵ': 'w', 'ý': 'y', 'ÿ': 'y', 'ŷ': 'y', //
  'ź': 'z', 'ż': 'z', 'ž': 'z', //
};
