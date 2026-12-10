import 'package:intl/intl.dart';

import '../../../core/format/money_format.dart';
import '../../../core/fx/fx_rates.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'price_tick.dart';

/// What was done with the live price on its way to the screen (#229).
///
/// The header above the amount says *when* and *from whom*; this says
/// *which market* and *what happened to it*. Without it, a `BTC/USDT`
/// next to a euro amount reads as a mistake, and an "ECB rate" note does
/// not say what the rate is for.
enum PriceOrigin {
  /// The amount was converted from the pair's dollars into the reader's
  /// currency with the ECB reference rates — fresh or stale alike: a stale
  /// rate still converted the amount, and the sentence dates it.
  converted,

  /// The reader picked dollars and the market quotes the dollar
  /// stablecoin: shown as USD, and the reader is told why that needs no
  /// conversion.
  stablecoinAsDollar,

  /// The amount is in the currency the market quotes, and there is nothing
  /// to add beyond the market: a true dollar pair in dollars, or a
  /// conversion that could not be made — the amber notice next to it says
  /// so.
  market;

  /// Which sentence the hero shows for [tick] under [money], or `null`
  /// while the rates are on their way: there is no amount on screen then,
  /// so there is nothing to explain.
  static PriceOrigin? of(PriceTick tick, MoneyDisplay money) =>
      switch (money.state) {
        MoneyDisplayState.pending => null,
        MoneyDisplayState.converted => PriceOrigin.converted,
        MoneyDisplayState.unavailable => PriceOrigin.market,
        MoneyDisplayState.source =>
          tick.quotesStablecoin
              ? PriceOrigin.stablecoinAsDollar
              : PriceOrigin.market,
      };
}

/// The sentence under the live price: its insight category and its text.
class PriceOriginSentence {
  const PriceOriginSentence({required this.category, required this.text});

  final String category;
  final String text;

  /// The sentence for [tick] under [money] at [now], in [l10n]'s language,
  /// or `null` when [PriceOrigin.of] has none.
  ///
  /// **The copy is decided here, not in the widget.** The hero renders what
  /// comes back; which of the variants applies is a function of the pair,
  /// the conversion state and the day, and it is tested as one.
  ///
  /// The rate's date names the weekday once the rate is not from today: on
  /// the day itself it says nothing, after it it is what explains a gap
  /// the ECB's calendar left — a Friday rate is the current one all
  /// weekend. The date is formatted without `toLocal()`, because the ECB
  /// publishes in UTC and [FxRates.isFromDayOf] asks in UTC too; the time
  /// of day is not stated, the date is what the reader needs.
  static PriceOriginSentence? of({
    required AppL10n l10n,
    required String locale,
    required PriceTick tick,
    required MoneyDisplay money,
    required DateTime now,
  }) {
    final source = tick.source.displayName;
    final pair = tick.pair;
    switch (PriceOrigin.of(tick, money)) {
      case null:
        return null;

      case PriceOrigin.converted:
        final rates = money.rates!;
        return PriceOriginSentence(
          category: l10n.priceOriginConversionCategory,
          text: l10n.priceOriginConverted(
            pair,
            source,
            money.currency,
            _rateDate(locale, rates, now),
          ),
        );

      case PriceOrigin.stablecoinAsDollar:
        return PriceOriginSentence(
          category: l10n.priceOriginSourceCategory,
          text: l10n.priceOriginStablecoin(pair, source),
        );

      case PriceOrigin.market:
        return PriceOriginSentence(
          category: l10n.priceOriginSourceCategory,
          text: l10n.priceOriginMarket(pair, source),
        );
    }
  }

  static String _rateDate(String locale, FxRates rates, DateTime now) =>
      rates.isFromDayOf(now)
      ? DateFormat.yMMMMd(locale).format(rates.fetchedAt)
      : DateFormat.yMMMMEEEEd(locale).format(rates.fetchedAt);
}
