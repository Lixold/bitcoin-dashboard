import 'dart:async';

import 'package:bitcoin_dashboard/core/fx/fx_provider.dart';
import 'package:bitcoin_dashboard/core/fx/fx_rates.dart';
import 'package:bitcoin_dashboard/features/price/data/history_provider.dart';
import 'package:bitcoin_dashboard/features/price/data/market_provider.dart';
import 'package:bitcoin_dashboard/features/price/data/price_live_provider.dart';
import 'package:bitcoin_dashboard/features/price/domain/market_snapshot.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_history.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_tick.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_harness.dart';
import 'fixtures.dart';

/// The price screen in its data state, as the golden tests render it.
///
/// Every document the screen reads from the CDN comes from one capture set
/// in `test/support/fixtures/price-scene/`, taken together: the market
/// snapshot — with the `volume30d` block the volume statement reads — the
/// FX rates and the history of every range that has one. The set lives in
/// its own directory because the captures one level up are inputs of other
/// tests: `market.json` there is the payload from before `volume30d`
/// existed, and stays that way. The live price is the one input without a
/// capture — Binance answers with a symbol and a price and no moment — so
/// the tick below is constructed: the last close of the 1D capture,
/// observed half a minute before the clock, so the hero price, the chart
/// and the distance to the all-time high read the same market.
///
/// The clock is frozen at [priceSceneNow], four minutes after the history
/// capture the screen opens on, so every age the screen states is the same
/// on every run. The market snapshot was taken four seconds after the
/// history and the FX rates are the previous ECB day's, so every statement
/// renders as fresh.
final DateTime priceSceneNow = DateTime.utc(2026, 11, 24, 8, 4);

/// The overrides that put the price screen into [priceSceneNow]'s data
/// state, for `pumpApp` and `pumpRouterApp` alike.
List<Override> priceSceneOverrides() => [
  priceLiveProvider.overrideWith(_oneTick),
  marketProvider.overrideWith(
    (ref) async =>
        MarketSnapshot.fromJson(loadJsonFixture('price-scene/market.json')),
  ),
  fxRatesProvider.overrideWith(
    (ref) async =>
        FxRates.fromJson(loadJsonFixture('price-scene/fx-rates.json')),
  ),
  historyProvider.overrideWith(
    (ref, range) async => PriceHistory.fromJson(
      loadJsonFixture('price-scene/${range.cacheKey}.json'),
    ),
  ),
];

final PriceTick _tick = PriceTick(
  symbol: 'BTCUSDT',
  price: 60374.957145714376,
  observedAt: DateTime.utc(2026, 11, 24, 8, 3, 30),
  source: PriceSource.binance,
);

/// One tick on the wire, then silence.
Stream<PriceTick> _oneTick(Ref ref) {
  final controller = StreamController<PriceTick>();
  ref.onDispose(controller.close);
  controller.add(_tick);
  return controller.stream;
}
