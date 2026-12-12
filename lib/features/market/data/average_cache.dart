import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/history/price_range.dart';
import '../../../core/http/payload_cache.dart';

export '../../../core/http/payload_cache.dart' show CachedPayload;

/// The on-device copy of `history-ALL.json` the 200-week statement reads.
///
/// Storage, envelope and failure behaviour are [PayloadCache]'s. What stays
/// here is this reader's TTL.
///
/// **One document, one entry.** The price screen's `ALL` range caches the
/// same file under [PriceRange.cacheKey], in the box every cached payload
/// shares, and this cache reads and writes that entry rather than a second
/// copy of it: whichever reader fetched last, the other reuses. Each holds
/// the entry to its own TTL — that is the only thing that differs. No new
/// box (decision 5 of #35).
class AverageCache {
  const AverageCache();

  /// How long a stored copy is reused before the CDN is asked again: six
  /// hours, decision 5 of #35.
  ///
  /// The document is rewritten once a day, and the figure it backs moves
  /// by a fraction of a percent between two rewrites. It is also the
  /// interval at which the statement reads the document again while the
  /// Market section is on screen.
  static const Duration ttl = Duration(hours: 6);

  static final PayloadCache _cache = PayloadCache(
    key: PriceRange.all.cacheKey,
    ttl: ttl,
  );

  Future<CachedPayload?> read() => _cache.read();

  Future<void> write(Map<String, dynamic> payload, DateTime now) =>
      _cache.write(payload, now);
}

final averageCacheProvider = Provider<AverageCache>((ref) {
  return const AverageCache();
});
