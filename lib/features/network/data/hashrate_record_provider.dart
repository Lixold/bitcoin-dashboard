import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/lifecycle/poll_gate.dart';
import '../domain/hashrate_record_snapshot.dart';
import 'hashrate_record_api.dart';

/// How often the record reading is replaced while the statement is on
/// screen — once an hour, decision 7 of #120.
///
/// The record can only change at a day boundary and the 7-day mean moves
/// slowly, so the five-minute cadence of the weekly trend would move the
/// 430 KB series about every five minutes for nothing (ADR-0002).
const Duration hashrateRecordRefreshInterval = Duration(hours: 1);

/// Retry policy: none. The cadence is [hashrateRecordRefreshInterval] and
/// nothing else (ADR-0004). A failed reading is answered by the error
/// state, the reader's retry and the next scheduled fetch.
Duration? _neverRetry(int retryCount, Object error) => null;

/// The current 7-day mean against the record 7-day mean, replaced every
/// [hashrateRecordRefreshInterval].
///
/// **No cache, and no stale value.** When a fetch fails the provider is in
/// error even if an earlier reading exists, and the screen renders the
/// error (decision 7).
///
/// The timer is armed before the fetch, so a failed fetch is followed by
/// the next one on the same cadence. `autoDispose` cancels it when nothing
/// watches the statement; while the statement cannot be seen, a refresh
/// that comes due waits in a [PollGate] and runs once it is back (#133).
final hashrateRecordProvider =
    FutureProvider.autoDispose<HashrateRecordSnapshot>((ref) {
      final api = ref.watch(hashrateRecordApiProvider);
      final gate = PollGate(ref);
      final timer = Timer(
        hashrateRecordRefreshInterval,
        () => gate.whenVisible(ref.invalidateSelf),
      );
      ref.onDispose(timer.cancel);
      return api.fetch();
    }, retry: _neverRetry);
