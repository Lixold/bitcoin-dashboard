import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/http/cache_first.dart';
import '../../../core/http/retry.dart';
import '../../../core/time/clock.dart';
import '../domain/sentiment_index.dart';
import 'sentiment_api.dart';
import 'sentiment_cache.dart';

/// The Fear & Greed window behind the sentiment statement.
///
/// Reads the alternative.me endpoint through [SentimentApi], cached on
/// device by [SentimentCache]. Three outcomes, in order of preference:
///
///  1. a cached copy younger than [SentimentCache.ttl] — no request;
///  2. a fresh fetch, which replaces the cached copy;
///  3. the cached copy at any age, when the fetch fails.
///
/// Only when there is no readable cached copy does a failed fetch surface
/// as an error. A value published once a day is worth showing the day
/// after: it carries its own date, so the screen states which day it is
/// reading without needing an age hint on top.
///
/// Retry policy: none.
///
/// Riverpod 3 retries a failed provider by default — ten attempts with
/// exponential backoff, which holds this screen in its loading state for
/// roughly 38 seconds and spends eleven requests on a document that
/// changes once a day. The resilience this data needs is the cached copy
/// above, not a burst of retries: with nothing cached and the source
/// unreachable, the honest answer is the error state and a retry the
/// reader chooses. CLAUDE.md §2 asks every provider to state its cadence
/// or decline one; this one declines.
final sentimentProvider = FutureProvider.autoDispose<SentimentIndex>((ref) {
  final api = ref.watch(sentimentApiProvider);
  final cache = ref.watch(sentimentCacheProvider);
  // Only what parsed is cached: `metadata.error` arrives with HTTP 200,
  // so storing the body before reading it would keep a failure on the
  // device and serve it back for the next hour.
  return cacheFirst(
    read: cache.read,
    write: cache.write,
    ttl: SentimentCache.ttl,
    fetch: api.fetchIndex,
    parse: SentimentIndex.fromJson,
    now: ref.watch(clockProvider)().toUtc(),
  );
}, retry: neverRetry);
