import 'package:bitcoin_dashboard/core/http/cdn_client.dart';
import 'package:bitcoin_dashboard/core/time/clock.dart';
import 'package:bitcoin_dashboard/features/news/data/news_cache.dart';
import 'package:bitcoin_dashboard/features/news/data/news_provider.dart';
import 'package:bitcoin_dashboard/features/news/domain/news_feed.dart';
import 'package:bitcoin_dashboard/features/news/domain/news_language.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fixtures.dart';

final DateTime _start = DateTime.utc(2026, 12, 7, 21, 20);

/// Stands in for the CDN: answers each path from [payloads], or throws
/// [failure], and records what it was asked.
class _FakeCdn implements CdnClient {
  _FakeCdn({this.payloads = const {}, this.failure});

  final Map<String, Map<String, dynamic>> payloads;
  Object? failure;
  final List<String> paths = [];

  @override
  Future<Map<String, dynamic>> fetchJson(String path) async {
    paths.add(path);
    if (failure != null) throw failure!;
    return payloads[path]!;
  }
}

/// In-memory stand-in for the Hive-backed cache, keyed by language.
class _FakeCache implements NewsCache {
  final Map<NewsLanguage, CachedPayload> stored = {};

  @override
  Future<CachedPayload?> read(NewsLanguage language) async => stored[language];

  @override
  Future<void> write(
    NewsLanguage language,
    Map<String, dynamic> payload,
    DateTime now,
  ) async {
    stored[language] = CachedPayload(cachedAt: now, payload: payload);
  }
}

/// Renders the provider's state for one language as one line of text.
class _Probe extends ConsumerWidget {
  const _Probe(this.language);

  final NewsLanguage language;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref
        .watch(newsProvider(language))
        .when(
          loading: () => 'loading',
          error: (_, _) => 'error',
          data: (r) =>
              'data ${r.feed.items.length}'
              '${r.isFallback ? ' fallback' : ''}',
        );
    return Text(text, textDirection: TextDirection.ltr);
  }
}

/// The wall clock the provider reads; a test moves it with the timers.
DateTime _clock = _start;

Future<void> _pump(
  WidgetTester tester, {
  required _FakeCdn cdn,
  required _FakeCache cache,
  NewsLanguage language = NewsLanguage.en,
  bool onScreen = true,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [
      cdnClientProvider.overrideWithValue(cdn),
      newsCacheProvider.overrideWithValue(cache),
      clockProvider.overrideWithValue(() => _clock),
    ],
    child: TickerMode(enabled: onScreen, child: _Probe(language)),
  ),
);

/// Moves the provider's clock and the test's fake time on together.
Future<void> _advance(WidgetTester tester, Duration by) async {
  _clock = _clock.add(by);
  await tester.pump(by);
  await tester.pump();
}

Map<String, Map<String, dynamic>> get _both => {
  NewsLanguage.en.path: loadJsonFixture('news-en.json'),
  NewsLanguage.de.path: loadJsonFixture('news-de.json'),
};

void main() {
  setUp(() => _clock = _start);

  test('refreshes on the producers\' fifteen minutes, decision 6', () {
    expect(newsRefreshInterval, const Duration(minutes: 15));
    expect(NewsCache.ttl, const Duration(minutes: 15));
  });

  testWidgets('fetches the file of its language and caches it', (tester) async {
    final cdn = _FakeCdn(payloads: _both);
    final cache = _FakeCache();

    await _pump(tester, cdn: cdn, cache: cache, language: NewsLanguage.de);
    expect(find.text('loading'), findsOneWidget);
    await tester.pump();

    expect(find.text('data 8'), findsOneWidget);
    expect(cdn.paths, ['data/news-de.json']);
    expect(cache.stored.keys, [NewsLanguage.de]);
  });

  testWidgets('serves a copy inside its TTL without a request', (tester) async {
    final cdn = _FakeCdn(payloads: _both);
    final cache = _FakeCache()
      ..stored[NewsLanguage.en] = CachedPayload(
        cachedAt: _start.subtract(const Duration(minutes: 5)),
        payload: loadJsonFixture('news-en.json'),
      );

    await _pump(tester, cdn: cdn, cache: cache);
    await tester.pump();

    expect(find.text('data 29'), findsOneWidget);
    expect(cdn.paths, isEmpty);
  });

  testWidgets('a failed fetch falls back to the cached list and says so', (
    tester,
  ) async {
    final cdn = _FakeCdn(failure: Exception('offline'));
    final cache = _FakeCache()
      ..stored[NewsLanguage.en] = CachedPayload(
        cachedAt: _start.subtract(const Duration(minutes: 20)),
        payload: loadJsonFixture('news-en.json'),
      );

    await _pump(tester, cdn: cdn, cache: cache);
    await tester.pump();

    expect(find.text('data 29 fallback'), findsOneWidget);
    expect(cdn.paths, hasLength(1));
  });

  testWidgets('an unreadable fresh payload falls back as well', (tester) async {
    final cdn = _FakeCdn(
      payloads: {
        NewsLanguage.en.path: {'news': <Object>[]},
      },
    );
    final cache = _FakeCache()
      ..stored[NewsLanguage.en] = CachedPayload(
        cachedAt: _start.subtract(const Duration(hours: 2)),
        payload: loadJsonFixture('news-en.json'),
      );

    await _pump(tester, cdn: cdn, cache: cache);
    await tester.pump();

    expect(find.text('data 29 fallback'), findsOneWidget);
    // The unreadable document did not replace the readable one.
    expect(
      cache.stored[NewsLanguage.en]!.cachedAt,
      _start.subtract(const Duration(hours: 2)),
    );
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

  testWidgets('reads again every fifteen minutes while on screen', (
    tester,
  ) async {
    final cdn = _FakeCdn(payloads: _both);

    await _pump(tester, cdn: cdn, cache: _FakeCache());
    await tester.pump();
    expect(cdn.paths, hasLength(1));

    await _advance(tester, const Duration(minutes: 14));
    expect(cdn.paths, hasLength(1));

    await _advance(tester, const Duration(minutes: 1));
    expect(cdn.paths, hasLength(2));
    expect(find.text('data 29'), findsOneWidget);
  });

  testWidgets('holds the refresh while off screen and runs it once back', (
    tester,
  ) async {
    final cdn = _FakeCdn(payloads: _both);
    final cache = _FakeCache();

    await _pump(tester, cdn: cdn, cache: cache);
    await tester.pump();
    expect(cdn.paths, hasLength(1));

    await _pump(tester, cdn: cdn, cache: cache, onScreen: false);
    await _advance(tester, const Duration(minutes: 45));
    expect(cdn.paths, hasLength(1));

    await _pump(tester, cdn: cdn, cache: cache);
    await tester.pump();
    await tester.pump();
    expect(cdn.paths, hasLength(2));
  });

  group('NewsReading.isStaleAt, decision 7 of #33', () {
    final feed = NewsFeed.fromJson(loadJsonFixture('news-en.json'));
    final young = feed.fetchedAt.add(const Duration(minutes: 20));
    final old = feed.fetchedAt.add(const Duration(minutes: 46));

    test('a fresh reading is stale only once the producer is', () {
      final reading = NewsReading(feed: feed, isFallback: false);
      expect(reading.isStaleAt(young), isFalse);
      expect(reading.isStaleAt(old), isTrue);
    });

    test('a fallback is stale even while the producer is current', () {
      final reading = NewsReading(feed: feed, isFallback: true);
      expect(reading.isStaleAt(young), isTrue);
    });
  });
}
