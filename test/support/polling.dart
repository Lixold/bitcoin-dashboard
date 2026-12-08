import 'dart:async';

import 'package:bitcoin_dashboard/features/network/data/difficulty_api.dart';
import 'package:bitcoin_dashboard/features/network/data/hashrate_api.dart';
import 'package:bitcoin_dashboard/features/network/data/mempool_api.dart';
import 'package:bitcoin_dashboard/features/network/domain/difficulty_snapshot.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_snapshot.dart';
import 'package:bitcoin_dashboard/features/network/domain/mempool_snapshot.dart';
import 'package:bitcoin_dashboard/features/price/data/binance_api.dart';
import 'package:bitcoin_dashboard/features/price/data/mempool_price_api.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_tick.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

/// The order the platform walks through, from foreground to suspended.
const List<AppLifecycleState> _ladder = [
  AppLifecycleState.resumed,
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
];

/// Moves the app to [target] the way the platform does: through the
/// binding, which is what `AppLifecycleListener` listens to, one state at a
/// time — the listener asserts on a jump such as `paused` straight to
/// `resumed`. The binding outlives a test, so the first call also registers
/// a tear-down that brings the app back to the foreground.
void reportLifecycle(WidgetTester tester, AppLifecycleState target) {
  final binding = tester.binding;
  var from = _ladder.indexOf(
    binding.lifecycleState ?? AppLifecycleState.detached,
  );
  if (from < 0) {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    from = 0;
  }
  if (target != AppLifecycleState.resumed) {
    addTearDown(() => reportLifecycle(tester, AppLifecycleState.resumed));
  }
  final to = _ladder.indexOf(target);
  final step = to >= from ? 1 : -1;
  for (var i = from + step; i != to + step; i += step) {
    binding.handleAppLifecycleStateChanged(_ladder[i]);
  }
}

/// The four polling providers' API clients, counting what each is asked
/// and opening no socket.
///
/// The three network clients answer with a future that never completes —
/// a provider re-fetches on its timer whether or not the last fetch came
/// back, so the count is all a timing test needs. The price stream only
/// schedules its next tick once a fetch has completed, so its client
/// answers at once. Its mempool.space fallback counts too, and answers at
/// once as well — Binance never fails here, so a request to it is one
/// the provider should not have made.
class CountingApis {
  final mempool = _CountingMempoolApi();
  final hashrate = _CountingHashrateApi();
  final difficulty = _CountingDifficultyApi();
  final binance = _CountingBinanceApi();
  final mempoolPrice = _CountingMempoolPriceApi();

  List<Override> get overrides => [
    mempoolApiProvider.overrideWithValue(mempool),
    hashrateApiProvider.overrideWithValue(hashrate),
    difficultyApiProvider.overrideWithValue(difficulty),
    binanceApiProvider.overrideWithValue(binance),
    mempoolPriceApiProvider.overrideWithValue(mempoolPrice),
  ];

  /// Requests made so far: price (either source), mempool, hashrate,
  /// difficulty.
  ({int price, int mempool, int hashrate, int difficulty}) get calls => (
    price: binance.calls + mempoolPrice.calls,
    mempool: mempool.calls,
    hashrate: hashrate.calls,
    difficulty: difficulty.calls,
  );
}

class _CountingMempoolApi implements MempoolApi {
  int calls = 0;

  @override
  Future<MempoolSnapshot> fetch() {
    calls++;
    return Completer<MempoolSnapshot>().future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingHashrateApi implements HashrateApi {
  int calls = 0;

  @override
  Future<HashrateSnapshot> fetch() {
    calls++;
    return Completer<HashrateSnapshot>().future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingDifficultyApi implements DifficultyApi {
  int calls = 0;

  @override
  Future<DifficultySnapshot> fetch() {
    calls++;
    return Completer<DifficultySnapshot>().future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingBinanceApi implements BinanceApi {
  int calls = 0;

  @override
  Future<PriceTick> tickerPrice({
    String symbol = BinanceApi.defaultSymbol,
  }) async {
    calls++;
    return PriceTick(
      symbol: symbol,
      price: 100000,
      observedAt: DateTime.utc(2026, 11, 21),
      source: PriceSource.binance,
    );
  }
}

class _CountingMempoolPriceApi implements MempoolPriceApi {
  int calls = 0;

  @override
  Future<PriceTick> latestPrice() async {
    calls++;
    return PriceTick(
      symbol: PriceTick.mempoolSymbol,
      price: 100000,
      observedAt: DateTime.utc(2026, 11, 21),
      source: PriceSource.mempool,
    );
  }
}
