import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/http/payload_cache.dart';
import '../domain/news_language.dart';

export '../../../core/http/payload_cache.dart' show CachedPayload;

/// On-device copies of the two `news-{lang}.json` documents.
///
/// Storage, envelope and failure behaviour are [PayloadCache]'s. Each
/// language gets its own entry ([NewsLanguage.cacheKey]) in the box every
/// cached payload already shares, so this slice adds no box and changes
/// nothing in the `PRIVACY.md` box list (decision 6 of #33).
class NewsCache {
  const NewsCache();

  /// Hive box for cached payloads — [PayloadCache.boxName], restated so
  /// a caller that knows this cache does not have to know what it is
  /// built on.
  static const String boxName = PayloadCache.boxName;

  /// How long a stored copy is reused before the CDN is asked again.
  ///
  /// Both news Workers write every fifteen minutes. It is not the
  /// staleness threshold, which is `newsStaleAge` and three times longer.
  static const Duration ttl = Duration(minutes: 15);

  Future<CachedPayload?> read(NewsLanguage language) =>
      _cacheFor(language).read();

  Future<void> write(
    NewsLanguage language,
    Map<String, dynamic> payload,
    DateTime now,
  ) => _cacheFor(language).write(payload, now);

  PayloadCache _cacheFor(NewsLanguage language) =>
      PayloadCache(key: language.cacheKey, ttl: ttl);
}

final newsCacheProvider = Provider<NewsCache>((ref) => const NewsCache());
