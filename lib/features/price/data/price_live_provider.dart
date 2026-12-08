import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/lifecycle/poll_gate.dart';
import '../domain/price_tick.dart';
import 'binance_api.dart';
import 'mempool_price_api.dart';

/// Polling stream of the live BTC price with exponential backoff.
///
/// **Two sources, one tick (#134).** Each tick asks Binance first. When
/// that request fails for any reason — a refusal, another 4xx or 5xx, a
/// timeout, a body that does not parse — the same tick asks mempool.space
/// instead. Only when both fail is the tick a failure, and only then does
/// the backoff below grow. A tick says which source answered
/// ([PriceTick.source]), and the screen names it.
///
/// **A refused location is remembered for the session.** Binance answers
/// 451 (and some edges 403) to readers in places it does not serve, and
/// asking again will not change the answer. After the first such reply
/// every tick goes straight to mempool.space until the app process ends —
/// see [binanceRefusalProvider]. Any other failure is per tick: the next
/// tick tries Binance again.
///
/// Normal cadence is one fetch every [_baseInterval] (60 s). After a fetch
/// fails the next attempt waits twice as long, doubling on each consecutive
/// failure up to [_maxInterval] (5 min). A single successful fetch resets
/// the backoff to the base interval.
///
/// Rationale: a sustained network outage on `Timer.periodic(60s)` would
/// fire 60 doomed requests per hour, draining battery on mobile and
/// adding noise to upstream logs. With backoff, a four-hour outage hits
/// the sources roughly 50× instead of 240×, and the first reachability
/// returns the cadence to normal on the very next tick.
///
/// The stream stays open while at least one widget is listening;
/// `ref.onDispose` cancels the pending timer and closes the controller
/// when no one watches anymore.
///
/// **No request while nobody can see the price (#133).** Each tick goes
/// through a [PollGate]: while the Price section is offstage or the app is
/// in the background, a tick that comes due fetches nothing and schedules
/// nothing, and the first moment the price can be seen again fetches once
/// and restarts the loop. A pause that ends before the next tick was due
/// costs no request at all.

const Duration _baseInterval = Duration(seconds: 60);
const Duration _maxInterval = Duration(minutes: 5);

/// Compute the wait until the next tick given the current failure streak.
///
/// `failureStreak == 0` → base interval. `failureStreak == n > 0` →
/// `base × 2^(n-1)`, capped at [_maxInterval]. Exposed for testing via
/// `@visibleForTesting`; treat as private from production code.
@visibleForTesting
Duration nextInterval(int failureStreak) {
  if (failureStreak <= 0) return _baseInterval;
  // 1 << (n-1) for n in [1, 30] is safe; we cap long before that.
  final multiplier = 1 << math.min(failureStreak - 1, 30);
  final candidate = _baseInterval * multiplier;
  return candidate > _maxInterval ? _maxInterval : candidate;
}

/// Whether Binance has refused this reader's location, for as long as the
/// app process runs.
///
/// **Memory only, by decision.** Nothing is persisted: no stored field, no
/// Hive box. A restart asks Binance again, which is also how a reader who
/// travelled, or whose network changed, gets Binance back.
///
/// Its own provider, and not a variable inside [priceLiveProvider], because
/// that provider is torn down whenever the price leaves the screen or the
/// reader pulls to refresh. This one is not auto-disposed, so it lives as
/// long as the `ProviderScope` — which is the app process.
class BinanceRefusal {
  bool _refused = false;

  /// True once Binance has answered 451 or 403.
  bool get refused => _refused;

  /// Records [error] if it is a location refusal; ignores anything else.
  void record(Object error) {
    if (isLocationRefusal(error)) _refused = true;
  }
}

/// Whether [error] is Binance refusing the reader's location: HTTP 451
/// ("unavailable for legal reasons"), or 403 from an edge that refuses the
/// same way. Both mean asking again will not help.
@visibleForTesting
bool isLocationRefusal(Object error) {
  if (error is! DioException) return false;
  final status = error.response?.statusCode;
  return status == 451 || status == 403;
}

final binanceRefusalProvider = Provider<BinanceRefusal>(
  (ref) => BinanceRefusal(),
);

/// Declines Riverpod's retry: this provider owns its cadence.
///
/// An error the stream emits is a reading, not a failed build — the
/// timer loop in [priceLiveProvider] already schedules the next attempt
/// at [nextInterval]. Riverpod's default retry would rebuild the provider
/// ten times — 200 ms after the error, doubling up to 6.4 s — restarting
/// that loop and firing a fresh request each time: eleven requests in the
/// first minute of an outage where the backoff allows two (#135).
Duration? _ownCadence(int retryCount, Object error) => null;

final priceLiveProvider = StreamProvider.autoDispose<PriceTick>((ref) {
  final binance = ref.watch(binanceApiProvider);
  final mempool = ref.watch(mempoolPriceApiProvider);
  final refusal = ref.watch(binanceRefusalProvider);
  final controller = StreamController<PriceTick>();

  Timer? timer;
  var failureStreak = 0;
  final gate = PollGate(ref);

  // Binance first unless it has refused this location; mempool.space on
  // any Binance failure. A failure here is mempool.space's, and means both
  // sources failed this tick.
  Future<PriceTick> fetch() async {
    if (!refusal.refused) {
      try {
        return await binance.tickerPrice();
      } catch (e) {
        refusal.record(e);
      }
    }
    return mempool.latestPrice();
  }

  Future<void> tick() async {
    try {
      final priceTick = await fetch();
      if (controller.isClosed) return;
      controller.add(priceTick);
      failureStreak = 0;
    } catch (e, st) {
      if (controller.isClosed) return;
      controller.addError(e, st);
      failureStreak++;
    }
    if (controller.isClosed) return;
    // Schedule the next tick relative to *completion* of this one, not
    // a fixed wall-clock cadence. This avoids stacking overlapping
    // requests when an upstream call takes longer than the interval.
    timer = Timer(
      nextInterval(failureStreak),
      () => gate.whenVisible(() => unawaited(tick())),
    );
  }

  // Fire-and-forget initial fetch.
  unawaited(tick());

  ref.onDispose(() {
    timer?.cancel();
    controller.close();
  });

  return controller.stream;
}, retry: _ownCadence);
