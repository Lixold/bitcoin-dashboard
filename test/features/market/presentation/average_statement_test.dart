import 'package:bitcoin_dashboard/core/format/money_format.dart';
import 'package:bitcoin_dashboard/core/fx/fx_rates.dart';
import 'package:bitcoin_dashboard/core/widgets/brand_icon.dart';
import 'package:bitcoin_dashboard/core/widgets/loading_skeleton.dart';
import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/market/data/average_provider.dart';
import 'package:bitcoin_dashboard/features/market/data/sentiment_provider.dart';
import 'package:bitcoin_dashboard/features/market/presentation/average_statement.dart';
import 'package:bitcoin_dashboard/features/market/presentation/market_screen.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_history.dart';
import 'package:bitcoin_dashboard/features/settings/data/money_display_provider.dart';
import 'package:bitcoin_dashboard/features/settings/presentation/currency_picker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import '../../../support/harness.dart';

/// `history-ALL.json` as the CDN served it: fetchedAt 2026-12-08 21:29:37
/// UTC, 856 weekly closes, price 47 461 USD, average 68 610.88 USD.
final PriceHistory _live = PriceHistory.fromJson(
  loadJsonFixture('history-ALL.json'),
);

/// The capture's day as the category line prints it. The statement dates
/// `fetchedAt` in local time, so the expectation does too: 21:29 UTC is
/// already the next day east of UTC+2:30.
final String _asOf = DateFormat.yMMMd(
  'en',
).format(_live.fetchedAt.toLocal()).toUpperCase();

/// Ten hours after the capture's `fetchedAt`: a healthy daily file.
final DateTime _now = DateTime.utc(2026, 12, 9, 7, 30);

/// A series of 199 closes at 100 USD and [last] as the current week —
/// the band boards' input, with the capture's stamp and currency.
PriceHistory _series(double last, {int closes = 200}) {
  final start = DateTime.utc(2022, 12, 26);
  return PriceHistory(
    fetchedAt: _live.fetchedAt,
    currency: 'usd',
    points: [
      for (var i = 0; i < closes; i++)
        PricePoint(
          at: start.add(Duration(days: 7 * i)),
          price: i == closes - 1 ? last : 100,
        ),
    ],
  );
}

AverageReading _reading(PriceHistory history, {bool isFallback = false}) =>
    AverageReading(history: history, isFallback: isFallback);

final MoneyDisplay _dollars = MoneyDisplay.resolve(
  wanted: 'USD',
  rates: null,
  isLoading: false,
);

Future<void> _pump(
  WidgetTester tester,
  Override average, {
  MoneyDisplay? money,
  Locale locale = const Locale('en'),
  DateTime? now,
}) async {
  useView(tester, TestView.tallTablet);
  await pumpApp(
    tester,
    child: const MarketScreen(),
    locale: locale,
    now: now ?? _now,
    overrides: [
      average,
      // The sentiment statement above fails, so nothing it renders can be
      // mistaken for this one's.
      sentimentProvider.overrideWith(asyncError(Exception('unreachable'))),
      moneyDisplayProvider.overrideWithValue(money ?? _dollars),
    ],
  );
  await tester.pumpAndSettle();
}

Finder get _statement => find.byType(AverageStatement);

Finder _inStatement(Finder matching) =>
    find.descendant(of: _statement, matching: matching);

/// The alert glyph inside the statement's notice pills.
Finder get _alert => _inStatement(
  find.byWidgetPredicate(
    (widget) => widget is BrandIcon && widget.glyph == UiGlyph.alert,
  ),
);

void main() {
  setUpTestHive();

  group('loading', () {
    testWidgets('names the subject and holds the statement\'s shape', (
      tester,
    ) async {
      await _pump(tester, longTermAverageProvider.overrideWith(asyncLoading()));

      expect(find.byType(AverageLoading), findsOneWidget);
      expect(find.text('200-WEEK AVERAGE'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AverageLoading),
          matching: find.byType(LoadingSkeleton),
        ),
        findsWidgets,
      );
      expect(_statement, findsNothing);
    });

    testWidgets('waits while the exchange rates are on their way', (
      tester,
    ) async {
      // An amount drawn now would be the dollar figure under the reader's
      // symbol, which is a wrong number.
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(asyncData(_reading(_live))),
        money: MoneyDisplay.resolve(
          wanted: 'EUR',
          rates: null,
          isLoading: true,
        ),
      );

      expect(find.byType(AverageLoading), findsOneWidget);
      expect(_statement, findsNothing);
    });
  });

  group('error', () {
    testWidgets('names what still works and offers a retry', (tester) async {
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(
          asyncError(Exception('unreachable')),
        ),
      );

      expect(find.text('Average unavailable'), findsOneWidget);
      expect(
        find.textContaining('the live price are not affected'),
        findsOneWidget,
      );
      // One retry per failed statement: sentiment's and this one.
      expect(find.text('RETRY'), findsNWidgets(2));
      expect(_statement, findsNothing);
    });
  });

  group('data', () {
    testWidgets('states the distance, the band and its sentence', (
      tester,
    ) async {
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(asyncData(_reading(_live))),
      );

      expect(_inStatement(find.text('Below average')), findsOneWidget);
      expect(_inStatement(find.text('−31 %')), findsOneWidget);
      expect(
        _inStatement(find.text('to the 200-week average')),
        findsOneWidget,
      );
      expect(
        _inStatement(
          find.textContaining(
            'The price is under its long-term average, which has happened '
            'in few weeks of its history.',
          ),
        ),
        findsOneWidget,
        reason: 'the figure does not ship without its sentence',
      );
    });

    testWidgets('backs the distance with the price and the average', (
      tester,
    ) async {
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(asyncData(_reading(_live))),
      );

      expect(_inStatement(find.text(r'$47,461.00')), findsOneWidget);
      expect(_inStatement(find.text(r'$68,610.88')), findsOneWidget);
      expect(
        _inStatement(find.text('Mean of the last 200 of 856 weekly closes')),
        findsOneWidget,
      );
    });

    testWidgets('names the date of the data and carries no live dot', (
      tester,
    ) async {
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(asyncData(_reading(_live))),
      );

      expect(_inStatement(find.textContaining('AS OF $_asOf')), findsOneWidget);
      expect(_inStatement(find.textContaining('UPDATED DAILY')), findsOne);
      expect(_inStatement(find.byType(LiveDot)), findsNothing);
      expect(_inStatement(find.byType(StatusBadge)), findsNothing);
      expect(_inStatement(find.byType(InfoTrigger)), findsOneWidget);
      // A healthy daily file is not stale.
      expect(_inStatement(find.textContaining('DATA FROM')), findsNothing);
    });

    testWidgets('converts both amounts; the distance stays the same', (
      tester,
    ) async {
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(asyncData(_reading(_live))),
        money: MoneyDisplay.resolve(
          wanted: 'EUR',
          rates: FxRates.fromJson(loadJsonFixture('fx-rates.json')),
          isLoading: false,
        ),
      );

      // 47 461 × 0.86088154 and 68 610.875 × 0.86088154.
      expect(_inStatement(find.text('€40,858.30')), findsOneWidget);
      expect(_inStatement(find.text('€59,065.84')), findsOneWidget);
      expect(_inStatement(find.text('−31 %')), findsOneWidget);
    });

    testWidgets('without a currency on the document, states no amount', (
      tester,
    ) async {
      final unlabelled = PriceHistory(
        fetchedAt: _live.fetchedAt,
        points: _live.points,
      );
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(asyncData(_reading(unlabelled))),
      );

      expect(_inStatement(find.text('−31 %')), findsOneWidget);
      expect(_inStatement(find.text('LATEST PRICE')), findsNothing);
      expect(
        _inStatement(find.text('Mean of the last 200 of 856 weekly closes')),
        findsOneWidget,
      );
    });

    testWidgets('German states the same reading in German', (tester) async {
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(asyncData(_reading(_live))),
        locale: const Locale('de'),
      );

      expect(_inStatement(find.text('Unter dem Schnitt')), findsOneWidget);
      expect(_inStatement(find.text('−31 %')), findsOneWidget);
      expect(
        _inStatement(find.text('zum 200-Wochen-Durchschnitt')),
        findsOneWidget,
      );
      expect(_inStatement(find.textContaining('47.461,00')), findsOneWidget);
    });
  });

  group('each band', () {
    final cases = <String, (double, String, String, StatementTone)>{
      'near': (110, '+10 %', 'Near average', StatementTone.neutral),
      'usual': (200, '+99 %', 'Usual premium', StatementTone.positive),
      'stretched': (350, '+246 %', 'Stretched', StatementTone.warning),
      'extreme': (600, '+485 %', 'Extreme', StatementTone.negative),
    };

    for (final entry in cases.entries) {
      final (last, figure, verdict, tone) = entry.value;
      testWidgets('${entry.key}: states $figure as $verdict', (tester) async {
        await _pump(
          tester,
          longTermAverageProvider.overrideWith(
            asyncData(_reading(_series(last))),
          ),
        );

        expect(_inStatement(find.text(verdict)), findsOneWidget);
        expect(_inStatement(find.text(figure)), findsOneWidget);
        final marker = tester.widget<StatementVerdict>(
          _inStatement(find.byType(StatementVerdict)),
        );
        expect(marker.tone, tone);
        final pill = tester.widget<InsightPill>(
          _inStatement(find.byType(InsightPill)),
        );
        expect(pill.tone, tone);
        expect(pill.category, 'Valuation');
      });
    }
  });

  group('too little history', () {
    testWidgets('states no figure and says why', (tester) async {
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(
          asyncData(_reading(_series(100, closes: 150))),
        ),
      );

      expect(
        _inStatement(find.text('ONLY 150 WEEKLY CLOSES · 200 NEEDED')),
        findsOneWidget,
      );
      expect(
        _inStatement(
          find.textContaining(
            'The average needs 200 weekly closes and the published history '
            'holds 150, so no distance is stated.',
          ),
        ),
        findsOneWidget,
      );
      expect(_inStatement(find.byType(StatementVerdict)), findsNothing);
      expect(_inStatement(find.textContaining('%')), findsNothing);
      expect(_inStatement(find.text('LATEST PRICE')), findsNothing);
    });
  });

  group('stale', () {
    testWidgets('a file older than 48 hours says how old it is', (
      tester,
    ) async {
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(asyncData(_reading(_live))),
        now: DateTime.utc(2026, 12, 11, 8),
      );

      expect(
        _inStatement(find.text('DATA FROM 2 DAYS AGO · $_asOf')),
        findsOneWidget,
      );
      // Past the 48 hours a daily file may take, the line earns the glyph.
      expect(_alert, findsOneWidget);
      // The figures stay: the line dates them, it does not withdraw them.
      expect(_inStatement(find.text('−31 %')), findsOneWidget);
    });

    testWidgets('a cached copy after a failed fetch says so too', (
      tester,
    ) async {
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(
          asyncData(_reading(_live, isFallback: true)),
        ),
      );

      expect(
        _inStatement(find.text('DATA FROM 10 H AGO · $_asOf')),
        findsOneWidget,
      );
      // Ten hours is inside the daily cadence: a quiet line, no alarm.
      expect(_alert, findsNothing);
      expect(_inStatement(find.text('−31 %')), findsOneWidget);
    });
  });

  group('on the screen', () {
    testWidgets('the header pill names the unit and opens the picker', (
      tester,
    ) async {
      await _pump(
        tester,
        longTermAverageProvider.overrideWith(asyncData(_reading(_live))),
      );

      expect(find.text('USD / BTC'), findsOneWidget);
      await tester.tap(find.text('USD / BTC'));
      await tester.pumpAndSettle();

      expect(find.byType(CurrencyPickerSheet), findsOneWidget);
    });

    testWidgets('pulling to refresh reads the average again', (tester) async {
      var reads = 0;
      await _pump(
        tester,
        longTermAverageProvider.overrideWith((ref) {
          reads++;
          return Future.value(_reading(_live));
        }),
      );
      expect(reads, 1);

      // The gesture itself is the framework's; what is this screen's is
      // what the indicator's callback refreshes.
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await tester.pumpAndSettle();

      expect(reads, 2);
      expect(_inStatement(find.text('−31 %')), findsOneWidget);
    });
  });
}
