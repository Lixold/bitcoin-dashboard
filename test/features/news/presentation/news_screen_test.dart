import 'dart:async';

import 'package:bitcoin_dashboard/core/links/url_opener.dart';
import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/news/data/news_provider.dart';
import 'package:bitcoin_dashboard/features/news/domain/news_feed.dart';
import 'package:bitcoin_dashboard/features/news/domain/news_language.dart';
import 'package:bitcoin_dashboard/features/news/presentation/news_row.dart';
import 'package:bitcoin_dashboard/features/news/presentation/news_screen.dart';
import 'package:bitcoin_dashboard/features/news/presentation/news_section_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';

final NewsFeed _en = NewsFeed.fromJson(loadJsonFixture('news-en.json'));
final NewsFeed _de = NewsFeed.fromJson(loadJsonFixture('news-de.json'));

/// Five minutes after the EN capture was written: inside the 45-minute
/// threshold, on whatever day the suite runs.
final DateTime _now = _en.fetchedAt.add(const Duration(minutes: 5));

/// Overrides the family with one reading per language, and records which
/// languages the screen asked for.
Override _readings(
  Map<NewsLanguage, FutureOr<NewsReading> Function()> byLanguage, {
  List<NewsLanguage>? asked,
}) => newsProvider.overrideWith((ref, language) {
  asked?.add(language);
  return byLanguage[language]!();
});

NewsReading _reading(NewsFeed feed, {bool isFallback = false}) =>
    NewsReading(feed: feed, isFallback: isFallback);

Future<void> _pumpData(
  WidgetTester tester,
  NewsReading reading, {
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.dark,
  List<Override> extra = const [],
  List<NewsLanguage>? asked,
  Size view = TestView.tallPhone,
}) async {
  useView(tester, view);
  await pumpApp(
    tester,
    child: const NewsScreen(),
    locale: locale,
    brightness: brightness,
    now: _now,
    overrides: [
      _readings({
        NewsLanguage.en: () async => reading,
        NewsLanguage.de: () async => reading,
      }, asked: asked),
      ...extra,
    ],
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('loading: shimmer rows, nothing else', (tester) async {
    useView(tester, TestView.tallPhone);
    await pumpApp(
      tester,
      child: const NewsScreen(),
      overrides: [
        _readings({NewsLanguage.en: () => Completer<NewsReading>().future}),
      ],
    );
    await tester.pump();

    expect(find.byType(NewsLoading), findsOneWidget);
    expect(find.byType(NewsRow), findsNothing);
    expect(find.bySemanticsLabel('Loading headlines…'), findsOneWidget);
  });

  testWidgets('error: says what failed and retries on request', (tester) async {
    var calls = 0;
    useView(tester, TestView.tallPhone);
    await pumpApp(
      tester,
      child: const NewsScreen(),
      overrides: [
        _readings({
          NewsLanguage.en: () {
            calls++;
            throw Exception('offline');
          },
        }),
      ],
    );
    await tester.pumpAndSettle();

    expect(find.byType(NewsError), findsOneWidget);
    expect(find.text('Headlines could not be loaded'), findsOneWidget);
    expect(
      find.text(
        'The news list is unreachable right now. '
        'Price, market and network are not affected.',
      ),
      findsOneWidget,
    );
    expect(calls, 1);

    await tester.tap(find.text('RETRY'));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('empty: a valid list with no items is not an error', (
    tester,
  ) async {
    await _pumpData(
      tester,
      _reading(NewsFeed(fetchedAt: _en.fetchedAt, items: const [])),
    );

    expect(find.byType(NewsEmpty), findsOneWidget);
    expect(find.text('No current Bitcoin headlines'), findsOneWidget);
    expect(find.byType(NewsError), findsNothing);
    expect(find.byType(NewsStaleNotice), findsNothing);
  });

  testWidgets('data: every item is a row, newest first, no notice', (
    tester,
  ) async {
    await _pumpData(tester, _reading(_en));

    expect(find.text('LATEST BITCOIN HEADLINES'), findsOneWidget);
    expect(find.byType(NewsStaleNotice), findsNothing);

    final list = find.byType(Scrollable).first;
    for (final item in _en.items) {
      await tester.scrollUntilVisible(
        find.byKey(ValueKey(item.id)),
        300,
        scrollable: list,
      );
    }
    final rows = tester.widgetList<NewsRow>(
      find.byType(NewsRow, skipOffstage: false),
    );
    expect(rows.map((r) => r.item.id), _en.items.map((i) => i.id));
  });

  testWidgets('a row shows source, age, tone and title', (tester) async {
    await _pumpData(tester, _reading(_en));

    final first = _en.items.first;
    final row = find.byKey(ValueKey(first.id));
    // 21:10:16 published, 21:20:32 now.
    expect(
      find.descendant(
        of: row,
        matching: find.text('BITCOIN MAGAZINE · 10 MIN AGO'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('POSITIVE')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text(first.title)),
      findsOne,
    );

    final badge = tester.widget<StatusBadge>(
      find.descendant(of: row, matching: find.byType(StatusBadge)),
    );
    expect(badge.tone, StatementTone.positive);
  });

  testWidgets('the title ends after three lines', (tester) async {
    await _pumpData(tester, _reading(_en));

    final title = tester.widget<Text>(find.text(_en.items.first.title));
    expect(title.maxLines, NewsRow.titleMaxLines);
    expect(NewsRow.titleMaxLines, 3);
    expect(title.overflow, TextOverflow.ellipsis);
  });

  testWidgets('tapping a row opens its article', (tester) async {
    final opened = <Uri>[];
    await _pumpData(
      tester,
      _reading(_en),
      extra: [urlOpenerProvider.overrideWithValue(opened.add)],
    );

    await tester.tap(find.byKey(ValueKey(_en.items[1].id)));
    expect(opened, [_en.items[1].url]);
  });

  testWidgets('a row is one link named after its headline, and opens', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final opened = <Uri>[];
    await _pumpData(
      tester,
      _reading(_en),
      extra: [urlOpenerProvider.overrideWithValue(opened.add)],
    );

    final first = _en.items.first;
    final link = find.bySemanticsLabel(
      '${first.title}. Bitcoin Magazine, 10 min ago, Positive. '
      'Opens in browser.',
    );
    expect(link, findsOneWidget);

    final data = tester.getSemantics(link).getSemanticsData();
    expect(data.flagsCollection.isLink, isTrue);
    expect(data.hasAction(SemanticsAction.tap), isTrue);

    tester.semantics.tap(
      find.semantics.byLabel(RegExp('^${RegExp.escape(first.title)}')),
    );
    expect(opened, [first.url]);
    handle.dispose();
  });

  group('stale, decision 7', () {
    testWidgets('a fallback says how old the list is', (tester) async {
      await _pumpData(tester, _reading(_en, isFallback: true));

      expect(
        find.text('This list is 5 min old and may be missing newer headlines.'),
        findsOneWidget,
      );
      // The list stays.
      expect(find.byType(NewsRow), findsWidgets);
    });

    testWidgets('a producer silent past 45 minutes says so too', (
      tester,
    ) async {
      final old = NewsFeed(
        fetchedAt: _now.subtract(const Duration(hours: 3, minutes: 2)),
        items: _en.items,
      );
      await _pumpData(tester, _reading(old));

      expect(
        find.text('This list is 3 h old and may be missing newer headlines.'),
        findsOneWidget,
      );
    });

    testWidgets('at exactly 45 minutes it is not yet stale', (tester) async {
      final edge = NewsFeed(
        fetchedAt: _now.subtract(newsStaleAge),
        items: _en.items,
      );
      await _pumpData(tester, _reading(edge));

      expect(find.byType(NewsStaleNotice), findsNothing);
    });
  });

  group('language, decision 1', () {
    testWidgets('German reads the German list, in German', (tester) async {
      final asked = <NewsLanguage>[];
      await _pumpData(
        tester,
        _reading(_de, isFallback: true),
        locale: const Locale('de'),
        asked: asked,
      );

      expect(asked, [NewsLanguage.de]);
      expect(find.text('AKTUELLE BITCOIN-SCHLAGZEILEN'), findsOneWidget);
      expect(find.textContaining('Diese Liste ist'), findsOneWidget);
      expect(find.text(_de.items.first.title), findsOneWidget);
      expect(find.text('NEGATIV'), findsWidgets);
    });

    testWidgets('English reads the English list', (tester) async {
      final asked = <NewsLanguage>[];
      await _pumpData(tester, _reading(_en), asked: asked);
      expect(asked, [NewsLanguage.en]);
    });
  });

  testWidgets('renders in the light theme', (tester) async {
    await _pumpData(tester, _reading(_en), brightness: Brightness.light);
    expect(find.byType(NewsRow), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a desktop window keeps the list at reading width', (
    tester,
  ) async {
    await _pumpData(tester, _reading(_en), view: TestView.tallDesktop);

    final width = tester.getSize(find.byType(NewsRow).first).width;
    expect(width, lessThanOrEqualTo(NewsScreen.listMaxWidth));
  });
}
