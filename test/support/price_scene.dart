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
/// Every document the screen reads from the CDN comes from a capture in
/// `test/support/fixtures/`: the market snapshot, the FX rates and the
/// history of every range that has one. The live price is the one input
/// without a capture — Binance answers with a symbol and a price and no
/// moment — so the tick below is constructed: the price
/// `price_screen_test.dart` uses, observed half a minute before the clock.
///
/// The clock is frozen at [priceSceneNow], four minutes after the 1M
/// capture the screen opens on, so every age the screen states is the same
/// on every run. No single moment keeps every capture fresh: `market.json`
/// was taken about 25 hours before the history, so the two market
/// statements render with their stale-data notice. That is part of the
/// pinned picture, not a defect of it.
final DateTime priceSceneNow = DateTime.utc(2026, 9, 10, 19, 50);

/// The overrides that put the price screen into [priceSceneNow]'s data
/// state, for `pumpApp` and `pumpRouterApp` alike.
List<Override> priceSceneOverrides() => [
  priceLiveProvider.overrideWith(_oneTick),
  marketProvider.overrideWith(
    (ref) async => MarketSnapshot.fromJson(loadJsonFixture('market.json')),
  ),
  fxRatesProvider.overrideWith(
    (ref) async => FxRates.fromJson(loadJsonFixture('fx-rates.json')),
  ),
  historyProvider.overrideWith(
    (ref, range) async =>
        PriceHistory.fromJson(loadJsonFixture('${range.cacheKey}.json')),
  ),
];

final PriceTick _tick = PriceTick(
  symbol: 'BTCUSDT',
  price: 96442.50,
  observedAt: DateTime.utc(2026, 9, 10, 19, 49, 30),
);

/// One tick on the wire, then silence.
Stream<PriceTick> _oneTick(Ref ref) {
  final controller = StreamController<PriceTick>();
  ref.onDispose(controller.close);
  controller.add(_tick);
  return controller.stream;
}
