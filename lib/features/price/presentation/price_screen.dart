import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/fx/fx_provider.dart';
import '../../../core/market/market_provider.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_header.dart';
import '../../settings/data/money_display_provider.dart';
import '../../settings/presentation/currency_picker_sheet.dart';
import '../data/history_provider.dart';
import '../data/price_live_provider.dart';
import 'price_hero.dart';
import 'price_market_statements.dart';
import 'price_trend_section.dart';

/// Price overview — main landing screen (German label: "Kurs").
///
///   * **Header** — the shared [AppHeader]: brand lockup, currency pill,
///     settings gear
///   * **Hero**   — live price (display serif) with observation timestamp,
///     the same price read back in sats, and where the rate that converted
///     it comes from
///   * **Market movement** — which way the price has gone over the range
///     the reader picked, with the curve underneath as its evidence
///   * **Two statements** — how far below the all-time high the price
///     stands, and how today's trading volume compares with its mean.
///     Bitcoin's share of the crypto market is stated on the Market
///     screen (#226)
///
/// Four sources, and they fail independently. The live price comes from
/// [priceLiveProvider] over a socket, the movement from
/// [historyProvider] for the selected range, the two statements below it
/// from [marketProvider], and the unit all three amounts are read in from
/// [moneyDisplayProvider]. Each section states its own age and shows its
/// own error, because a CDN document being unreachable says nothing about
/// the others.
///
/// **Only the amounts follow the reader's currency.** The distance to the
/// high and the change over a range are ratios: they are the same number
/// in every currency, and putting a symbol on them would be a label the
/// figure does not carry.
class PriceScreen extends ConsumerWidget {
  const PriceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tickAsync = ref.watch(priceLiveProvider);
    final marketAsync = ref.watch(marketProvider);

    // **The pill names the currency the figures are in, not the one the
    // setting asks for.** The two agree whenever the rates can be read,
    // and part company when they cannot: the setting stays where the
    // reader put it, the amounts fall back to what the sources publish,
    // and the pill follows the amounts. A pill reading EUR over dollar
    // figures would not be a display preference, it would be a false
    // statement about the number beneath it.
    final money = ref.watch(moneyDisplayProvider);

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(priceLiveProvider)
            ..invalidate(marketProvider)
            // The rate too: it is a figure like the others, and a reader
            // who pulls after a day away wants today's, not the one the
            // three-hour cache is still holding.
            ..invalidate(fxRatesProvider)
            // The family, not one range: a pull to refresh is a request
            // for current figures, and the four ranges the reader is not
            // looking at are exactly what a later tap will show.
            ..invalidate(historyProvider);
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPad =
                constraints.maxWidth >= AppSpacing.tabletBreakpoint
                ? AppSpacing.screenMarginTablet
                : AppSpacing.screenMarginMobile;

            return ListView(
              padding: EdgeInsets.fromLTRB(
                horizontalPad,
                AppSpacing.s5,
                horizontalPad,
                AppSpacing.screenFootClearance,
              ),
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppHeader(
                        currency: money.currency,
                        onCurrencyTap: () => CurrencyPickerSheet.show(context),
                      ),
                      const SizedBox(height: AppSpacing.s6),
                      PriceHero(tickAsync: tickAsync),
                      const SizedBox(height: AppSpacing.s7),
                      const PriceTrendSection(),
                      const SizedBox(height: AppSpacing.s7),
                      marketAsync.when(
                        loading: () => const PriceMarketLoading(),
                        error: (_, _) => PriceMarketError(
                          onRetry: () => ref.invalidate(marketProvider),
                        ),
                        data: (snapshot) => PriceMarketStatements(
                          snapshot: snapshot,
                          tickAsync: tickAsync,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
