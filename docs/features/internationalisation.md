# Feature: internationalisation

The app is for Bitcoin users worldwide. Language, currency and regional news
adapt to the reader. Internationalisation is part of the architecture from the
start; adding it later is expensive and error-prone. The requirements are NF05
in the
[non-functional requirements](../product/non-functional-requirements.md#nf05--internationalisation)
and F09.1 to F09.4, F09.6, F09.8 to F09.10 in the
[functional requirements](../product/functional-requirements.md#f09--app-settings-and-internationalisation).

Language of the app, language of the news and currency are three independent
settings. A reader can use the app in German, read news in German and English,
and see prices in Swiss francs.

## Languages

Ten languages are the target of the first full release; fifteen is the long-term
scope. The *wave* is the news rollout wave from
[ADR-0006](../adr/0006-news-filtering-and-lexicon-tagging.md): waves 1 to 4 make
up the first ten languages. News for a language can go live before its UI is
translated.

| Language | Locale | Default currency | Wave |
|---|---|---|---|
| English | `en` | USD | 1 |
| German | `de` | EUR | 1 |
| Turkish | `tr` | TRY | 2 |
| Portuguese (Brazil) | `pt_BR` | BRL | 2 |
| Spanish | `es` | USD or EUR | 3 |
| French | `fr` | EUR | 3 |
| Japanese | `ja` | JPY | 3 |
| Chinese (simplified) | `zh` | CNY | 4 |
| Korean | `ko` | KRW | 4 |
| Italian | `it` | EUR | 4 |
| Arabic (right to left) | `ar` | — | 5 |
| Russian | `ru` | RUB | 5 |
| Hindi | `hi` | INR | 5 |
| Bengali | `bn` | BDT | 5 |
| Urdu | `ur` | PKR | 5 |

The app ships `app_en.arb` and `app_de.arb` today. Feeds, sources and the
reasons for the order are in [news feed sources](../research/news-feed-sources.md).

## Currencies

All currencies of the ECB reference rate feed, updated daily by `cron-fx-rates`.
`data/fx-rates.json` carries 30 currencies as a full conversion matrix
([ADR-0005](../adr/0005-static-json-api-via-cdn.md)), and the app converts on the
device: `price_local = price_usd × fx_rates["USD"][currency]`.

**Currency names.** `intl` formats amounts in every currency but has no
localised currency names, so the names are strings like any other: one ARB key
per code (`currencyNameChf` → "Swiss franc" / "Schweizer Franken"), resolved in
`currencyName` (`lib/features/settings/domain/currency_search.dart`). The
currency picker lists code, name and symbol, and its search matches the code
and the name in the language on screen, ignoring case and diacritics. A new
locale therefore brings thirty names with it; until it does, it falls back to
English like every other string. A code the producer publishes before the app
names it is still offered and still found by its code.

The default currencies RUB, BDT and PKR in the table are not in that set, and
Arabic has no default yet. Before those languages ship, the default is either
another currency or the FX source gains a second provider; this has to be
decided with wave 5.

## Implementation

**Packages.** `flutter_localizations` and `intl`; ARB files as the translation
format, as is standard in Flutter. `l10n.yaml` makes `lib/l10n/app_en.arb` the
template; the generated classes live in `lib/l10n/generated/` and are never
edited by hand ([CLAUDE.md §3](../../CLAUDE.md)).

```
lib/l10n/
  app_en.arb      template language
  app_de.arb
  …
```

**Locale detection at launch** (F09.3):

1. Read the device's preferred locales.
2. The language is the first of them the app ships; otherwise English. The
   app locale keeps that device locale's region (`de-CH` stays `de-CH`), so
   numbers and dates are written the way the region writes them (F09.8,
   F09.9) while the strings still come from the language's ARB file.
3. The currency follows the region of the *primary* device locale, from the
   table below; a region that is missing, or whose currency `fx-rates.json`
   does not carry, gives USD. de-DE gives German and EUR, de-CH German and
   CHF, fr-FR English and EUR, ja-JP English and JPY.
4. Load the stored settings; a stored value overrides the detected one,
   field by field. A stored language without a region takes the region of
   the device locale of the same language, so choosing German on a `de-CH`
   device keeps Swiss formatting; an English UI on that device stays
   English-formatted, because no device locale asks for `en-CH`.

The detected values are not written to the settings box. The box holds what
the reader chose; a reader who has chosen nothing keeps following the device.
The pure mapping is `LocaleDefaults` in `lib/features/settings/domain/`.

| Currency | Regions |
|---|---|
| EUR | AT, BE, BG, CY, DE, EE, ES, FI, FR, GR, HR, IE, IT, LT, LU, LV, MT, NL, PT, SI, SK, AD, MC, SM, VA |
| CHF | CH, LI |
| USD | US, PR, EC, SV, PA |
| One region each | AU AUD, BR BRL, CA CAD, CN CNY, CZ CZK, DK DKK, GB GBP, HK HKD, HU HUF, ID IDR, IL ILS, IN INR, IS ISK, JP JPY, KR KRW, MX MXN, MY MYR, NO NOK, NZ NZD, PH PHP, PL PLN, RO RON, SE SEK, SG SGD, TH THB, TR TRY, ZA ZAR |

Only currencies of the ECB set are mapped; a test holds the table against
the captured `fx-rates.json`.

**Numbers and dates** follow the full app locale, region included. Every
region is kept rather than a curated list: `intl` and the Material
localisations look up `de_CH` first and fall back to `de` where they hold
nothing for the region, and `AppL10n` resolves by language, so `de-CH` reads
`app_de.arb` and writes `1’234.56`, while `de-DE` writes `1.234,56`. The
`MaterialApp` keeps the region through `BitcoinDashboardApp.resolveLocale`;
its default resolution would reduce `de-CH` to the supported `de`.
They are formatted with `intl`: `NumberFormat.currency` for
prices, `NumberFormat.percentPattern` for percentages, `NumberFormat.compact`
for large amounts such as the market capitalisation, `DateFormat.yMMMd` and
`DateFormat.MMMd` for dates and `DateFormat.Hm` for times. Satoshis have no
decimal separator and take the locale's grouping.

**News.** There is no query endpoint. The app fetches `data/news-{lang}.json`
for every chosen news language and merges the lists on the device, newest first
([ADR-0005](../adr/0005-static-json-api-via-cdn.md)).

## Translation workflow

1. Base strings are maintained in English in `app_en.arb`.
2. Every user-facing string goes into `app_en.arb` and `app_de.arb` in the same
   pull request; other locales fall back to English until translated.
3. Initial translations of further languages come from a translation tool or
   are written by hand; who does them and how they are reviewed is open (see
   below).
4. Corrections from the community come as pull requests; ARB files are plain
   text.

## Open questions

- Right-to-left support for Arabic. Flutter supports it natively, but the UI
  needs its own tests before the release of `ar`.
- Whether translations can be delivered without an app update (remote strings).
  NF05.4 settles the news side; UI strings are compiled into the app.
- Who does the initial translations, and who reviews them?
- Store listings (screenshots, descriptions) in every language
  ([distribution](../deployment/distribution.md)).
