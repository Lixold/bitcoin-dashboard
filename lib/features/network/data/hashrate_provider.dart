import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/lifecycle/poll_gate.dart';
import '../domain/hashrate_snapshot.dart';
import 'hashrate_api.dart';

/// How often the reading is replaced while the statement is on screen —
/// the 5 min ADR-0002 gives hashrate, difficulty and block info.
const Duration hashrateRefreshInterval = Duration(minutes: 5);

/// Retry policy: none. The cadence is [hashrateRefreshInterval] and
/// nothing else.
///
/// Riverpod 3's default would retry a failed fetch ten times with backoff
/// and hold the statement in its loading state for about 38 seconds
/// meanwhile. A failed reading is answered by the error state and by the
/// next scheduled fetch, and the reader can ask for one at once.
/// ADR-0004 makes stating this the rule.
Duration? _neverRetry(int retryCount, Object error) => null;

/// The current hashrate reading and its weekly trend, replaced every
/// [hashrateRefreshInterval].
///
/// **No cache, and no stale value — decision 6 of #116.** When a fetch
/// fails the provider is in error even if an earlier reading exists, and
/// the screen renders the error.
///
/// The timer is armed before the fetch, so a failed fetch is followed by
/// the next one on the same cadence and the statement recovers by itself.
/// `autoDispose` cancels it when nothing watches the statement. While the
/// statement cannot be seen — its section offstage, the app in the
/// background — a refresh that comes due waits in a [PollGate] and runs
/// once the statement is back on screen (#133).
final hashrateProvider = FutureProvider.autoDispose<HashrateSnapshot>((ref) {
  final api = ref.watch(hashrateApiProvider);
  final gate = PollGate(ref);
  final timer = Timer(
    hashrateRefreshInterval,
    () => gate.whenVisible(ref.invalidateSelf),
  );
  ref.onDispose(timer.cancel);
  return api.fetch();
}, retry: _neverRetry);
