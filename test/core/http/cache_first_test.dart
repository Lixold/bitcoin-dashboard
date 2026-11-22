import 'package:bitcoin_dashboard/core/http/cache_first.dart';
import 'package:bitcoin_dashboard/core/http/payload_cache.dart';
import 'package:flutter_test/flutter_test.dart';

/// The moment every age in this file is measured from.
final DateTime _now = DateTime.utc(2026, 11, 22, 12);

const Duration _ttl = Duration(hours: 1);

/// A payload the current [_parse] reads.
const Map<String, dynamic> _readable = <String, dynamic>{'value': 7};

/// A payload an earlier version of the app wrote and the current [_parse]
/// no longer reads — the shape changed under it.
const Map<String, dynamic> _outdated = <String, dynamic>{'v': 7};

int _parse(Map<String, dynamic> payload) {
  final value = payload['value'];
  if (value is! int) throw const FormatException('value missing');
  return value;
}

/// In-memory cache and source, counting what the helper did to them.
class _Harness {
  _Harness({this.stored, this.payload, this.failure, this.writeFailure});

  CachedPayload? stored;
  final Map<String, dynamic>? payload;
  final Object? failure;
  final Object? writeFailure;
  int fetches = 0;
  int writes = 0;

  Future<int> run() => cacheFirst<int>(
    read: () async => stored,
    write: (payload, now) async {
      writes++;
      if (writeFailure != null) throw writeFailure!;
      stored = CachedPayload(cachedAt: now, payload: payload);
    },
    ttl: _ttl,
    fetch: () async {
      fetches++;
      if (failure != null) throw failure!;
      return payload!;
    },
    parse: _parse,
    now: _now,
  );
}

CachedPayload _cachedAgo(Duration age, Map<String, dynamic> payload) =>
    CachedPayload(cachedAt: _now.subtract(age), payload: payload);

void main() {
  test('a copy inside its TTL is served without a request', () async {
    final h = _Harness(
      stored: _cachedAgo(const Duration(minutes: 59), _readable),
    );

    expect(await h.run(), 7);
    expect(h.fetches, 0);
    expect(h.writes, 0);
  });

  test('a copy at exactly its TTL is fetched again', () async {
    final h = _Harness(
      stored: _cachedAgo(_ttl, const {'value': 1}),
      payload: _readable,
    );

    expect(await h.run(), 7);
    expect(h.fetches, 1);
    expect(h.writes, 1);
    expect(h.stored!.cachedAt, _now);
  });

  test('a failed fetch falls back to the copy at any age', () async {
    final h = _Harness(
      stored: _cachedAgo(const Duration(days: 4), _readable),
      failure: Exception('offline'),
    );

    expect(await h.run(), 7);
    expect(h.fetches, 1);
    expect(h.writes, 0);
  });

  test('with nothing cached a failed fetch surfaces its error', () async {
    final failure = Exception('offline');
    final h = _Harness(failure: failure);

    await expectLater(h.run(), throwsA(same(failure)));
  });

  test('a fetched payload that does not parse is not cached', () async {
    final h = _Harness(payload: _outdated);

    await expectLater(h.run(), throwsA(isA<FormatException>()));
    expect(h.writes, 0);
    expect(h.stored, isNull);
  });

  test(
    'a fetched payload that does not parse falls back to the copy',
    () async {
      final h = _Harness(
        stored: _cachedAgo(const Duration(days: 1), _readable),
        payload: _outdated,
      );

      expect(await h.run(), 7);
      expect(h.writes, 0);
      expect(h.stored!.payload, _readable);
    },
  );

  test('a failed write falls back to the copy', () async {
    final h = _Harness(
      stored: _cachedAgo(const Duration(days: 1), const {'value': 3}),
      payload: _readable,
      writeFailure: Exception('disk full'),
    );

    expect(await h.run(), 3);
  });

  test('a failed write with nothing cached surfaces its error', () async {
    final failure = Exception('disk full');
    final h = _Harness(payload: _readable, writeFailure: failure);

    await expectLater(h.run(), throwsA(same(failure)));
  });

  test('the surfaced error keeps the stack trace of the fetch', () async {
    StackTrace? thrownAt;
    Future<Map<String, dynamic>> fetch() async {
      try {
        throw Exception('offline');
      } on Object catch (_, stackTrace) {
        thrownAt = stackTrace;
        rethrow;
      }
    }

    StackTrace? surfaced;
    try {
      await cacheFirst<int>(
        read: () async => null,
        write: (_, _) async {},
        ttl: _ttl,
        fetch: fetch,
        parse: _parse,
        now: _now,
      );
    } on Object catch (_, stackTrace) {
      surfaced = stackTrace;
    }

    expect(surfaced.toString(), thrownAt.toString());
  });

  group('a cached copy that no longer parses', () {
    test('inside its TTL falls through to a fetch', () async {
      final h = _Harness(
        stored: _cachedAgo(const Duration(minutes: 5), _outdated),
        payload: _readable,
      );

      expect(await h.run(), 7);
      expect(h.fetches, 1);
      expect(h.writes, 1, reason: 'the readable copy replaces the old one');
      expect(h.stored!.payload, _readable);
    });

    test('is not the fallback: the fetch error surfaces', () async {
      final failure = Exception('offline');
      final h = _Harness(
        stored: _cachedAgo(const Duration(minutes: 5), _outdated),
        failure: failure,
      );

      await expectLater(h.run(), throwsA(same(failure)));
      expect(h.fetches, 1);
    });

    test('past its TTL is not the fallback either', () async {
      final failure = Exception('offline');
      final h = _Harness(
        stored: _cachedAgo(const Duration(days: 2), _outdated),
        failure: failure,
      );

      await expectLater(h.run(), throwsA(same(failure)));
    });
  });
}
