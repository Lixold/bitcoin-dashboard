import 'package:bitcoin_dashboard/core/http/cdn_client.dart';
import 'package:bitcoin_dashboard/core/time/clock.dart';
import 'package:bitcoin_dashboard/features/market/data/average_cache.dart';
import 'package:bitcoin_dashboard/features/market/data/average_provider.dart';
import 'package:bitcoin_dashboard/features/price/data/history_cache.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_history.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_range.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fixtures.dart';
import '../../../support/polling.dart';
import '../../../support/test_hive.dart';

/// The captured file's own `fetchedAt` plus a little: the moment the tests
/// start from.
final DateTime _start = DateTime.utc(2026, 12, 9, 8);

/// Stands in for the CDN: answers `history-ALL.json`, or throws [failure],
/// and records what it was asked.
class _FakeCdn implements CdnClient {
  _FakeCdn({this.payload, this.failure});

  final Map<String, dynamic>? payload;
  Object? failure;
  final List<String> paths = [];

  @override
  Future<Map<String, dynamic>> fetchJson(String path) async {
    paths.add(path);
    if (failure != null) throw failure!;
    return payload!;
  }
}

/// In-memory stand-in for the Hive-backed cache.
class _FakeCache implements AverageCache {
  CachedPayload? stored;

  @override
  Future<CachedPayload?> read() async => stored;

  @override
  Future<void> write(Map<String, dynamic> payload, DateTime now) async {
    stored = CachedPayload(cachedAt: now, payload: payload);
  }
}

/// Renders the provider's state as one line of text.
class _Probe extends ConsumerWidget {
  const _Probe();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref
        .watch(longTermAverageProvider)
        .when(
          loading: () => 'loading',
          error: (_, _) => 'error',
          data: (r) =>
              'data ${r.history.points.length}'
              '${r.isFallback ? ' fallback' : ''}',
        );
    return Text(text, textDirection: TextDirection.ltr);
  }
}

DateTime _clock = _start;

Future<void> _pump(
  WidgetTester tester, {
  required _FakeCdn cdn,
  required _FakeCache cache,
  bool onScreen = true,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [
      cdnClientProvider.overrideWithValue(cdn),
      averageCacheProvider.overrideWithValue(cache),
      clockProvider.overrideWithValue(() => _clock),
    ],
    child: TickerMode(enabled: onScreen, child: const _Probe()),
  ),
);

Future<void> _advance(WidgetTester tester, Duration by) async {
  _clock = _clock.add(by);
  await tester.pump(by);
  await tester.pump();
}

Map<String, dynamic> get _all => loadJsonFixture('history-ALL.json');

void main() {
  setUp(() => _clock = _start);

  test('reuses its copy for six hours, decision 5 of #35', () {
    expect(AverageCache.ttl, const Duration(hours: 6));
  });

  group('the cache entry', () {
    setUpTestHive();

    test('is the one the price screen\'s ALL range already keeps', () async {
      // One document, one entry in the shared box: what this cache writes
      // is what the chart reads, and the other way round.
      const cache = AverageCache();
      const chart = HistoryCache();
      await cache.write(_all, _start);
      final seenByChart = await chart.read(PriceRange.all);
      expect(seenByChart, isNotNull);
      expect(seenByChart!.cachedAt, _start);

      final later = _start.add(const Duration(hours: 1));
      await chart.write(PriceRange.all, _all, later);
      expect((await cache.read())!.cachedAt, later);
    });
  });

  testWidgets('fetches history-ALL.json and caches it', (tester) async {
    final cdn = _FakeCdn(payload: _all);
    final cache = _FakeCache();

    await _pump(tester, cdn: cdn, cache: cache);
    expect(find.text('loading'), findsOneWidget);
    await tester.pump();

    expect(find.text('data 856'), findsOneWidget);
    expect(cdn.paths, ['data/history-ALL.json']);
    expect(cache.stored, isNotNull);
  });

  testWidgets('serves a copy inside its TTL without a request', (tester) async {
    final cdn = _FakeCdn(payload: _all);
    final cache = _FakeCache()
      ..stored = CachedPayload(
        cachedAt: _start.subtract(const Duration(hours: 5)),
        payload: _all,
      );

    await _pump(tester, cdn: cdn, cache: cache);
    await tester.pump();

    expect(find.text('data 856'), findsOneWidget);
    expect(cdn.paths, isEmpty);
  });

  testWidgets('asks again once the copy is past its TTL', (tester) async {
    final cdn = _FakeCdn(payload: _all);
    final cache = _FakeCache()
      ..stored = CachedPayload(
        cachedAt: _start.subtract(const Duration(hours: 6, minutes: 1)),
        payload: _all,
      );

    await _pump(tester, cdn: cdn, cache: cache);
    await tester.pump();

    expect(find.text('data 856'), findsOneWidget);
    expect(cdn.paths, hasLength(1));
  });

  testWidgets('a failed fetch falls back to the cached copy and says so', (
    tester,
  ) async {
    final cdn = _FakeCdn(failure: Exception('offline'));
    final cache = _FakeCache()
      ..stored = CachedPayload(
        cachedAt: _start.subtract(const Duration(hours: 7)),
        payload: _all,
      );

    await _pump(tester, cdn: cdn, cache: cache);
    await tester.pump();

    expect(find.text('data 856 fallback'), findsOneWidget);
  });

  testWidgets('with nothing cached, a failed fetch is the error state', (
    tester,
  ) async {
    final cdn = _FakeCdn(failure: Exception('offline'));

    await _pump(tester, cdn: cdn, cache: _FakeCache());
    await tester.pump();

    expect(find.text('error'), findsOneWidget);
    // No retries: one request, then the error (CLAUDE.md §2).
    expect(cdn.paths, hasLength(1));
  });

  testWidgets('reads again after six hours while on screen', (tester) async {
    final cdn = _FakeCdn(payload: _all);

    await _pump(tester, cdn: cdn, cache: _FakeCache());
    await tester.pump();
    expect(cdn.paths, hasLength(1));

    await _advance(tester, const Duration(hours: 5, minutes: 59));
    expect(cdn.paths, hasLength(1));

    await _advance(tester, const Duration(minutes: 1));
    expect(cdn.paths, hasLength(2));
  });

  testWidgets('reads again when the app resumes after the TTL', (tester) async {
    final cdn = _FakeCdn(payload: _all);
    final cache = _FakeCache();

    await _pump(tester, cdn: cdn, cache: cache);
    await tester.pump();
    expect(cdn.paths, hasLength(1));

    reportLifecycle(tester, AppLifecycleState.paused);
    await _advance(tester, const Duration(hours: 9));
    expect(cdn.paths, hasLength(1), reason: 'nobody can see the figure');

    reportLifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(cdn.paths, hasLength(2));
  });

  testWidgets('a resume inside the TTL asks nothing', (tester) async {
    final cdn = _FakeCdn(payload: _all);

    await _pump(tester, cdn: cdn, cache: _FakeCache());
    await tester.pump();

    reportLifecycle(tester, AppLifecycleState.paused);
    await _advance(tester, const Duration(hours: 2));
    reportLifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();

    expect(cdn.paths, hasLength(1));
  });

  group('AverageReading.isStaleAt, decision 6 of #35', () {
    final history = PriceHistory.fromJson(_all);
    // fetchedAt is 2026-12-08 21:29:37 UTC.
    final young = history.fetchedAt.add(const Duration(hours: 47));
    final old = history.fetchedAt.add(const Duration(hours: 48, minutes: 1));

    test('a fresh reading is stale only past 48 hours', () {
      final reading = AverageReading(history: history, isFallback: false);
      expect(reading.isStaleAt(young), isFalse);
      expect(reading.isStaleAt(old), isTrue);
    });

    test('a fallback is stale even while the producer is current', () {
      final reading = AverageReading(history: history, isFallback: true);
      expect(reading.isStaleAt(young), isTrue);
    });

    test('carries the reading, or none for a short series', () {
      expect(
        AverageReading(history: history, isFallback: false).average,
        isNotNull,
      );
      final short = PriceHistory(
        fetchedAt: history.fetchedAt,
        points: history.points.sublist(0, 199),
      );
      expect(AverageReading(history: short, isFallback: false).average, isNull);
    });
  });
}
