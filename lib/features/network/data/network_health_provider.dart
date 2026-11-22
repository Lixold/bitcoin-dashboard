import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/http/cache_first.dart';
import '../../../core/http/retry.dart';
import '../../../core/http/cdn_client.dart';
import '../../../core/time/clock.dart';
import '../domain/network_health_snapshot.dart';
import 'network_health_cache.dart';

/// Path of the document under [CdnClient.host].
const String networkHealthPath = 'data/network-health.json';

/// The document both statements of the network section read: the
/// full-node count and the mining-pool shares.
///
/// One provider, because it is one document and one fetch. That is also
/// why the age hint, the error and the loading state are rendered once
/// for the section rather than once per statement.
///
/// Reads `network-health.json` through [CdnClient], cached on device by
/// [NetworkHealthCache]. Three outcomes, in order of preference:
///
///  1. a cached copy younger than [NetworkHealthCache.ttl] — no request;
///  2. a fresh fetch, which replaces the cached copy;
///  3. the cached copy at any age, when the fetch fails.
///
/// Only when there is no readable cached copy does a failed fetch surface
/// as an error. That ordering is what makes staleness a state of the
/// screen rather than an outage: the reader keeps the last known shares
/// and is told how old they are.
///
/// The provider does not decide whether the payload is stale — the screen
/// asks [NetworkHealthSnapshot.isStaleAt] at build time, so a screen left
/// open crosses the threshold when the clock does, not when the fetch
/// happened.
///
/// Retry policy: none.
///
/// Riverpod 3 retries a failed provider by default — ten attempts with
/// exponential backoff, which holds this screen in its loading state for
/// roughly 38 seconds and spends eleven requests on a document that
/// changes once a day. Both are wrong here. The resilience this data
/// needs is the cached copy below, not a burst of retries: if the CDN
/// cannot be reached and nothing is cached, the honest answer is the
/// error state and a retry the reader chooses.
///
/// It follows the same rule as `price_live_provider.dart`: this app
/// states its retry cadence rather than inheriting one.
final networkHealthProvider = FutureProvider.autoDispose<NetworkHealthSnapshot>(
  (ref) {
    final cdn = ref.watch(cdnClientProvider);
    final cache = ref.watch(networkHealthCacheProvider);
    return cacheFirst(
      read: cache.read,
      write: cache.write,
      ttl: NetworkHealthCache.ttl,
      fetch: () => cdn.fetchJson(networkHealthPath),
      parse: NetworkHealthSnapshot.fromJson,
      now: ref.watch(clockProvider)().toUtc(),
    );
  },
  retry: neverRetry,
);
