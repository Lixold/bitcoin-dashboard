import 'package:bitcoin_dashboard/core/format/money_format.dart';
import 'package:bitcoin_dashboard/core/fx/fx_rates.dart';
import 'package:bitcoin_dashboard/core/market/market_provider.dart';
import 'package:bitcoin_dashboard/core/market/market_snapshot.dart';
import 'package:bitcoin_dashboard/core/widgets/brand_icon.dart';
import 'package:bitcoin_dashboard/core/widgets/progress_meter.dart';
import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/market/data/sentiment_provider.dart';
import 'package:bitcoin_dashboard/features/market/domain/sentiment_index.dart';
import 'package:bitcoin_dashboard/features/market/presentation/average_statement.dart';
import 'package:bitcoin_dashboard/features/market/presentation/dominance_statement.dart';
import 'package:bitcoin_dashboard/features/market/presentation/market_screen.dart';
import 'package:bitcoin_dashboard/features/market/presentation/sentiment_section_states.dart';
import 'package:bitcoin_dashboard/features/market/presentation/sentiment_sparkline.dart';
import 'package:bitcoin_dashboard/features/market/presentation/sentiment_statement.dart';
import 'package:bitcoin_dashboard/features/settings/data/money_display_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';

/// The window alternative.me served on 2026-09-13 — 61 today, mean 62.8,
/// range 31–74, greed since 20 August.
final SentimentIndex _live = SentimentIndex.fromJson(
  loadJsonFixture('sentiment-fng.json'),
);

/// A window ending on the fixture's last day, values oldest first.
SentimentIndex _window(List<int> values) {
  final last = DateTime.utc(2026, 9, 13);
  return SentimentIndex(
    points: [
      for (var i = 0; i < values.length; i++)
        SentimentPoint(
          at: last.subtract(Duration(days: values.length - 1 - i)),
          value: values[i],
        ),
    ],
  );
}

Future<void> _pumpMarket(
  WidgetTester tester,
  Override sentiment, {
  Size view = TestView.tallTablet,
  Locale locale = const Locale('en'),
  DateTime? now,
  List<Override> extra = const [],
}) async {
  useView(tester, view);
  await pumpApp(
    tester,
    child: const MarketScreen(),
    overrides: [sentiment, ...extra],
    locale: locale,
    now: now ?? DateTime.utc(2026, 9, 13, 18),
  );
}

/// The market payload the CDN served on 2026-09-09 at 18:30:59 UTC —
/// Bitcoin at 58.4 % of a market the payload values at 1.58 trillion
/// dollars.
MarketSnapshot _market() =>
    MarketSnapshot.fromJson(loadJsonFixture('market.json'));

/// Four minutes after the market capture: inside the 45-minute threshold.
final DateTime _marketFresh = DateTime.utc(2026, 9, 9, 18, 35);

/// Pumps the screen with the sentiment and the market payload resolved and
/// the 200-week average left loading, at [now].
Future<void> _pumpDominance(
  WidgetTester tester, {
  Override? market,
  DateTime? now,
  Locale locale = const Locale('en'),
  Size view = TestView.tallTablet,
  List<Override> extra = const [],
}) => _pumpMarket(
  tester,
  sentimentProvider.overrideWith(asyncData(_live)),
  view: view,
  locale: locale,
  now: now ?? _marketFresh,
  extra: [
    market ?? marketProvider.overrideWith(asyncData(_market())),
    ...extra,
  ],
);

Finder _inDominance(Finder finder) =>
    find.descendant(of: find.byType(DominanceStatement), matching: finder);

/// The rate the CDN published on 10 September 2026, 16:15 UTC.
MoneyDisplay _inEuros() => MoneyDisplay.resolve(
  wanted: 'EUR',
  rates: FxRates.fromJson(<String, dynamic>{
    '_meta': <String, dynamic>{
      'fetchedAt': '2026-09-10T16:15:46+00:00',
      'currencies': const <String>['EUR', 'USD'],
    },
    'USD': const <String, dynamic>{'EUR': 0.86088154, 'USD': 1},
  }),
  isLoading: false,
);

void main() {
  setUpTestHive();

  group('loading', () {
    testWidgets('names the subject and says it is loading', (tester) async {
      await _pumpMarket(tester, sentimentProvider.overrideWith(asyncLoading()));
      await tester.pump();

      expect(find.textContaining('SENTIMENT'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(SentimentLoading),
          matching: find.textContaining('LOADING'),
        ),
        findsOneWidget,
      );
      // Nothing to judge yet: no verdict, no sentence, no curve.
      expect(find.byType(StatementVerdict), findsNothing);
      expect(find.byType(InsightPill), findsNothing);
      expect(find.byType(SentimentSparkline), findsNothing);
    });
  });

  group('error', () {
    testWidgets('names what still works and offers a retry', (tester) async {
      await _pumpMarket(
        tester,
        sentimentProvider.overrideWith(asyncError(Exception('unreachable'))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Could not load sentiment'), findsOneWidget);
      expect(
        find.textContaining('Price and network data are not affected'),
        findsOneWidget,
        reason: 'one section failing must not read as the app failing',
      );
      expect(find.text('RETRY'), findsOneWidget);
    });

    testWidgets('shows no figure it cannot back', (tester) async {
      await _pumpMarket(
        tester,
        sentimentProvider.overrideWith(asyncError(Exception('unreachable'))),
      );
      await tester.pumpAndSettle();

      expect(find.byType(StatementVerdict), findsNothing);
      expect(find.byType(SentimentSparkline), findsNothing);
      expect(find.byType(ProgressMeter), findsNothing);
    });
  });

  group('data', () {
    testWidgets('states the band, the figure and the sentence behind it', (
      tester,
    ) async {
      await _pumpMarket(
        tester,
        sentimentProvider.overrideWith(asyncData(_live)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Greed'), findsWidgets);
      expect(find.text('61'), findsOneWidget);
      expect(find.text('/ 100'), findsOneWidget);
      expect(
        find.textContaining(
          'The market is slightly overbought – 63 on average over the last '
          '30 days, inside the Greed band without interruption since '
          'August 20.',
        ),
        findsOneWidget,
        reason: 'the figure does not ship without its sentence',
      );
    });

    testWidgets('marks the four boundaries the verdict changes at', (
      tester,
    ) async {
      await _pumpMarket(
        tester,
        sentimentProvider.overrideWith(asyncData(_live)),
      );
      await tester.pumpAndSettle();

      expect(find.text('26'), findsOneWidget);
      expect(find.text('47'), findsOneWidget);
      expect(find.text('55'), findsOneWidget);
      expect(find.text('76'), findsOneWidget);
      expect(find.text('SCALE 0–100'), findsOneWidget);
    });

    testWidgets('carries no badge and no live dot', (tester) async {
      // The verdict word *is* the band's name, and the value is set once
      // a day — a second word beside it and a pulsing dot would both
      // claim more than the payload does.
      await _pumpMarket(
        tester,
        sentimentProvider.overrideWith(asyncData(_live)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(StatusBadge), findsNothing);
      expect(find.byType(LiveDot), findsNothing);
      expect(find.byType(InfoTrigger), findsOneWidget);
    });

    testWidgets('shows the window as evidence, with its range and source', (
      tester,
    ) async {
      await _pumpMarket(
        tester,
        sentimentProvider.overrideWith(asyncData(_live)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SentimentSparkline), findsOneWidget);
      expect(find.text('30 DAYS · AUG 15–SEP 13, 2026'), findsOneWidget);
      expect(find.text('RANGE 31–74'), findsOneWidget);
      expect(find.text('OLDEST POINT AUG 15, 2026'), findsOneWidget);
      expect(find.text('Source: alternative.me'), findsOneWidget);
      // All five bands are named beside the curve, current one included.
      expect(find.text('EXTREME FEAR'), findsOneWidget);
      expect(find.text('EXTREME GREED'), findsOneWidget);
    });

    testWidgets('the stamp is the value\'s day, not the day of the fetch', (
      tester,
    ) async {
      // A week later, with the payload served from cache: the screen
      // still reports the day the value belongs to. This is why the
      // slice needs no stale state.
      await _pumpMarket(
        tester,
        sentimentProvider.overrideWith(asyncData(_live)),
        now: DateTime.utc(2026, 9, 20, 9),
      );
      await tester.pumpAndSettle();

      expect(find.text('AS OF SEP 13, 2026'), findsOneWidget);
      expect(find.textContaining('SEP 20'), findsNothing);
    });
  });

  group('the three sentences', () {
    testWidgets('a window that never left its band names no date', (
      tester,
    ) async {
      await _pumpMarket(
        tester,
        sentimentProvider.overrideWith(
          asyncData(_window(List<int>.filled(30, 60))),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'The market is slightly overbought – 60 on average over the last '
          '30 days, all 30 values inside the Greed band.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a run shorter than three days falls back to the range', (
      tester,
    ) async {
      // Twenty-nine days of fear and one of greed: the band is a day old
      // and "without interruption since" would overstate it.
      await _pumpMarket(
        tester,
        sentimentProvider.overrideWith(
          asyncData(_window([...List<int>.filled(29, 30), 60])),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'The market is slightly overbought – 31 on average over the last '
          '30 days, range 30–60.',
        ),
        findsOneWidget,
      );
    });
  });

  group('German', () {
    testWidgets('states the same reading in German', (tester) async {
      await _pumpMarket(
        tester,
        sentimentProvider.overrideWith(asyncData(_live)),
        locale: const Locale('de'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Gier'), findsWidgets);
      expect(find.text('STAND 13. SEPT. 2026'), findsOneWidget);
      expect(
        find.textContaining(
          'Der Markt ist leicht überkauft – im Mittel der letzten 30 Tage 63, '
          'seit dem 20. August durchgehend im Gier-Band.',
        ),
        findsOneWidget,
      );
      expect(find.text('SKALA 0–100'), findsOneWidget);
    });
  });

  group('layout', () {
    testWidgets('renders on a phone as well as on a wide window', (
      tester,
    ) async {
      for (final view in [TestView.tallPhone, TestView.tallDesktop]) {
        await _pumpMarket(
          tester,
          sentimentProvider.overrideWith(asyncData(_live)),
          view: view,
        );
        await tester.pumpAndSettle();

        expect(find.byType(SentimentSparkline), findsOneWidget);
        expect(find.text('61'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  _dominanceTests();
}

void _dominanceTests() {
  group('dominance', () {
    testWidgets('states the share and shows what the rest holds', (
      tester,
    ) async {
      await _pumpDominance(tester);
      await tester.pumpAndSettle();

      expect(
        find.text("Bitcoin's share of the crypto market".toUpperCase()),
        findsOneWidget,
      );
      expect(_inDominance(find.text('Dominant')), findsOneWidget);
      expect(_inDominance(find.text('SHARE HIGH')), findsOneWidget);
      expect(_inDominance(find.text('58.4')), findsOneWidget);
      expect(_inDominance(find.text('58.4 %')), findsOneWidget);
      expect(_inDominance(find.text('41.6 %')), findsOneWidget);
      expect(_inDominance(find.text('MARKET CAPITALISATION')), findsOneWidget);
      expect(_inDominance(find.text(r'$1.58T')), findsOneWidget);
    });

    for (final (share, verdict, badge) in [
      (50.0, 'Leading', 'SHARE MODERATE'),
      (40.0, 'Challenged', 'SHARE LOW'),
    ]) {
      testWidgets('a share of $share % reads as "$verdict"', (tester) async {
        await _pumpDominance(
          tester,
          market: marketProvider.overrideWith(
            asyncData(
              MarketSnapshot.fromJson({
                'fetchedAt': '2026-09-09T18:30:59+00:00',
                'currency': 'usd',
                'marketCap': 1578083556466,
                'ath': 126080,
                'btcDominance': share,
              }),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(_inDominance(find.text(verdict)), findsOneWidget);
        expect(_inDominance(find.text(badge)), findsOneWidget);
      });
    }

    testWidgets('is the third statement, after the mood and the average', (
      tester,
    ) async {
      await _pumpDominance(tester);
      await tester.pumpAndSettle();

      final sentiment = tester.getTopLeft(find.byType(SentimentStatement)).dy;
      final average = tester.getTopLeft(find.byType(AverageLoading)).dy;
      final dominance = tester.getTopLeft(find.byType(DominanceStatement)).dy;
      expect(average, greaterThan(sentiment));
      expect(dominance, greaterThan(average));
    });

    testWidgets('a fresh payload carries the live dot and no age hint', (
      tester,
    ) async {
      await _pumpDominance(tester);
      await tester.pumpAndSettle();

      expect(_liveDotInEyebrow, findsOneWidget);
      expect(find.textContaining('NO UPDATE SINCE'), findsNothing);
      expect(_inDominance(find.textContaining('AS OF')), findsOneWidget);
      expect(_inDominance(find.textContaining('· 4 MIN AGO')), findsOneWidget);
    });

    testWidgets('a share of a market carries no explanation trigger', (
      tester,
    ) async {
      await _pumpDominance(tester);
      await tester.pumpAndSettle();

      expect(_inDominance(find.byType(InfoTrigger)), findsNothing);
      expect(_inDominance(find.byType(InsightPill)), findsNothing);
    });

    testWidgets('past the threshold it says how old it is and keeps the '
        'figures', (tester) async {
      await _pumpDominance(tester, now: DateTime.utc(2026, 9, 9, 19, 16, 59));
      await tester.pumpAndSettle();

      expect(
        _inDominance(find.textContaining('NO UPDATE SINCE')),
        findsOneWidget,
      );
      expect(_liveDotInEyebrow, findsNothing);
      expect(_inDominance(find.text('58.4')), findsOneWidget);
      expect(_inDominance(_alertGlyph), findsNothing);
    });

    testWidgets('a day without a write earns the alert glyph', (tester) async {
      await _pumpDominance(tester, now: DateTime.utc(2026, 9, 10, 19, 35));
      await tester.pumpAndSettle();

      expect(
        _inDominance(find.textContaining('NO UPDATE SINCE')),
        findsOneWidget,
      );
      expect(_inDominance(_alertGlyph), findsOneWidget);
      expect(_inDominance(find.text('58.4')), findsOneWidget);
    });

    testWidgets('without a share there is no statement and nothing drawn', (
      tester,
    ) async {
      await _pumpDominance(
        tester,
        market: marketProvider.overrideWith(
          asyncData(
            MarketSnapshot.fromJson(const {
              'fetchedAt': '2026-09-09T18:30:59+00:00',
              'currency': 'usd',
              'marketCap': 1578083556466,
              'ath': 126080,
            }),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DominanceStatement), findsNothing);
      expect(find.byType(DominanceLoading), findsNothing);
      expect(
        find.text("Bitcoin's share of the crypto market".toUpperCase()),
        findsNothing,
      );
      // The market capitalisation is the share's evidence, not a
      // statement of its own: without the share it is not drawn either.
      expect(find.text('MARKET CAPITALISATION'), findsNothing);
      expect(find.text('—'), findsNothing);
      expect(find.byType(SentimentStatement), findsOneWidget);
    });

    testWidgets('while loading it names the subject and prints no figure', (
      tester,
    ) async {
      await _pumpDominance(
        tester,
        market: marketProvider.overrideWith(asyncLoading()),
      );
      await tester.pump();

      final loading = find.byType(DominanceLoading);
      expect(loading, findsOneWidget);
      expect(
        find.descendant(
          of: loading,
          matching: find.text(
            "Bitcoin's share of the crypto market".toUpperCase(),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: loading, matching: find.textContaining('LOADING')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: loading, matching: find.byType(StatementVerdict)),
        findsNothing,
      );
      expect(find.byType(DominanceStatement), findsNothing);
      expect(find.textContaining('58.4'), findsNothing);
    });

    testWidgets('an unreachable payload names what still works and offers a '
        'retry', (tester) async {
      await _pumpDominance(
        tester,
        market: marketProvider.overrideWith(
          asyncError(Exception('CDN unreachable')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Market share unavailable'), findsOneWidget);
      expect(
        find.textContaining(
          'The sentiment index above is not affected, and the 200-week '
          'average is read from its own document.',
        ),
        findsOneWidget,
      );
      // Not the price screen's copy: that one talks about the live price.
      expect(find.textContaining('Binance'), findsNothing);
      expect(find.text('RETRY'), findsOneWidget);
      expect(find.byType(DominanceStatement), findsNothing);
      // The other statements rest on other documents and stay.
      expect(find.byType(SentimentStatement), findsOneWidget);
    });

    testWidgets('the retry reads the payload again', (tester) async {
      var reads = 0;
      await _pumpDominance(
        tester,
        market: marketProvider.overrideWith((ref) async {
          reads++;
          if (reads == 1) throw Exception('CDN unreachable');
          return _market();
        }),
      );
      await tester.pumpAndSettle();
      expect(reads, 1);

      await tester.tap(find.text('RETRY'));
      await tester.pumpAndSettle();

      expect(reads, 2);
      expect(_inDominance(find.text('58.4')), findsOneWidget);
    });

    testWidgets('pulling to refresh reads the payload again', (tester) async {
      var reads = 0;
      await _pumpDominance(
        tester,
        market: marketProvider.overrideWith((ref) {
          reads++;
          return Future.value(_market());
        }),
      );
      await tester.pumpAndSettle();
      expect(reads, 1);

      // The gesture itself is the framework's; what is this screen's is
      // what the indicator's callback refreshes.
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await tester.pumpAndSettle();

      expect(reads, 2);
      expect(_inDominance(find.text('58.4')), findsOneWidget);
    });

    testWidgets('the market capitalisation follows the picked currency', (
      tester,
    ) async {
      await _pumpDominance(
        tester,
        extra: [moneyDisplayProvider.overrideWithValue(_inEuros())],
      );
      await tester.pumpAndSettle();

      expect(_inDominance(find.text('€1.36T')), findsOneWidget);
      // The share is a ratio: the same number in every currency.
      expect(_inDominance(find.text('58.4')), findsOneWidget);
      expect(_inDominance(find.textContaining(r'$')), findsNothing);
    });

    testWidgets('states the same reading in German', (tester) async {
      await _pumpDominance(tester, locale: const Locale('de'));
      await tester.pumpAndSettle();

      expect(
        find.text('Bitcoins Anteil am Kryptomarkt'.toUpperCase()),
        findsOneWidget,
      );
      expect(_inDominance(find.text('Dominant')), findsOneWidget);
      expect(_inDominance(find.text('ANTEIL HOCH')), findsOneWidget);
      expect(_inDominance(find.text('58,4')), findsOneWidget);
      expect(_inDominance(find.text('MARKTKAPITALISIERUNG')), findsOneWidget);
      // The short form is a Billion in German, not a trillion.
      expect(_inDominance(find.textContaining('Bio.')), findsOneWidget);
    });

    testWidgets('the error is German in German', (tester) async {
      await _pumpDominance(
        tester,
        locale: const Locale('de'),
        market: marketProvider.overrideWith(
          asyncError(Exception('CDN unreachable')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Marktanteil nicht erreichbar'), findsOneWidget);
      expect(
        find.textContaining('Der Sentiment-Index darüber ist nicht betroffen'),
        findsOneWidget,
      );
      expect(find.text('ERNEUT VERSUCHEN'), findsOneWidget);
    });

    testWidgets('lays out on a phone and on a desktop frame', (tester) async {
      for (final view in [TestView.tallPhone, TestView.tallDesktop]) {
        await _pumpDominance(tester, view: view);
        await tester.pumpAndSettle();

        expect(find.byType(DominanceStatement), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });
}

final Finder _alertGlyph = find.byWidgetPredicate(
  (widget) => widget is BrandIcon && widget.glyph == UiGlyph.alert,
);

/// The dot beside the eyebrow — the badge carries a dot of its own, which
/// says nothing about the payload's age.
Finder get _liveDotInEyebrow => find.descendant(
  of: _inDominance(find.byType(StatementCategory)),
  matching: find.byType(LiveDot),
);
