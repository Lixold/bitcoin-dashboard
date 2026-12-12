import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/http/payload_cache.dart';
import '../../../core/history/price_range.dart';

export '../../../core/http/payload_cache.dart' show CachedPayload;

/// On-device copies of the six `history-{range}.json` documents.
///
/// Storage, envelope and failure behaviour are [PayloadCache]'s. What stays
/// here are the numbers belonging to these documents — and, unlike
/// `MarketCache`, the fact that there are six of them.
///
/// **Six entries, one cache object, no new construct.** Each range gets
/// its own key in the box every cached payload already shares, so
/// switching to `1W` and back to `1M` costs no second request and no
/// second box to open and migrate. The six are told apart by
/// [PriceRange.cacheKey].
class HistoryCache {
  const HistoryCache();

  /// Hive box for cached payloads — [PayloadCache.boxName], restated so
  /// a caller that knows this cache does not have to know what it is
  /// built on.
  static const String boxName = PayloadCache.boxName;

  /// How long a stored copy is reused before the CDN is asked again.
  ///
  /// Fifteen minutes for every range, which is `market.json`'s number
  /// because it is the same producer on the same run: `cron-history`
  /// writes all five fast history documents and the market snapshot
  /// together.
  ///
  /// `ALL` takes the same number although its file changes once a day.
  /// It is rewritten at no fixed hour — when its `fetchedAt` turns a day
  /// old, inside one of those runs — so a longer TTL would hold yesterday's
  /// copy for hours after today's was published, to save one 18 kB request
  /// a quarter of an hour.
  /// A longer TTL for the long ranges would look thrifty and would show
  /// `1Y` as current while a newer copy of it sat on the CDN — the
  /// document is rewritten every quarter of an hour whatever span it
  /// covers.
  ///
  /// It is not the staleness threshold. That one asks whether the
  /// producer is still current and lives with the payload.
  ///
  /// The 200-week statement reads the same `history-ALL` entry through
  /// `AverageCache` with a TTL of its own (six hours, #35): one document,
  /// one entry, and each reader decides how old a copy it accepts.
  static const Duration ttl = Duration(minutes: 15);

  Future<CachedPayload?> read(PriceRange range) => _cacheFor(range).read();

  Future<void> write(
    PriceRange range,
    Map<String, dynamic> payload,
    DateTime now,
  ) => _cacheFor(range).write(payload, now);

  PayloadCache _cacheFor(PriceRange range) =>
      PayloadCache(key: range.cacheKey, ttl: ttl);
}

final historyCacheProvider = Provider<HistoryCache>((ref) {
  return const HistoryCache();
});
