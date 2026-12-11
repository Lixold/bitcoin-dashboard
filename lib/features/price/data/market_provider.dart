import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/http/cache_first.dart';
import '../../../core/http/retry.dart';
import '../../../core/http/cdn_client.dart';
import '../../../core/time/clock.dart';
import '../domain/market_snapshot.dart';
import 'market_cache.dart';

/// Path of the document under [CdnClient.host].
const String marketPath = 'data/market.json';

/// The published market snapshot behind the price screen's all-time-high
/// and trading-volume statements, and the market screen's market-share
/// statement (#226).
///
/// Reads `market.json` through [CdnClient], cached on device by
/// [MarketCache]. Three outcomes, in order of preference:
///
///  1. a cached copy younger than [MarketCache.ttl] — no request;
///  2. a fresh fetch, which replaces the cached copy;
///  3. the cached copy at any age, when the fetch fails.
///
/// Only when there is no readable cached copy does a failed fetch surface
/// as an error. That ordering is what makes staleness a state of the
/// screen rather than an outage: the reader keeps the last published
/// figures and is told how old they are.
///
/// The provider does not decide whether the payload is stale, and it does
/// not decide whether a statement can be formed. It answers one question
/// — what did the producer last publish — and hands the screen a snapshot
/// whose figures may individually be absent. A missing field is a state
/// the screen renders; only an unreadable payload is an error.
///
/// Retry policy: none.
///
/// Riverpod 3 retries a failed provider by default — ten attempts with
/// exponential backoff, which holds these statements in their loading
/// state for roughly 38 seconds and spends eleven requests on a document
/// that changes every fifteen minutes. The resilience this data needs is
/// the cached copy below, not a burst of retries: if the CDN cannot be
/// reached and nothing is cached, the honest answer is the error state
/// and a retry the reader chooses.
final marketProvider = FutureProvider.autoDispose<MarketSnapshot>((ref) {
  final cdn = ref.watch(cdnClientProvider);
  final cache = ref.watch(marketCacheProvider);
  return cacheFirst(
    read: cache.read,
    write: cache.write,
    ttl: MarketCache.ttl,
    fetch: () => cdn.fetchJson(marketPath),
    parse: MarketSnapshot.fromJson,
    now: ref.watch(clockProvider)().toUtc(),
  );
}, retry: neverRetry);
