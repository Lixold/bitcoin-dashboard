import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/http/cache_first.dart';
import '../../../core/http/cdn_client.dart';
import '../../../core/http/retry.dart';
import '../../../core/lifecycle/poll_gate.dart';
import '../../../core/time/clock.dart';
import '../../../core/history/price_history.dart';
import '../../../core/history/price_range.dart';
import '../domain/long_term_average.dart';
import 'average_cache.dart';

/// Age of the producer's `fetchedAt` past which the statement says how old
/// its data is — 48 hours, decision 6 of #35.
///
/// The number `PriceRange.all` already uses for the alert stage of the
/// same document: one certainly missed daily rewrite and most of a
/// second. A healthy file is up to about 24 hours old.
final Duration averageStaleAge = PriceRange.all.longStaleAge;

/// What the 200-week statement renders: the published series, and whether
/// it is shown because the fetch that should have replaced it failed.
class AverageReading {
  const AverageReading({required this.history, required this.isFallback});

  final PriceHistory history;

  /// True when a fetch was made and failed, and [history] is the cached
  /// copy served in its place.
  final bool isFallback;

  /// The reading, or `null` when the series is shorter than
  /// [LongTermAverage.window].
  LongTermAverage? get average => LongTermAverage.from(history);

  /// Whether the statement says how old its data is at [now] — decision 6:
  /// a cached copy after a failed fetch, or `fetchedAt` older than
  /// [averageStaleAge].
  bool isStaleAt(DateTime now) =>
      isFallback || history.ageAt(now) > averageStaleAge;
}

/// The long-range series behind the 200-week statement, cache-first and
/// read again every [AverageCache.ttl] while the statement can be seen.
///
/// Reads `history-ALL.json` through [CdnClient] in the order every cached
/// provider of the app uses (see [cacheFirst]): a cached copy inside its
/// TTL, else a fresh fetch, else the cached copy at any age. Only with
/// nothing usable cached does a failed fetch surface as the error state.
///
/// The document is the one the price screen's `ALL` range reads, and
/// [AverageCache] shares its cache entry rather than keeping a second copy.
///
/// **The refresh.** A timer armed before the read invalidates the provider
/// after [AverageCache.ttl]; while the section cannot be seen the refresh
/// waits in a [PollGate] and runs once when it is back, which is what
/// makes the app read the document again when it resumes after the TTL
/// has passed. A resume inside the TTL finds the timer still pending and
/// asks nothing.
///
/// Retry policy: none. Riverpod 3's default would retry a failed fetch ten
/// times and hold the statement in its loading state for about 38 seconds
/// meanwhile; the resilience this daily document needs is the cached copy,
/// not a burst of retries. With nothing cached and the CDN unreachable the
/// honest answer is the error state and a retry the reader chooses.
final longTermAverageProvider = FutureProvider.autoDispose<AverageReading>((
  ref,
) async {
  final cdn = ref.watch(cdnClientProvider);
  final cache = ref.watch(averageCacheProvider);
  // Read before the timer is armed: the copy this read stores is stamped
  // with it, so the refresh one TTL on always finds that copy at or past
  // its TTL and fetches.
  final now = ref.watch(clockProvider)().toUtc();
  final gate = PollGate(ref);
  final timer = Timer(
    AverageCache.ttl,
    () => gate.whenVisible(ref.invalidateSelf),
  );
  ref.onDispose(timer.cancel);

  // Whether the copy on screen is a fallback is not something [cacheFirst]
  // reports, so it is read off the two calls it makes: a fetch that was
  // attempted and never reached `write` failed, and what came back is the
  // cache.
  var fetched = false;
  var stored = false;
  final history = await cacheFirst(
    read: cache.read,
    write: (payload, now) async {
      await cache.write(payload, now);
      stored = true;
    },
    ttl: AverageCache.ttl,
    fetch: () {
      fetched = true;
      return cdn.fetchJson(PriceRange.all.path);
    },
    parse: PriceHistory.fromJson,
    now: now,
  );
  return AverageReading(history: history, isFallback: fetched && !stored);
}, retry: neverRetry);
