import 'payload_cache.dart';

/// Serves one cached document cache-first, the way every cached provider
/// of the app does.
///
/// Three outcomes, in order of preference:
///
///  1. a cached copy younger than [ttl] — no request;
///  2. a fresh fetch, which replaces the cached copy;
///  3. the cached copy at any age, when the fetch fails.
///
/// Only when there is no usable cached copy does a failed fetch surface as
/// an error. That ordering is what makes staleness a state of the screen
/// rather than an outage: the reader keeps the last published figures and
/// is told how old they are.
///
/// **Only what parsed is cached.** [parse] runs on the fetched payload
/// before [write] does, so a document the app cannot read is never stored
/// to be served back for the length of its TTL.
///
/// **A cached copy that no longer parses counts as absent.** An app update
/// can change what [parse] accepts while the device still holds a copy
/// written by the previous version. Inside its TTL such a copy falls
/// through to a fetch rather than raising; on a failed fetch it is not
/// offered as the fallback, and the fetch's own error is what surfaces —
/// it says why there is nothing to show, the parse error of an old copy
/// does not.
///
/// The arguments are the cache's two operations rather than the cache
/// object, because the per-document caches do not share one signature —
/// the history cache is keyed by range — and [now] is passed in rather
/// than read here, so the provider keeps reading its clock through
/// `clockProvider` and tests keep freezing it there.
Future<T> cacheFirst<T>({
  required Future<CachedPayload?> Function() read,
  required Future<void> Function(Map<String, dynamic> payload, DateTime now)
  write,
  required Duration ttl,
  required Future<Map<String, dynamic>> Function() fetch,
  required T Function(Map<String, dynamic> payload) parse,
  required DateTime now,
}) async {
  var cached = await read();

  if (cached != null && now.difference(cached.cachedAt) < ttl) {
    try {
      return parse(cached.payload);
    } on Object {
      // Written by an earlier version of the app, or not readable for any
      // other reason: treat it as absent and ask the source.
      cached = null;
    }
  }

  try {
    final payload = await fetch();
    final value = parse(payload);
    await write(payload, now);
    return value;
  } on Object catch (error, stackTrace) {
    if (cached != null) {
      try {
        return parse(cached.payload);
      } on Object {
        // Fall through to the fetch's error: it is the one that explains
        // why the screen has nothing to show.
      }
    }
    Error.throwWithStackTrace(error, stackTrace);
  }
}
