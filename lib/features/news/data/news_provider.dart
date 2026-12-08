import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/http/cache_first.dart';
import '../../../core/http/cdn_client.dart';
import '../../../core/http/retry.dart';
import '../../../core/lifecycle/poll_gate.dart';
import '../../../core/time/clock.dart';
import '../domain/news_feed.dart';
import '../domain/news_language.dart';
import 'news_cache.dart';

/// How often the list is read again while the News section is on screen:
/// the producers' own fifteen minutes (decision 6 of #33).
const Duration newsRefreshInterval = Duration(minutes: 15);

/// What the News section renders: the list, and whether it is shown
/// because the fetch that should have replaced it failed.
class NewsReading {
  const NewsReading({required this.feed, required this.isFallback});

  final NewsFeed feed;

  /// True when a fetch was made and failed, and [feed] is the cached copy
  /// served in its place. The screen then says how old the list is even
  /// if the producer's own timestamp is still inside [newsStaleAge].
  final bool isFallback;

  /// Whether the screen states the list's age at [now] — decision 7.
  bool isStaleAt(DateTime now) => isFallback || feed.isStaleAt(now);
}

/// The headlines in one language, cache-first, refreshed every
/// [newsRefreshInterval].
///
/// Reads `news-{lang}.json` through [CdnClient], cached on device by
/// [NewsCache], in the order every cached provider of the app uses (see
/// [cacheFirst]): a cached copy inside its TTL, else a fresh fetch, else
/// the cached copy at any age. Only with nothing usable cached does a
/// failed fetch surface as the error state.
///
/// **One family, two documents.** The language is the parameter; the
/// screen picks it from the app locale ([NewsLanguage.forLocale]), so
/// switching the app language switches the list.
///
/// **The refresh.** A timer armed before the read invalidates the provider
/// after [newsRefreshInterval]; while the section cannot be seen the
/// refresh waits in a [PollGate] and runs once when it is back, which is
/// also what makes the app read the list again when it resumes (#133).
/// While a refresh is in flight Riverpod keeps the previous list on
/// screen.
///
/// Retry policy: none. The cadence is [newsRefreshInterval] and nothing
/// else (ADR-0004). The resilience this data needs is the cached copy,
/// not a burst of retries; with nothing cached and the CDN unreachable the
/// honest answer is the error state and a retry the reader chooses.
final newsProvider = FutureProvider.autoDispose
    .family<NewsReading, NewsLanguage>((ref, language) async {
      final cdn = ref.watch(cdnClientProvider);
      final cache = ref.watch(newsCacheProvider);
      // Read before the timer is armed: the copy this read stores is
      // stamped with it, so the refresh fifteen minutes on always finds
      // that copy at or past its TTL and fetches.
      final now = ref.watch(clockProvider)().toUtc();
      final gate = PollGate(ref);
      final timer = Timer(
        newsRefreshInterval,
        () => gate.whenVisible(ref.invalidateSelf),
      );
      ref.onDispose(timer.cancel);

      // Whether the copy on screen is a fallback is not something
      // [cacheFirst] reports, so it is read off the two calls it makes: a
      // fetch that was attempted and never reached `write` failed (or
      // returned something unreadable), and what came back is the cache.
      var fetched = false;
      var stored = false;
      final feed = await cacheFirst(
        read: () => cache.read(language),
        write: (payload, now) async {
          await cache.write(language, payload, now);
          stored = true;
        },
        ttl: NewsCache.ttl,
        fetch: () {
          fetched = true;
          return cdn.fetchJson(language.path);
        },
        parse: NewsFeed.fromJson,
        now: now,
      );
      return NewsReading(feed: feed, isFallback: fetched && !stored);
    }, retry: neverRetry);
