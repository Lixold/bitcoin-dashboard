import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/lifecycle/poll_gate.dart';
import '../domain/price_tick.dart';
import 'binance_api.dart';

/// Polling stream of the live BTC/USDT price with exponential backoff.
///
/// Normal cadence is one fetch every [_baseInterval] (60 s). After a fetch
/// fails the next attempt waits twice as long, doubling on each consecutive
/// failure up to [_maxInterval] (5 min). A single successful fetch resets
/// the backoff to the base interval.
///
/// Rationale: a sustained network outage on `Timer.periodic(60s)` would
/// fire 60 doomed requests per hour, draining battery on mobile and
/// adding noise to upstream logs. With backoff, a four-hour outage hits
/// Binance roughly 50× instead of 240×, and the first reachability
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
  final api = ref.watch(binanceApiProvider);
  final controller = StreamController<PriceTick>();

  Timer? timer;
  var failureStreak = 0;
  final gate = PollGate(ref);

  Future<void> tick() async {
    try {
      final priceTick = await api.tickerPrice();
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
