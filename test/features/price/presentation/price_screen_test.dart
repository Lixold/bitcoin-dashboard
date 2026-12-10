import 'dart:async';

import 'package:bitcoin_dashboard/core/format/money_format.dart';
import 'package:bitcoin_dashboard/core/fx/fx_rates.dart';
import 'package:bitcoin_dashboard/core/theme/app_colors.dart';
import 'package:bitcoin_dashboard/core/theme/app_typography.dart';
import 'package:bitcoin_dashboard/core/widgets/brand_icon.dart';
import 'package:bitcoin_dashboard/core/widgets/loading_skeleton.dart';
import 'package:bitcoin_dashboard/core/widgets/notice_pill.dart';
import 'package:bitcoin_dashboard/core/widgets/progress_meter.dart';
import 'package:bitcoin_dashboard/core/widgets/segmented_control.dart';
import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/core/widgets/statement_figure.dart';
import 'package:bitcoin_dashboard/features/price/data/history_provider.dart';
import 'package:bitcoin_dashboard/features/price/data/market_provider.dart';
import 'package:bitcoin_dashboard/features/price/data/price_live_provider.dart';
import 'package:bitcoin_dashboard/features/price/domain/linear_price_axis.dart';
import 'package:bitcoin_dashboard/features/price/domain/log_price_axis.dart';
import 'package:bitcoin_dashboard/features/price/domain/market_snapshot.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_history.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_range.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_tick.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_trend.dart';
import 'package:bitcoin_dashboard/features/price/presentation/price_hero.dart';
import 'package:bitcoin_dashboard/features/price/presentation/price_screen.dart';
import 'package:bitcoin_dashboard/features/price/presentation/price_statement_parts.dart';
import 'package:bitcoin_dashboard/features/price/presentation/price_trend_chart.dart';
import 'package:bitcoin_dashboard/features/settings/data/money_display_provider.dart';
import 'package:bitcoin_dashboard/features/settings/presentation/currency_picker_sheet.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';

final PriceTick _tick = PriceTick(
  symbol: 'BTCUSDT',
  price: 96442.50,
  observedAt: DateTime.utc(2026, 5, 14, 14, 32),
  source: PriceSource.binance,
);

/// One tick on the wire, then silence — the harness's default stream never
/// emits, and this screen has a price to render.
Stream<PriceTick> _oneTick(Ref ref) {
  final controller = StreamController<PriceTick>();
  ref.onDispose(controller.close);
  controller.add(_tick);
  return controller.stream;
}

Future<void> _pumpPrice(WidgetTester tester) => pumpApp(
  tester,
  child: const PriceScreen(),
  overrides: [priceLiveProvider.overrideWith(_oneTick)],
);

void main() {
  setUpTestHive();

  testWidgets('renders the header and the live price hero', (tester) async {
    useView(tester, TestView.phone);

    await _pumpPrice(tester);
    await tester.pump();

    expect(find.text('Bitcoin Dashboard'), findsOneWidget);
    expect(find.textContaining(r'$96,442.50'), findsOneWidget);
  });

  testWidgets('the live price renders in the hero figure role', (tester) async {
    useView(tester, TestView.phone);

    await _pumpPrice(tester);
    await tester.pump();

    // The role, not the family: the family depends on the platform and
    // is substituted by the test font manager anyway.
    final hero = tester.widget<Text>(find.textContaining(r'$96,442.50'));
    expect(hero.style?.height, isNull);
    expect(hero.style?.fontFeatures, AppTypography.figureFeatures);
    expect(hero.style?.fontWeight, AppTypography.displayHero.fontWeight);
  });

  testWidgets('the hero scales with the window it is rendered in', (
    tester,
  ) async {
    // Three points on the design system's clamp(48px, 10vw, 80px): a
    // phone under the floor, a window inside the range, a desktop frame
    // over the ceiling. A fixed hero size would fail two of them.
    for (final probe in <(Size, double)>[
      (const Size(390, 844), AppTypography.heroMinFontSize),
      (const Size(640, 900), 64),
      (const Size(1200, 900), AppTypography.heroMaxFontSize),
    ]) {
      final (size, expected) = probe;
      useView(tester, size);

      await _pumpPrice(tester);
      await tester.pump();

      final hero = tester.widget<Text>(find.textContaining(r'$96,442.50'));
      expect(
        hero.style?.fontSize,
        expected,
        reason: 'hero at a ${size.width.toInt()} px window',
      );
    }
  });

  _sourceTests();
  _trendTests();
  _allRangeTests();
  _linearAxisTests();
  _marketTests();
  _currencyTests();
}

// -- Price header (#134, #229) ---------------------------------------------

/// The captured mempool.space answer of 2026-12-08, as the app reads it.
final PriceTick _mempoolTick = PriceTick.fromMempoolPrices(
  loadJsonFixture('mempool-space-prices.json'),
);

/// Four minutes after the price mempool.space published.
final DateTime _fourMinutesOn = DateTime.utc(2026, 12, 8, 20, 49, 3);

Stream<PriceTick> Function(Ref) _emit(PriceTick tick) => (ref) {
  final controller = StreamController<PriceTick>();
  ref.onDispose(controller.close);
  controller.add(tick);
  return controller.stream;
};

/// The header's qualifier line, as the screen sets it: upper case, the
/// stamp in the reader's zone, then the source and, for mempool.space, the
/// age.
String _qualifiers(PriceTick tick, {String locale = 'en', String? age}) => [
  priceStamp(locale, tick.observedAt),
  tick.source.displayName,
  ?age,
].join(' · ').toUpperCase();

/// The header of the live price: the [StatementCategory] the hero renders.
StatementCategory _header(WidgetTester tester) => tester.widget(
  find.descendant(
    of: find.byType(PriceHero),
    matching: find.byType(StatementCategory),
  ),
);

void _sourceTests() {
  group('header', () {
    testWidgets('is a statement eyebrow: the label in upper case, the live '
        'dot, and the time and source on the line below', (tester) async {
      useView(tester, TestView.phone);
      await _pumpPrice(tester);
      await tester.pump();

      final header = _header(tester);
      expect(header.label, 'Live price');
      expect(header.isLive, isTrue);
      expect(find.text('LIVE PRICE'), findsOneWidget);
      expect(find.text(_qualifiers(_tick)), findsOneWidget);

      // Two lines, the qualifiers under the label.
      final label = tester.getTopLeft(find.text('LIVE PRICE'));
      final line = tester.getTopLeft(find.text(_qualifiers(_tick)));
      expect(line.dy, greaterThan(label.dy));

      // The hero no longer builds a row of its own.
      expect(find.textContaining('Live price ·'), findsNothing);
    });

    testWidgets('the qualifier line is set like every other statement\'s', (
      tester,
    ) async {
      useView(tester, TestView.phone);
      await _pumpPrice(tester);
      await tester.pump();

      final line = tester.widget<Text>(find.text(_qualifiers(_tick)));
      expect(line.style?.fontSize, AppTypography.monoLabel.fontSize);
      expect(line.style?.color, AppColors.neutralFor(Brightness.dark));
    });

    testWidgets('Binance carries no age, and the pair is not in the header', (
      tester,
    ) async {
      useView(tester, TestView.phone);
      await _pumpPrice(tester);
      await tester.pump();

      expect(find.textContaining('AGO'), findsNothing);
      expect(find.text('BINANCE · BTC/USDT'), findsNothing);
      expect(find.textContaining(r'$96,442.50'), findsOneWidget);
    });

    testWidgets('mempool.space continues with how old its price is', (
      tester,
    ) async {
      useView(tester, TestView.phone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: _fourMinutesOn,
        overrides: [priceLiveProvider.overrideWith(_emit(_mempoolTick))],
      );
      await tester.pump();

      expect(
        find.text(_qualifiers(_mempoolTick, age: '4 min ago')),
        findsOneWidget,
      );
      expect(find.textContaining('BINANCE'), findsNothing);
      expect(find.textContaining(r'$47,635.00'), findsOneWidget);
    });

    testWidgets('a price under a minute old reads "just now", not "0 min"', (
      tester,
    ) async {
      useView(tester, TestView.phone);
      final now = _fourMinutesOn.subtract(
        const Duration(minutes: 3, seconds: 30),
      );
      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: now,
        overrides: [priceLiveProvider.overrideWith(_emit(_mempoolTick))],
      );
      await tester.pump();

      expect(
        find.text(_qualifiers(_mempoolTick, age: 'just now')),
        findsOneWidget,
      );
      expect(find.textContaining('0 MIN AGO'), findsNothing);
    });

    testWidgets('the header is German in German', (tester) async {
      useView(tester, TestView.phone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        locale: const Locale('de'),
        now: _fourMinutesOn,
        overrides: [priceLiveProvider.overrideWith(_emit(_mempoolTick))],
      );
      await tester.pump();

      expect(find.text('AKTUELLER KURS'), findsOneWidget);
      expect(
        find.text(_qualifiers(_mempoolTick, locale: 'de', age: 'vor 4 Min.')),
        findsOneWidget,
      );
    });

    testWidgets('under a minute the German line reads "gerade eben"', (
      tester,
    ) async {
      useView(tester, TestView.phone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        locale: const Locale('de'),
        now: _fourMinutesOn.subtract(const Duration(minutes: 3, seconds: 30)),
        overrides: [priceLiveProvider.overrideWith(_emit(_mempoolTick))],
      );
      await tester.pump();

      expect(
        find.text(_qualifiers(_mempoolTick, locale: 'de', age: 'gerade eben')),
        findsOneWidget,
      );
    });

    testWidgets('while loading the line says so, with no dot and no source', (
      tester,
    ) async {
      useView(tester, TestView.phone);
      // The harness's default price stream never emits.
      await pumpApp(tester, child: const PriceScreen());
      await tester.pump();

      expect(_header(tester).isLive, isFalse);
      expect(find.text('LOADING PRICE…'), findsOneWidget);
      expect(find.textContaining('BTC/USD'), findsNothing);
      expect(find.byType(LoadingSkeleton), findsWidgets);
    });

    testWidgets('when both sources failed the line says so in the error '
        'colour, with no source to name', (tester) async {
      useView(tester, TestView.phone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        overrides: [
          priceLiveProvider.overrideWith(
            (ref) => Stream<PriceTick>.error(Exception('both unreachable')),
          ),
        ],
      );
      await tester.pump();

      expect(_header(tester).isLive, isFalse);
      final line = tester.widget<Text>(find.text('COULD NOT FETCH PRICE'));
      expect(line.style?.color, AppColors.negativeFor(Brightness.dark));
      expect(find.textContaining('BTC/USD'), findsNothing);
      expect(find.textContaining('MEMPOOL.SPACE'), findsNothing);
    });

    testWidgets('a failure after a price keeps that price, its time and its '
        'source, in the error colour', (tester) async {
      useView(tester, TestView.phone);
      final ticks = StreamController<PriceTick>();
      addTearDown(ticks.close);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: _fourMinutesOn,
        overrides: [priceLiveProvider.overrideWith((ref) => ticks.stream)],
      );
      ticks.add(_mempoolTick);
      await tester.pump();
      ticks.addError(Exception('both unreachable'));
      await tester.pump();

      final qualifiers = _qualifiers(_mempoolTick, age: '4 min ago');
      expect(find.text(qualifiers), findsOneWidget);
      expect(find.textContaining(r'$47,635.00'), findsOneWidget);
      final line = tester.widget<Text>(find.text(qualifiers));
      expect(line.style?.color, AppColors.negativeFor(Brightness.dark));
    });
  });
}

// -- Market statements ------------------------------------------------------

/// The payload the CDN served on 2026-09-09 at 18:30:59 UTC.
MarketSnapshot _snapshot() =>
    MarketSnapshot.fromJson(loadJsonFixture('market.json'));

/// Four minutes after the capture: inside the 45-minute threshold.
final DateTime _fresh = DateTime.utc(2026, 9, 9, 18, 35);

/// Pumps the screen with the market payload in [snapshot] and the clock
/// frozen at [now].
///
/// The clock is frozen rather than left running because every assertion
/// about the age of a payload is a comparison against a "now", and a test
/// that does not say which one drifts with the day the suite runs on.
Future<void> _pumpMarket(
  WidgetTester tester, {
  MarketSnapshot? snapshot,
  DateTime? now,
  Locale locale = const Locale('en'),
  bool withPrice = true,
}) => pumpApp(
  tester,
  child: const PriceScreen(),
  locale: locale,
  now: now ?? _fresh,
  overrides: [
    if (withPrice) priceLiveProvider.overrideWith(_oneTick),
    marketProvider.overrideWith(asyncData(snapshot ?? _snapshot())),
  ],
);

void _marketTests() {
  group('data', () {
    testWidgets('states how far below the high the price stands', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester);
      await tester.pumpAndSettle();

      // 96,442.50 against a high of 126,080 is 23.5 % below — a
      // correction, neither near the high nor a deep one.
      expect(find.text('Below the high'), findsOneWidget);
      expect(find.text('23.5'), findsOneWidget);
      expect(find.text('% below the high'), findsOneWidget);
    });

    testWidgets('neither of these two figures carries an insight pill', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester);
      await tester.pumpAndSettle();

      // The screen design leaves the insight slot of *these two*
      // statements empty: the verdict word, its badge and the evidence
      // carry the reading, and two more tinted blocks under two figures
      // is what the price screen is meant not to look like. The movement
      // statement above them does fill the slot — its figure is a bare
      // percentage with nothing else to read it by — so this counts the
      // pills rather than asserting there are none.
      expect(
        find.descendant(
          of: find.byType(ProgressMeter).first,
          matching: find.byType(InsightPill),
        ),
        findsNothing,
      );
      expect(_statementPills(), findsNothing);
    });

    testWidgets('names the record the distance is measured from', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester);
      await tester.pumpAndSettle();

      expect(find.text('ALL-TIME HIGH'), findsOneWidget);
      expect(find.text(r'$126,080.00'), findsOneWidget);
      expect(find.textContaining('AT 76.5 % OF THE HIGH'), findsOneWidget);
      expect(find.text('100 % — ALL-TIME HIGH'), findsOneWidget);
    });

    testWidgets('states the share and shows what the rest holds', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester);
      await tester.pumpAndSettle();

      expect(find.text('Dominant'), findsOneWidget);
      expect(find.text('58.4'), findsOneWidget);
      expect(find.text('58.4 %'), findsOneWidget);
      expect(find.text('41.6 %'), findsOneWidget);
      expect(find.text('MARKET CAPITALISATION'), findsOneWidget);
      expect(find.text(r'$1.58T'), findsOneWidget);
    });

    testWidgets('a fresh payload carries the live dot and no age hint', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester);
      await tester.pumpAndSettle();

      expect(find.textContaining('NO UPDATE SINCE'), findsNothing);
      expect(find.byType(LiveDot), findsWidgets);
    });

    testWidgets('the distance carries its explanation, the share does not', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester);
      await tester.pumpAndSettle();

      // The design gives one trigger, to the statement where "all-time
      // high" needs saying.
      expect(find.byType(InfoTrigger), findsOneWidget);
      // No sheet behind it: the explanation is the tooltip, so the glyph
      // is an "i" rather than a "?" that promises a page.
      expect(find.text('i'), findsOneWidget);
    });
  });

  group('stale', () {
    testWidgets('past the threshold it says how old it is and keeps the '
        'figures', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester, now: DateTime.utc(2026, 9, 9, 19, 16, 59));
      await tester.pumpAndSettle();

      expect(find.textContaining('NO UPDATE SINCE'), findsWidgets);
      expect(find.text('23.5'), findsOneWidget, reason: 'figures stay');
      expect(find.text('58.4'), findsOneWidget, reason: 'figures stay');
    });

    testWidgets('inside the threshold it carries no age hint', (tester) async {
      useView(tester, TestView.tallPhone);
      // Exactly 45 minutes: the bound is strict, so this is not yet stale.
      await _pumpMarket(tester, now: DateTime.utc(2026, 9, 9, 19, 15, 59));
      await tester.pumpAndSettle();

      expect(find.textContaining('NO UPDATE SINCE'), findsNothing);
    });

    testWidgets('a day without a write earns the alert glyph', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester, now: DateTime.utc(2026, 9, 10, 19, 35));
      await tester.pumpAndSettle();

      expect(find.textContaining('NO UPDATE SINCE'), findsWidgets);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is BrandIcon && widget.glyph == UiGlyph.alert,
        ),
        findsWidgets,
      );
    });

    testWidgets('three quarters of an hour is a hiccup, not an alarm', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester, now: DateTime.utc(2026, 9, 9, 19, 16, 59));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (widget) => widget is BrandIcon && widget.glyph == UiGlyph.alert,
        ),
        findsNothing,
      );
    });
  });

  group('empty', () {
    testWidgets('a missing high drops that statement and keeps the share', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(
        tester,
        snapshot: MarketSnapshot.fromJson(const {
          'fetchedAt': '2026-09-09T18:30:59+00:00',
          'currency': 'usd',
          'btcDominance': 58.38,
          'marketCap': 1578083556466,
        }),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Distance to all-time high'.toUpperCase()),
        findsNothing,
      );
      expect(find.text('Dominant'), findsOneWidget);
      // No dash, no empty frame, no substitute line.
      expect(find.text('—'), findsNothing);
    });

    testWidgets('a missing share drops that statement and keeps the high', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(
        tester,
        snapshot: MarketSnapshot.fromJson(const {
          'fetchedAt': '2026-09-09T18:30:59+00:00',
          'currency': 'usd',
          'ath': 126080,
          'athDate': '2025-10-06T10:57:42.000Z',
        }),
      );
      await tester.pumpAndSettle();

      expect(find.text('Below the high'), findsOneWidget);
      expect(find.text('Dominant'), findsNothing);
      expect(find.text('—'), findsNothing);
    });

    testWidgets('a high without a date keeps the distance and drops the row', (
      tester,
    ) async {
      // The date is evidence, not the figure. Without it the row falls
      // away; a dash in its place would be the placeholder §5 rules out.
      useView(tester, TestView.tallPhone);
      await _pumpMarket(
        tester,
        snapshot: MarketSnapshot.fromJson(const {
          'fetchedAt': '2026-09-09T18:30:59+00:00',
          'currency': 'usd',
          'ath': 126080,
        }),
      );
      await tester.pumpAndSettle();

      expect(find.text('Below the high'), findsOneWidget);
      expect(find.text('23.5'), findsOneWidget);
      expect(find.text('DATE'), findsNothing);
      // The em dash the meter label carries is typography; this is about
      // the one that would sit where the date was meant to be.
      expect(find.text('—'), findsNothing);
    });

    testWidgets('with neither figure the section is simply not there', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(
        tester,
        snapshot: MarketSnapshot.fromJson(const {
          'fetchedAt': '2026-09-09T18:30:59+00:00',
        }),
      );
      await tester.pumpAndSettle();

      // Not "no statement on the screen": the movement statement above
      // rests on a different document and is unaffected. What has to be
      // gone is everything the market payload carries.
      expect(find.byType(ProgressMeter), findsNothing);
      expect(find.byType(StatementVerdict), findsNothing);
      expect(find.text('ALL-TIME HIGH'), findsNothing);
      expect(find.text('MARKET CAPITALISATION'), findsNothing);
    });

    testWidgets('without a live price the distance cannot be stated', (
      tester,
    ) async {
      // The distance is the live price measured against the published
      // high, so it needs both. The share needs neither and stays.
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester, withPrice: false);
      await tester.pumpAndSettle();

      expect(find.text('Below the high'), findsNothing);
      expect(find.text('Dominant'), findsOneWidget);
    });
  });

  group('loading', () {
    testWidgets('holds the space without printing a figure', (tester) async {
      useView(tester, TestView.tallPhone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: _fresh,
        overrides: [marketProvider.overrideWith(asyncLoading())],
      );
      await tester.pump();

      expect(find.byType(LoadingSkeleton), findsWidgets);
      expect(find.byType(StatementVerdict), findsNothing);
    });

    testWidgets('never shows a zero that reads like a price', (tester) async {
      // The bug this replaces: the hero used to format `0` while loading,
      // which renders as $0.00 and is indistinguishable from a real
      // quote.
      useView(tester, TestView.tallPhone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: _fresh,
        overrides: [marketProvider.overrideWith(asyncLoading())],
      );
      await tester.pump();

      expect(find.textContaining(r'$0.00'), findsNothing);
      expect(find.textContaining('0.0'), findsNothing);
    });
  });

  group('error', () {
    testWidgets('names what still works and offers a retry', (tester) async {
      useView(tester, TestView.tallPhone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: _fresh,
        overrides: [
          priceLiveProvider.overrideWith(_oneTick),
          marketProvider.overrideWith(asyncError(Exception('CDN unreachable'))),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text('Market data unreachable'), findsOneWidget);
      expect(
        find.textContaining('comes straight from Binance or mempool.space'),
        findsOneWidget,
      );
      expect(find.text('TRY AGAIN'), findsOneWidget);
      // The live price is a different source and is unaffected.
      expect(find.textContaining(r'$96,442.50'), findsOneWidget);
    });

    testWidgets('drops both statements, not one', (tester) async {
      useView(tester, TestView.tallPhone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: _fresh,
        overrides: [
          priceLiveProvider.overrideWith(_oneTick),
          marketProvider.overrideWith(asyncError(Exception('CDN unreachable'))),
        ],
      );
      await tester.pumpAndSettle();

      // Both of the two that rest on `market.json` — the movement
      // statement reads its own document and is not part of this failure.
      expect(find.text('Below the high'), findsNothing);
      expect(find.text('Dominant'), findsNothing);
      expect(find.byType(ProgressMeter), findsNothing);
    });
  });

  group('localisation', () {
    testWidgets('renders German copy and German decimals', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester, locale: const Locale('de'));
      await tester.pumpAndSettle();

      expect(find.text('Unter dem Hoch'), findsOneWidget);
      expect(find.text('23,5'), findsOneWidget);
      expect(find.text('58,4'), findsOneWidget);
      expect(find.text('MARKTKAPITALISIERUNG'), findsOneWidget);
    });

    testWidgets('the short form is a Billion in German, not a trillion', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester, locale: const Locale('de'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Bio.'), findsOneWidget);
    });

    testWidgets('the amounts stay in the currency the data is quoted in', (
      tester,
    ) async {
      // USD is the first-launch default, so nothing is converted here: a
      // German reader sees German digits under a dollar sign, because the
      // number is dollars and the symbol has to say so. What happens once
      // the reader picks something else is `_currencyTests`.
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester, locale: const Locale('de'));
      await tester.pumpAndSettle();

      // The gap before the symbol is a non-breaking space, invisible in
      // a diff: it is what keeps the amount and its symbol on one line.
      expect(find.text('126.080,00 \$'), findsOneWidget);
    });
  });

  group('narrow viewport', () {
    testWidgets('lays out on a 390 px phone without overflowing', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMarket(tester);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('lays out on a desktop frame without overflowing', (
      tester,
    ) async {
      useView(tester, TestView.tallDesktop);
      await _pumpMarket(tester);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });
}

// -- Market movement --------------------------------------------------------

/// The 1W and 1M documents the CDN served on 2026-09-10 at 19:45:39 UTC.
///
/// Two ranges, not five: the two are enough to show that the statement
/// changes with the tab, and they fall on opposite sides of the flat band
/// while doing it — 1W lost 5.5 %, 1M gained 21.7 %. `3M` has no capture
/// because 2 161 points is 70 kB of fixture for a curve no assertion
/// reads; `1D` and `1Y` are constructed below, where the shape of the
/// series is the point rather than its values.
PriceHistory _capture(String range) =>
    PriceHistory.fromJson(loadJsonFixture('history-$range.json'));

/// Four minutes after the captures were taken: inside the 45-minute
/// threshold.
final DateTime _historyFresh = DateTime.utc(2026, 9, 10, 19, 50);

/// A series built for a test rather than captured from the CDN.
///
/// **Nothing here is a live reading.** The CDN serves full series in all
/// five ranges, so a short one and an empty one cannot be captured — they
/// are constructed, and the values mean nothing beyond the shape each
/// test needs.
PriceHistory _constructed({
  required int count,
  double first = 100,
  double last = 100,
  Duration step = const Duration(hours: 1),
  DateTime? fetchedAt,
}) {
  final end = fetchedAt ?? DateTime.utc(2026, 9, 10, 19, 45, 39);
  final start = end.subtract(step * (count - 1));
  return PriceHistory(
    fetchedAt: end,
    points: [
      for (var i = 0; i < count; i++)
        PricePoint(
          at: start.add(step * i),
          price: count == 1
              ? first
              : first + (last - first) * (i / (count - 1)),
        ),
    ],
  );
}

/// Pumps the screen with [histories] behind the range control.
///
/// A range with no entry stays in its loading state, which is what a test
/// that only cares about one range wants.
Future<void> _pumpTrend(
  WidgetTester tester, {
  Map<PriceRange, PriceHistory> histories = const {},
  DateTime? now,
  Locale locale = const Locale('en'),
  Object? failure,
  MoneyDisplay? money,
}) => pumpApp(
  tester,
  child: const PriceScreen(),
  locale: locale,
  now: now ?? _historyFresh,
  overrides: [
    priceLiveProvider.overrideWith(_oneTick),
    marketProvider.overrideWith(asyncData(_snapshot())),
    historyProvider.overrideWith((ref, range) async {
      if (failure != null) throw failure;
      final history = histories[range];
      if (history == null) return Completer<PriceHistory>().future;
      return history;
    }),
    if (money != null) moneyDisplayProvider.overrideWithValue(money),
  ],
);

/// The movement statement, which is the first on the screen.
///
/// The two market statements below it read a different document with a
/// different stamp, so a screen-wide assertion about an age or a verdict
/// would be answered by the wrong one.
final Finder _movement = find.byType(Statement).first;

/// The text of the start-of-series label under the chart.
String _startLabel(WidgetTester tester) {
  final labels = tester
      .widgetList<Text>(
        find.descendant(
          of: find.byType(PriceTrendChart),
          matching: find.byType(Text),
        ),
      )
      .map((text) => text.data)
      .whereType<String>()
      .toList();
  // Title, point count, start, "NOW" — the start is the one before last.
  return labels[labels.length - 2];
}

void _trendTests() {
  group('movement', () {
    testWidgets('states which way the price went and over how long', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
      );
      await tester.pumpAndSettle();

      // 63,474.26 to 77,226.77 over 29 d 23 h — a gain of 21.7 % well
      // outside the 5 % band.
      expect(find.text('MARKET MOVEMENT'), findsOneWidget);
      expect(find.text('Rising'), findsOneWidget);
      expect(find.text('UPWARD'), findsOneWidget);
      expect(find.text('+21.7 %'), findsOneWidget);
      expect(find.text('over 30 days'), findsOneWidget);
    });

    testWidgets('the figure is read by its verdict, not by a tinted block', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
      );
      await tester.pumpAndSettle();

      // The insight slot stays empty wherever a verdict stands. "+21.7 %"
      // is not a bare number for it: the word above it, the badge beside
      // it and the unit under it are what read it, and a third tinted
      // block down this screen is what the price design decided against.
      expect(_statementPills(), findsNothing);
      expect(find.text('Rising'), findsOneWidget);
      expect(find.text('UPWARD'), findsOneWidget);
      expect(find.text('+21.7 %'), findsOneWidget);
      expect(find.text('over 30 days'), findsOneWidget);
    });

    testWidgets('the curve is the evidence, counted from the series', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
      );
      await tester.pumpAndSettle();

      expect(find.byType(PriceTrendChart), findsOneWidget);
      expect(find.text('PRICE HISTORY'), findsOneWidget);
      // 721 today, and a different number tomorrow: the count is read off
      // the series, never from a per-range constant.
      expect(find.text('721 POINTS'), findsOneWidget);
      expect(find.text('NOW'), findsOneWidget);
      expect(
        tester.widget<PriceTrendChart>(find.byType(PriceTrendChart)).tone,
        TrendChartTone.current,
      );
    });

    testWidgets('a fresh series carries the live dot and no age hint', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: _movement,
          matching: find.textContaining('NO UPDATE SINCE'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: _movement, matching: find.byType(LiveDot)),
        findsWidgets,
      );
    });

    testWidgets('the explanation says which two points were measured', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
      );
      await tester.pumpAndSettle();

      final triggers = tester.widgetList<InfoTrigger>(find.byType(InfoTrigger));
      expect(
        triggers.map((trigger) => trigger.label),
        contains(startsWith('The change measures the first against')),
      );
    });
  });

  group('range', () {
    testWidgets('all six ranges are offered, ALL last', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
      );
      await tester.pumpAndSettle();

      for (final label in <String>['1D', '1W', '1M', '3M', '1Y', 'ALL']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(
        tester
            .widget<AppSegmentedControl<PriceRange>>(
              find.byType(AppSegmentedControl<PriceRange>),
            )
            .segments,
        hasLength(PriceRange.values.length),
      );
    });

    testWidgets('in German the strip reads MAX last, and MAX selects the '
        'whole series', (tester) async {
      // An English ALL stood out in an otherwise German strip (#231). Only
      // the label changes: the range behind it is still the one whose CDN
      // file is history-ALL.json.
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        locale: const Locale('de'),
        histories: {PriceRange.oneMonth: _capture('1M')},
      );
      await tester.pumpAndSettle();

      AppSegmentedControl<PriceRange> control() =>
          tester.widget<AppSegmentedControl<PriceRange>>(
            find.byType(AppSegmentedControl<PriceRange>),
          );

      expect(control().segments.map((segment) => segment.label), <String>[
        '1T',
        '1W',
        '1M',
        '3M',
        '1J',
        'MAX',
      ]);

      await tester.tap(find.text('MAX'));
      await tester.pump();

      expect(control().selected, PriceRange.all);
      expect(PriceRange.all.key, 'ALL');
    });

    testWidgets('the statement changes with the tab, not just the curve', (
      tester,
    ) async {
      // The point of the whole slice: 1W and 1M do not read the same
      // sentence. If they did, the control would be decoration.
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {
          PriceRange.oneWeek: _capture('1W'),
          PriceRange.oneMonth: _capture('1M'),
        },
      );
      await tester.pumpAndSettle();

      expect(find.text('Rising'), findsOneWidget);
      expect(find.text('+21.7 %'), findsOneWidget);
      expect(find.text('721 POINTS'), findsOneWidget);

      await tester.tap(find.text('1W'));
      await tester.pumpAndSettle();

      // −5.51 % is past the band, so the same screen now says the
      // opposite word — and the sentence, the badge and the point count
      // move with it.
      expect(find.text('Falling'), findsOneWidget);
      expect(find.text('DOWNWARD'), findsOneWidget);
      expect(find.text('−5.5 %'), findsOneWidget);
      expect(find.text('over 7 days'), findsOneWidget);
      expect(find.text('169 POINTS'), findsOneWidget);
      expect(find.text('Rising'), findsNothing);
      expect(find.text('UPWARD'), findsNothing);
    });

    testWidgets('a selected range survives leaving the screen and coming '
        'back', (tester) async {
      // Local widget state would reset here, which is not what picking a
      // range means.
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {
          PriceRange.oneWeek: _capture('1W'),
          PriceRange.oneMonth: _capture('1M'),
        },
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('1W'));
      await tester.pumpAndSettle();
      expect(find.text('Falling'), findsOneWidget);

      // The screen is rebuilt from scratch; the scope, and the choice in
      // it, are not.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await _pumpTrend(
        tester,
        histories: {
          PriceRange.oneWeek: _capture('1W'),
          PriceRange.oneMonth: _capture('1M'),
        },
      );
      await tester.pumpAndSettle();

      expect(find.text('1M'), findsOneWidget, reason: 'the strip is back');
    });

    testWidgets('the strip is one full-width row of compact options', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
      );
      await tester.pumpAndSettle();

      final control = tester.widget<AppSegmentedControl<PriceRange>>(
        find.byType(AppSegmentedControl<PriceRange>),
      );
      expect(control.density, SegmentedDensity.compact);
      expect(control.block, isTrue);
    });

    testWidgets('the start label says as much of the start as the range '
        'needs', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {
          // Constructed: only the spacing and the length matter here.
          PriceRange.oneDay: _constructed(
            count: 288,
            step: const Duration(minutes: 5),
          ),
          PriceRange.oneMonth: _capture('1M'),
          PriceRange.oneYear: _constructed(
            count: 366,
            step: const Duration(days: 1),
          ),
        },
      );
      await tester.pumpAndSettle();

      // A month: a day and a month place it. The exact date depends on
      // the zone the test runs in, so this asserts the shape.
      expect(_startLabel(tester), matches(RegExp(r'^[A-Z]{3} \d{1,2}$')));

      await tester.tap(find.text('1D'));
      await tester.pumpAndSettle();
      expect(
        _startLabel(tester),
        contains(':'),
        reason: 'a day needs the time',
      );

      await tester.tap(find.text('1Y'));
      await tester.pumpAndSettle();
      expect(
        _startLabel(tester),
        matches(RegExp(r'^[A-Z]{3} \d{4}$')),
        reason: 'a year needs the year',
      );
    });
  });

  group('flat band', () {
    testWidgets('exactly the band already reads as a direction', (
      tester,
    ) async {
      // The boundary the unit tests fix, seen through the screen: +5.0 %
      // is "Rising", not "Sideways".
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {
          PriceRange.oneMonth: _constructed(count: 60, first: 100, last: 105),
        },
      );
      await tester.pumpAndSettle();

      expect(find.text('Rising'), findsOneWidget);
      expect(find.text('+5.0 %'), findsOneWidget);
    });

    testWidgets('inside the band there is no direction to state', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {
          PriceRange.oneMonth: _constructed(count: 60, first: 100, last: 101),
        },
      );
      await tester.pumpAndSettle();

      expect(find.text('Sideways'), findsOneWidget);
      expect(find.text('NO DIRECTION'), findsOneWidget);
      expect(find.text('+1.0 %'), findsOneWidget);
    });

    testWidgets('a change of nothing takes no sign', (tester) async {
      // "+0.0 %" and "−0.0 %" both claim a direction the figure does not
      // have.
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {
          PriceRange.oneMonth: _constructed(count: 60, first: 100, last: 100),
        },
      );
      await tester.pumpAndSettle();

      expect(find.text('0.0 %'), findsOneWidget);
      expect(find.text('+0.0 %'), findsNothing);
      expect(find.text('−0.0 %'), findsNothing);
    });
  });

  group('stale', () {
    testWidgets('past the threshold it says how old it is and keeps the '
        'figures', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
        now: DateTime.utc(2026, 9, 10, 20, 31),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: _movement,
          matching: find.textContaining('NO UPDATE SINCE'),
        ),
        findsOneWidget,
      );
      expect(find.text('Rising'), findsOneWidget, reason: 'the verdict stays');
      expect(find.text('+21.7 %'), findsOneWidget, reason: 'the figure stays');
    });

    testWidgets('the curve drops to neutral when it is no longer now', (
      tester,
    ) async {
      // The last point of an aged series is not "now" any more, and the
      // live price in the hero is newer than it. The accent belongs to
      // the current reading.
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
        now: DateTime.utc(2026, 9, 10, 20, 31),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<PriceTrendChart>(find.byType(PriceTrendChart)).tone,
        TrendChartTone.aged,
      );
    });
  });

  group('short series', () {
    testWidgets('says what it has instead of drawing a direction', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _constructed(count: 3)},
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('SERIES INCOMPLETE · 3 OF 30 POINTS'),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _movement, matching: find.byType(StatementVerdict)),
        findsNothing,
        reason: 'no direction to state, so no verdict line',
      );
      expect(find.text('Rising'), findsNothing);
      expect(find.text('Sideways'), findsNothing);
      expect(find.text('Falling'), findsNothing);
      // The one state that keeps the block: with no verdict and no
      // figure, nothing else says why nothing is being claimed.
      expect(_statementPills(), findsOneWidget);
      expect(find.textContaining('Only 3 of 30 points'), findsOneWidget);
    });

    testWidgets('the points are drawn as points, not as a trend', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _constructed(count: 3)},
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<PriceTrendChart>(find.byType(PriceTrendChart)).tone,
        TrendChartTone.sparse,
      );
      expect(find.text('3 POINTS'), findsOneWidget);
    });

    testWidgets('the other ranges stay selectable', (tester) async {
      // A strip that vanished on the one short range would strand the
      // reader on it.
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {
          PriceRange.oneMonth: _constructed(count: 3),
          PriceRange.oneWeek: _capture('1W'),
        },
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppSegmentedControl<PriceRange>), findsOneWidget);

      await tester.tap(find.text('1W'));
      await tester.pumpAndSettle();

      expect(find.text('Falling'), findsOneWidget);
      expect(find.textContaining('SERIES INCOMPLETE'), findsNothing);
    });

    testWidgets('one point short of the minimum is still short', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {
          PriceRange.oneMonth: _constructed(
            count: PriceTrend.minPoints - 1,
            first: 100,
            last: 200,
          ),
        },
      );
      await tester.pumpAndSettle();

      expect(find.text('Rising'), findsNothing);
      expect(find.textContaining('SERIES INCOMPLETE'), findsOneWidget);
    });
  });

  group('empty series', () {
    testWidgets('drops the card rather than drawing an empty frame', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _constructed(count: 0)},
      );
      await tester.pumpAndSettle();

      expect(find.byType(PriceTrendChart), findsNothing);
      expect(find.text('NO POINTS FOR THIS RANGE'), findsOneWidget);
      expect(
        find.textContaining('Nothing has been published for this range'),
        findsOneWidget,
      );
      // No dash, no zero, no empty outline.
      expect(find.text('—'), findsNothing);
      expect(find.text('0 POINTS'), findsNothing);
    });

    testWidgets('the range strip stays', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _constructed(count: 0)},
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppSegmentedControl<PriceRange>), findsOneWidget);
    });
  });

  group('loading', () {
    testWidgets('holds the chart height without printing a figure', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      // No entry for any range: every one stays in flight.
      await _pumpTrend(tester);
      await tester.pump();

      expect(find.text('LOADING THE HISTORY…'), findsOneWidget);
      expect(find.byType(PriceTrendChart), findsNothing);
      expect(_statementPills(), findsNothing);
      expect(
        find.descendant(of: _movement, matching: find.byType(StatementVerdict)),
        findsNothing,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is LoadingSkeleton &&
              widget.height == PriceTrendChart.compactHeight,
        ),
        findsOneWidget,
        reason: 'the skeleton is as tall as the curve will be',
      );
    });

    testWidgets('the range strip stays put while a range loads', (
      tester,
    ) async {
      // It is driven by the reader's choice, not by the payload. A
      // control that vanished on every tap would flicker once per switch.
      useView(tester, TestView.tallPhone);
      await _pumpTrend(tester);
      await tester.pump();

      expect(find.byType(AppSegmentedControl<PriceRange>), findsOneWidget);
    });
  });

  group('error', () {
    testWidgets('names what still works and offers a retry', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(tester, failure: Exception('CDN unreachable'));
      await tester.pumpAndSettle();

      expect(find.text('History unreachable'), findsOneWidget);
      expect(
        find.textContaining('The published history could not be reached'),
        findsOneWidget,
      );
      expect(find.text('TRY AGAIN'), findsWidgets);
      // A different source, and unaffected.
      expect(find.textContaining(r'$96,442.50'), findsOneWidget);
    });

    testWidgets('the statement and its range strip go together', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(tester, failure: Exception('CDN unreachable'));
      await tester.pumpAndSettle();

      expect(find.byType(AppSegmentedControl<PriceRange>), findsNothing);
      expect(find.byType(PriceTrendChart), findsNothing);
    });

    testWidgets('a failing history leaves the two market statements alone', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(tester, failure: Exception('CDN unreachable'));
      await tester.pumpAndSettle();

      expect(find.text('Below the high'), findsOneWidget);
      expect(find.text('Dominant'), findsOneWidget);
    });
  });

  group('localisation', () {
    testWidgets('renders German range labels and German decimals', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
        locale: const Locale('de'),
      );
      await tester.pumpAndSettle();

      // Day and year abbreviate differently in German — the reason these
      // are keys rather than literals.
      expect(find.text('1T'), findsOneWidget);
      expect(find.text('1J'), findsOneWidget);
      expect(find.text('1D'), findsNothing);
      expect(find.text('MARKTENTWICKLUNG'), findsOneWidget);
      expect(find.text('Steigend'), findsOneWidget);
      expect(find.text('+21,7 %'), findsOneWidget);
      expect(find.text('über 30 Tage'), findsOneWidget);
      expect(_statementPills(), findsNothing);
    });

    testWidgets('the shortest range is said in hours, not in one day', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {
          PriceRange.oneDay: _constructed(
            count: 288,
            step: const Duration(minutes: 5),
            first: 100,
            last: 99,
          ),
        },
        locale: const Locale('de'),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('1T'));
      await tester.pumpAndSettle();

      expect(find.text('über 24 Stunden'), findsOneWidget);
    });
  });

  group('rebuilds', () {
    testWidgets('a price tick does not rebuild the curve', (tester) async {
      // The hero updates whenever the socket speaks. The movement section
      // reads neither the socket nor the market payload, and it is a
      // `const` child of the screen so that the element for it — and the
      // 721-point chart under it — is left alone when they change.
      useView(tester, TestView.tallPhone);
      final ticks = StreamController<PriceTick>();
      addTearDown(ticks.close);

      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: _historyFresh,
        overrides: [
          priceLiveProvider.overrideWith((ref) => ticks.stream),
          marketProvider.overrideWith(asyncData(_snapshot())),
          historyProvider.overrideWith((ref, range) async => _capture('1M')),
        ],
      );
      ticks.add(_tick);
      await tester.pumpAndSettle();

      final before = tester.element(find.byType(PriceTrendChart));

      ticks.add(
        PriceTick(
          symbol: 'BTCUSDT',
          price: 96500,
          observedAt: DateTime.utc(2026, 5, 14, 14, 33),
          source: PriceSource.binance,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining(r'$96,500.00'), findsOneWidget);
      expect(
        tester.element(find.byType(PriceTrendChart)),
        same(before),
        reason: 'the same element — the chart was not rebuilt',
      );
    });
  });

  group('narrow viewport', () {
    testWidgets('lays out on a 390 px phone without overflowing', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('gives the curve more height on a desktop frame', (
      tester,
    ) async {
      useView(tester, TestView.tallDesktop);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        PriceTrendChart.heightFor(TestView.tallDesktop.width),
        PriceTrendChart.wideHeight,
      );
    });
  });
}

// -- Currency and sats ------------------------------------------------------

/// The rate the CDN published on 10 September 2026, 16:15 UTC.
FxRates _fxAt(String fetchedAt) => FxRates.fromJson(<String, dynamic>{
  '_meta': <String, dynamic>{
    'fetchedAt': fetchedAt,
    'currencies': const <String>['EUR', 'USD'],
  },
  'USD': const <String, dynamic>{'EUR': 0.86088154, 'USD': 1},
});

/// Half past eight in the evening of the day the rate was published.
final DateTime _sameDay = DateTime.utc(2026, 9, 10, 20, 30);

/// Pumps the screen with the display currency already resolved.
///
/// The screen reads one provider for this, so the four states are set by
/// overriding that one rather than by driving the settings box and the CDN
/// into each combination — `money_display_provider_test.dart` is where the
/// two are put together.
Future<void> _pumpMoney(
  WidgetTester tester,
  MoneyDisplay money, {
  DateTime? now,
  Locale locale = const Locale('en'),
  bool withPrice = true,
}) => pumpApp(
  tester,
  child: const PriceScreen(),
  locale: locale,
  now: now ?? _sameDay,
  overrides: [
    if (withPrice) priceLiveProvider.overrideWith(_oneTick),
    marketProvider.overrideWith(asyncData(_snapshot())),
    moneyDisplayProvider.overrideWithValue(money),
  ],
);

MoneyDisplay _inEuros({String fetchedAt = '2026-09-10T16:15:46+00:00'}) =>
    MoneyDisplay.resolve(
      wanted: 'EUR',
      rates: _fxAt(fetchedAt),
      isLoading: false,
    );

void _currencyTests() {
  group('currency', () {
    testWidgets('every amount reads in the currency that was picked', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(tester, _inEuros());
      await tester.pumpAndSettle();

      // The hero, the record it is measured against and the market
      // capitalisation: three figures, one unit, one rate.
      expect(find.textContaining('€83,025.57'), findsOneWidget);
      expect(find.text('€108,539.94'), findsOneWidget);
      expect(find.textContaining('€1.36T'), findsOneWidget);
      expect(
        find.textContaining(r'$'),
        findsNothing,
        reason: 'a dollar left on the screen is a figure that did not convert',
      );
    });

    testWidgets('the percentages are unitless and do not move', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(tester, _inEuros());
      await tester.pumpAndSettle();

      // The distance to the high and the market share are ratios. Reading
      // them in euros would be the same number with a wrong label on it.
      expect(find.text('23.5'), findsOneWidget);
      expect(find.text('58.4'), findsOneWidget);
    });

    testWidgets('the pill names the unit the figures are in', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(tester, _inEuros());
      await tester.pumpAndSettle();

      expect(find.text('EUR / BTC'), findsOneWidget);
    });

    testWidgets('the pill opens the picker', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(tester, _inEuros());
      await tester.pumpAndSettle();

      await tester.tap(find.text('EUR / BTC'));
      await tester.pumpAndSettle();

      expect(find.byType(CurrencyPickerSheet), findsOneWidget);
    });

    testWidgets('the source currency says why there was nothing to convert', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(
        tester,
        MoneyDisplay.resolve(
          wanted: 'USD',
          rates: _fxAt('2026-09-10T16:15:46+00:00'),
          isLoading: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('USD / BTC'), findsOneWidget);
      final origin = _origin(tester);
      expect(origin.category, 'Source');
      expect(
        origin.text,
        'The price comes from the BTC/USDT market on Binance. USDT is pegged '
        'to the US dollar and shown as USD, so no conversion is needed.',
      );
      expect(origin.tone, StatementTone.neutral);
      expect(
        _heroNotices(),
        findsNothing,
        reason: 'nothing is wrong — the sentence says it all',
      );
    });

    testWidgets('a dollar market in dollars only names the market', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: _fourMinutesOn,
        overrides: [
          priceLiveProvider.overrideWith(_emit(_mempoolTick)),
          marketProvider.overrideWith(asyncData(_snapshot())),
          moneyDisplayProvider.overrideWithValue(
            MoneyDisplay.resolve(wanted: 'USD', rates: null, isLoading: false),
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(
        _origin(tester).text,
        'The price comes from the BTC/USD market on mempool.space.',
      );
    });

    testWidgets('without a rate the figures stay in the source currency', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(
        tester,
        MoneyDisplay.resolve(wanted: 'EUR', rates: null, isLoading: false),
      );
      await tester.pumpAndSettle();

      // Never euro figures under a dollar sign, and never the other way
      // round: the pill follows the amounts down to the source currency.
      expect(find.textContaining(r'$96,442.50'), findsOneWidget);
      expect(find.text('USD / BTC'), findsOneWidget);
      expect(find.text('CONVERSION UNAVAILABLE · SHOWING USD'), findsOneWidget);
      expect(
        _noticeTone(tester, 'CONVERSION UNAVAILABLE · SHOWING USD'),
        AppColors.darkOnSurface,
        reason: 'the reader asked for euros and is not getting them',
      );
      expect(find.textContaining('€'), findsNothing);
      // The sentence still names the market, and claims nothing about a
      // conversion — the amber notice above it carries that.
      expect(
        _origin(tester).text,
        'The price comes from the BTC/USDT market on Binance.',
      );
    });

    testWidgets('a rate still on its way prints no amount at all', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(
        tester,
        MoneyDisplay.resolve(wanted: 'EUR', rates: null, isLoading: true),
      );
      await tester.pumpAndSettle();

      // Dollars under a euro heading would be the wrong number, and a
      // failure notice would be untrue while the fetch is still running.
      expect(find.textContaining('96,442.50'), findsNothing);
      expect(find.byType(LoadingSkeleton), findsWidgets);
      expect(find.text('CONVERSION UNAVAILABLE · SHOWING USD'), findsNothing);
      expect(
        find.textContaining('126,080'),
        findsNothing,
        reason: 'the amount row waits with the hero rather than half-filling',
      );
      expect(
        find.descendant(
          of: find.byType(PriceHero),
          matching: find.byType(InsightPill),
        ),
        findsNothing,
        reason: 'no amount on screen, so nothing to explain',
      );
    });
  });

  group('the conversion sentence', () {
    testWidgets('names the market, the currency and the date of the rate', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(tester, _inEuros());
      await tester.pumpAndSettle();

      final origin = _origin(tester);
      expect(origin.category, 'Conversion');
      expect(origin.tone, StatementTone.neutral);
      expect(
        origin.text,
        'The price comes from the BTC/USDT market on Binance and is converted '
        "into EUR with the European Central Bank's reference rates of "
        'September 10, 2026.',
      );
    });

    testWidgets('no second timestamp: a current rate carries no pill', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(tester, _inEuros());
      await tester.pumpAndSettle();

      expect(_heroNotices(), findsNothing);
      expect(find.textContaining('ECB RATE'), findsNothing);
      expect(find.textContaining('UTC'), findsNothing);
    });

    testWidgets('an older rate names the weekday that explains the gap', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      // Friday's rate, read on the Sunday. Normal, and the weekday is
      // what says why there is no newer one.
      await _pumpMoney(
        tester,
        _inEuros(fetchedAt: '2026-09-11T16:15:46+00:00'),
        now: DateTime.utc(2026, 9, 13, 11),
      );
      await tester.pumpAndSettle();

      expect(
        _origin(tester).text,
        endsWith('reference rates of Friday, September 11, 2026.'),
      );
      expect(
        _heroNotices(),
        findsNothing,
        reason: 'a weekend is not a missed publication',
      );
    });

    testWidgets('exactly four days has not yet earned the hint', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(
        tester,
        _inEuros(),
        now: DateTime.utc(2026, 9, 14, 16, 15, 46),
      );
      await tester.pumpAndSettle();

      expect(_origin(tester).category, 'Conversion');
      expect(find.textContaining('AMOUNTS MAY DIFFER'), findsNothing);
    });

    testWidgets('past four days the amber notice warns, the sentence still '
        'dates the rate, and the amounts stay', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(tester, _inEuros(), now: DateTime.utc(2026, 9, 15, 20));
      await tester.pumpAndSettle();

      expect(find.text('RATE 5 DAYS OLD · AMOUNTS MAY DIFFER'), findsOneWidget);
      expect(
        _noticeTone(tester, 'RATE 5 DAYS OLD · AMOUNTS MAY DIFFER'),
        AppColors.darkOnSurface,
        reason: 'the ECB skipped a working day — this one is amber',
      );
      expect(
        _origin(tester).text,
        endsWith('reference rates of Thursday, September 10, 2026.'),
      );
      expect(
        find.textContaining('€83,025.57'),
        findsOneWidget,
        reason: 'an old rate qualifies the figures, it does not withdraw them',
      );
    });
  });

  group('the conversion sentence in German', () {
    testWidgets('says the same, and warns when the rate is too old', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(tester, _inEuros(), locale: const Locale('de'));
      await tester.pumpAndSettle();

      final origin = _origin(tester);
      expect(origin.category, 'Umrechnung');
      expect(
        origin.text,
        'Der Kurs stammt aus dem Markt BTC/USDT bei Binance und wird mit den '
        'Referenzkursen der Europäischen Zentralbank vom 10. September 2026 '
        'in EUR umgerechnet.',
      );

      await _pumpMoney(
        tester,
        _inEuros(),
        now: DateTime.utc(2026, 9, 15, 20),
        locale: const Locale('de'),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('KURS 5 TAGE ALT · BETRÄGE KÖNNEN ABWEICHEN'),
        findsOneWidget,
      );
    });

    testWidgets('says why USDT needs no conversion', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(
        tester,
        MoneyDisplay.resolve(wanted: 'USD', rates: null, isLoading: false),
        locale: const Locale('de'),
      );
      await tester.pumpAndSettle();

      final origin = _origin(tester);
      expect(origin.category, 'Herkunft');
      expect(origin.text, contains('USDT ist an den US-Dollar gekoppelt'));
    });

    testWidgets('names the fallback in German too', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(
        tester,
        MoneyDisplay.resolve(wanted: 'EUR', rates: null, isLoading: false),
        locale: const Locale('de'),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('UMRECHNUNG NICHT VERFÜGBAR · ANZEIGE IN USD'),
        findsOneWidget,
      );
      expect(
        _origin(tester).text,
        'Der Kurs stammt aus dem Markt BTC/USDT bei Binance.',
      );
    });
  });

  group('sats', () {
    testWidgets('the price is read back in sats per unit', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(
        tester,
        MoneyDisplay.resolve(wanted: 'USD', rates: null, isLoading: false),
      );
      await tester.pumpAndSettle();

      // 100,000,000 sats divided by $96,442.50 a bitcoin.
      expect(find.text(r'1 $ = 1,037 sats'), findsOneWidget);
    });

    testWidgets('it follows the currency the price is shown in', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(tester, _inEuros());
      await tester.pumpAndSettle();

      expect(find.text('1 € = 1,204 sats'), findsOneWidget);
    });

    testWidgets('it stays through the fallback to the source currency', (
      tester,
    ) async {
      // It is computed from the price on screen, not from the ECB rate,
      // so losing the rate costs the conversion and not this line.
      useView(tester, TestView.tallPhone);
      await _pumpMoney(
        tester,
        MoneyDisplay.resolve(wanted: 'EUR', rates: null, isLoading: false),
      );
      await tester.pumpAndSettle();

      expect(find.text(r'1 $ = 1,037 sats'), findsOneWidget);
    });

    testWidgets('without a price there is nothing to read back', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(
        tester,
        MoneyDisplay.resolve(wanted: 'USD', rates: null, isLoading: false),
        withPrice: false,
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('sats'), findsNothing);
    });

    testWidgets('German groups the figure its own way', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpMoney(
        tester,
        MoneyDisplay.resolve(wanted: 'USD', rates: null, isLoading: false),
        locale: const Locale('de'),
      );
      await tester.pumpAndSettle();

      expect(find.text(r'1 $ = 1.037 sats'), findsOneWidget);
    });
  });
}

/// The colour one notice sets its text in.
///
/// Which of the two tones a notice carries, asked of the notice itself.
/// Counting alert glyphs on the screen would answer a different question:
/// three statements sit here and each can qualify its own figures, so the
/// glyphs are not this notice's to count.
Color? _noticeTone(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

/// The insight pills of the statements below the live price — the hero's
/// own sentence (#229) is not theirs to count.
Finder _statementPills() => find.byElementPredicate(
  (element) =>
      element.widget is InsightPill &&
      element.findAncestorWidgetOfExactType<PriceHero>() == null,
);

/// The sentence under the live price.
InsightPill _origin(WidgetTester tester) => tester.widget(
  find.descendant(
    of: find.byType(PriceHero),
    matching: find.byType(InsightPill),
  ),
);

/// The notices inside the live price — the market statements below it
/// carry their own, which are not this block's to count.
Finder _heroNotices() => find.descendant(
  of: find.byType(PriceHero),
  matching: find.byType(NoticePill),
);

// -- The ALL range ------------------------------------------------------------

/// history-ALL.json as the CDN served it on 2026-12-08 at 21:29:37 UTC.
PriceHistory _allCapture() =>
    PriceHistory.fromJson(loadJsonFixture('history-ALL.json'));

/// Ten hours after the capture: current for a document written once a day,
/// and long past the 45 minutes of the fast ranges.
final DateTime _allFresh = DateTime.utc(2026, 12, 9, 7, 30);

/// Pumps the screen on the ALL range with [money] as the display.
///
/// The range is selected by tapping it, as the reader does: the default is
/// the month, and the selection is the reader's to make.
Future<void> _pumpAll(
  WidgetTester tester, {
  PriceHistory? history,
  MoneyDisplay? money,
  DateTime? now,
  Locale locale = const Locale('en'),
}) async {
  await pumpApp(
    tester,
    child: const PriceScreen(),
    locale: locale,
    now: now ?? _allFresh,
    overrides: [
      priceLiveProvider.overrideWith(_oneTick),
      marketProvider.overrideWith(asyncData(_snapshot())),
      historyProvider.overrideWith((ref, range) async {
        if (range == PriceRange.all) return history ?? _allCapture();
        return Completer<PriceHistory>().future;
      }),
      moneyDisplayProvider.overrideWithValue(
        money ??
            MoneyDisplay.resolve(wanted: 'USD', rates: null, isLoading: false),
      ),
    ],
  );
  await tester.pumpAndSettle();
  // The label follows the locale — ALL in English, MAX in German (#231).
  await tester.tap(find.text(lookupAppL10n(locale).priceRangeAll));
  await tester.pumpAndSettle();
}

/// The texts inside the trend chart, in tree order.
List<String> _chartTexts(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byType(PriceTrendChart),
        matching: find.byType(Text),
      ),
    )
    .map((text) => text.data)
    .whereType<String>()
    .toList();

void _allRangeTests() {
  group('ALL', () {
    testWidgets('states the change in percent over the measured days, like '
        'every other range', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpAll(tester);

      // $0.08584 in the week of 2010-07-19 to $47,461 in the week of
      // 2026-12-07: +55,289,974.6 %, written whole from 1,000 % on (#228),
      // over a span grouped like any other figure.
      expect(find.text('Rising'), findsOneWidget);
      expect(find.text('UPWARD'), findsOneWidget);
      expect(find.text('+55,289,975 %'), findsOneWidget);
      expect(find.text('over 5,987 days'), findsOneWidget);
      // The two amounts it used to state are gone with their key.
      expect(find.text(r'$47,461.00'), findsNothing);
      expect(find.textContaining('since Jul'), findsNothing);
    });

    testWidgets('the whole-percent figure carries its span on a line of its '
        'own', (tester) async {
      // Beside "+55,289,975 %" the span would wrap to a column of words
      // on a phone.
      useView(tester, TestView.tallPhone);
      await _pumpAll(tester);

      final figure = find.ancestor(
        of: find.text('+55,289,975 %'),
        matching: find.byType(StatementFigure),
      );
      expect(tester.widget<StatementFigure>(figure).unitBelow, isTrue);
      expect(
        tester.getTopLeft(find.text('over 5,987 days')).dy,
        greaterThan(tester.getTopLeft(find.text('+55,289,975 %')).dy),
      );
    });

    testWidgets('the curve is 856 weekly closes on a log scale', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpAll(tester);

      final texts = _chartTexts(tester);
      expect(texts, contains('PRICE HISTORY · LOG SCALE'));
      expect(texts, contains('856 WEEKLY CLOSES'));
      expect(texts, contains('JUL 2010'));
      expect(texts, contains('NOW'));
    });

    testWidgets('gridlines sit at powers of ten and are labelled in money', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpAll(tester);

      final data = tester.widget<LineChart>(find.byType(LineChart)).data;
      expect(data.extraLinesData.horizontalLines.map((line) => line.y), [
        -1.0,
        0.0,
        1.0,
        2.0,
        3.0,
        4.0,
        5.0,
      ]);
      final texts = _chartTexts(tester);
      for (final label in [
        r'$0.10',
        r'$1.00',
        r'$10.00',
        r'$100',
        r'$1K',
        r'$10K',
        r'$100K',
      ]) {
        expect(texts, contains(label), reason: label);
      }
      // Never an exponent, and nothing outside the series' range.
      expect(texts.where((text) => text.contains('^')), isEmpty);
      expect(texts, isNot(contains(r'$0.01')));
      expect(texts, isNot(contains(r'$1M')));
    });

    testWidgets('the 2010 start and today both stand clear of the axis '
        'floor', (tester) async {
      // The test the maintainer asked for (#215, decision 3): on a linear
      // axis the 2010 start would lie on the floor, indistinguishable from
      // zero. On this one it has a height of its own.
      useView(tester, TestView.tallPhone);
      await _pumpAll(tester);

      final chart = find.byType(LineChart);
      final data = tester.widget<LineChart>(chart).data;
      final spots = data.lineBarsData.single.spots;
      final height = tester.getSize(chart).height;
      double abovePx(FlSpot spot) =>
          (spot.y - data.minY) / (data.maxY - data.minY) * height;

      // The plotted values are the logarithms of the real prices.
      expect(spots.first.y, closeTo(LogPriceAxis.toLog(0.08584)!, 1e-9));
      expect(spots.last.y, closeTo(LogPriceAxis.toLog(47461)!, 1e-9));

      expect(abovePx(spots.first), greaterThan(12));
      expect(abovePx(spots.last), greaterThan(abovePx(spots.first) + 80));
      expect(abovePx(spots.last), lessThan(height - 4));
    });

    testWidgets('a daily document says so instead of pulsing live', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpAll(tester);

      expect(
        find.descendant(
          of: _movement,
          matching: find.textContaining('10 H AGO · UPDATED DAILY'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.descendant(
            of: _movement,
            matching: find.byType(StatementCategory),
          ),
          matching: find.byType(LiveDot),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: _movement,
          matching: find.textContaining('NO UPDATE SINCE'),
        ),
        findsNothing,
        reason: 'ten hours is on time for a daily file',
      );
      expect(
        tester.widget<PriceTrendChart>(find.byType(PriceTrendChart)).tone,
        TrendChartTone.current,
      );
    });

    testWidgets('past 26 hours it says how old it is, and the curve greys', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpAll(tester, now: DateTime.utc(2026, 12, 10, 0));

      expect(
        find.descendant(
          of: _movement,
          matching: find.textContaining('NO UPDATE SINCE'),
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<PriceTrendChart>(find.byType(PriceTrendChart)).tone,
        TrendChartTone.aged,
      );
      // 26 h 30 min: stale, not yet the alert glyph of a missed second day.
      expect(
        find.descendant(
          of: find.descendant(of: _movement, matching: find.byType(NoticePill)),
          matching: find.byType(BrandIcon),
        ),
        findsNothing,
      );
    });

    testWidgets('past 48 hours the notice gains the alert glyph', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpAll(tester, now: DateTime.utc(2026, 12, 10, 22));

      expect(
        find.descendant(
          of: find.descendant(of: _movement, matching: find.byType(NoticePill)),
          matching: find.byType(BrandIcon),
        ),
        findsOneWidget,
      );
    });

    testWidgets('in euros the amounts and the gridlines are converted '
        'before the log', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpAll(tester, money: _inEuros());

      // A change in percent is the same in every currency: the rate
      // cancels out of the quotient.
      expect(find.text('+55,289,975 %'), findsOneWidget);

      final data = tester.widget<LineChart>(find.byType(LineChart)).data;
      final spots = data.lineBarsData.single.spots;
      expect(
        spots.first.y,
        closeTo(LogPriceAxis.toLog(0.08584 * 0.86088154)!, 1e-9),
      );
      final texts = _chartTexts(tester);
      expect(texts, containsAll(<String>['€0.10', '€100K']));
      expect(texts.where((text) => text.contains(r'$')), isEmpty);
    });

    testWidgets('in German the copy and the amounts follow the locale', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpAll(tester, money: _inEuros(), locale: const Locale('de'));

      expect(find.text('+55.289.975 %'), findsOneWidget);
      expect(find.text('über 5.987 Tage'), findsOneWidget);
      final texts = _chartTexts(tester);
      expect(texts, contains('KURSVERLAUF · LOG. SKALA'));
      // Grouped like every other German figure, never `100000 €` (#256).
      expect(texts, containsAll(<String>['1.000$_nbsp€', '100.000$_nbsp€']));
      expect(texts, isNot(contains('100000$_nbsp€')));
      expect(texts, contains('856 WOCHENSCHLUSSKURSE'));
      expect(
        find.descendant(
          of: _movement,
          matching: find.textContaining('· TÄGLICH AKTUALISIERT'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the gutter fits the widest gridline label of the locale', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpAll(tester, money: _inEuros(), locale: const Locale('de'));

      // `100.000 €` is the widest label any locale writes for the euro
      // series; a gutter sized for English cuts or wraps it.
      final labels = [
        for (var decade = -1; decade <= 5; decade++)
          LogPriceAxis.tickLabel(decade, locale: 'de', currency: 'EUR'),
      ];
      for (final label in labels) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byType(PriceTrendChart),
            matching: find.text(label),
          ),
        );
        expect(
          paragraph.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(paragraph.size.width + 0.01),
          reason: '$label must fit its gutter',
        );
        expect(
          paragraph.size.height,
          paragraph.getMinIntrinsicHeight(double.infinity),
          reason: '$label must stay on one line',
        );
      }
    });

    testWidgets('while the rates are on their way it waits rather than '
        'draw dollars under a euro symbol', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpAll(
        tester,
        money: MoneyDisplay.resolve(
          wanted: 'EUR',
          rates: null,
          isLoading: true,
        ),
      );

      expect(find.byType(PriceTrendChart), findsNothing);
      expect(find.text('Loading the history…'.toUpperCase()), findsOneWidget);
      expect(find.byType(LoadingSkeleton), findsWidgets);
    });

    testWidgets('a document without a currency labels no gridline', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      final capture = _allCapture();
      await _pumpAll(
        tester,
        history: PriceHistory(
          fetchedAt: capture.fetchedAt,
          points: capture.points,
        ),
      );

      // The verdict and the change stand — a percentage needs no symbol.
      // The axis labels, which would need one nobody published, do not.
      expect(find.text('Rising'), findsOneWidget);
      expect(find.text('+55,289,975 %'), findsOneWidget);
      expect(_chartTexts(tester), isNot(contains(r'$100K')));
      final data = tester.widget<LineChart>(find.byType(LineChart)).data;
      expect(data.extraLinesData.horizontalLines, isNotEmpty);
      expect(data.titlesData.leftTitles.sideTitles.showTitles, isFalse);
    });

    testWidgets('an unreachable document is the shipped error with a retry', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: _allFresh,
        overrides: [
          priceLiveProvider.overrideWith(_oneTick),
          marketProvider.overrideWith(asyncData(_snapshot())),
          historyProvider.overrideWith((ref, range) async {
            if (range == PriceRange.all) throw const FormatException('no');
            return _capture('1M');
          }),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('ALL'));
      await tester.pumpAndSettle();

      expect(find.text('History unreachable'), findsOneWidget);
      expect(find.text('TRY AGAIN'), findsWidgets);
    });
  });
}

// -- The linear ranges' axis (#228) ------------------------------------------

/// All six captures, each behind its own range.
Map<PriceRange, PriceHistory> _allCaptures() => {
  for (final range in PriceRange.values)
    range: range == PriceRange.all ? _allCapture() : _capture(range.key),
};

/// What `intl` sets between a German amount and its symbol.
const String _nbsp = '\u00a0';

void _linearAxisTests() {
  group('every range', () {
    testWidgets('states a signed percentage over its measured span', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(tester, histories: _allCaptures(), now: _allFresh);
      await tester.pumpAndSettle();

      // The captures as the CDN served them: the change from the first to
      // the last point, and the span between the two, rounded.
      const expected = {
        '1D': ('+2.2 %', 'over 24 hours'),
        '1W': ('−5.5 %', 'over 7 days'),
        '1M': ('+21.7 %', 'over 30 days'),
        '3M': ('−22.6 %', 'over 90 days'),
        '1Y': ('−29.3 %', 'over 365 days'),
        'ALL': ('+55,289,975 %', 'over 5,987 days'),
      };
      for (final MapEntry(key: label, value: (figure, span))
          in expected.entries) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: _movement, matching: find.text(figure)),
          findsOneWidget,
          reason: label,
        );
        expect(
          find.descendant(of: _movement, matching: find.text(span)),
          findsOneWidget,
          reason: label,
        );
      }
    });

    testWidgets('waits while the rates are on their way, on a linear range '
        'too', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
        money: MoneyDisplay.resolve(
          wanted: 'EUR',
          rates: null,
          isLoading: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PriceTrendChart), findsNothing);
      expect(find.text('LOADING THE HISTORY…'), findsOneWidget);
      expect(find.text('+21.7 %'), findsNothing);
    });
  });

  group('linear axis', () {
    testWidgets('the month draws gridlines on round dollar amounts, labelled '
        'in the short form', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
      );
      await tester.pumpAndSettle();

      // 62,575 to 81,731 dollars: four gridlines 5,000 apart.
      final data = tester.widget<LineChart>(find.byType(LineChart)).data;
      expect(data.extraLinesData.horizontalLines.map((line) => line.y), [
        65000.0,
        70000.0,
        75000.0,
        80000.0,
      ]);
      expect(data.titlesData.leftTitles.sideTitles.showTitles, isTrue);
      expect(data.titlesData.leftTitles.sideTitles.interval, 5000);
      final texts = _chartTexts(tester);
      expect(texts, containsAll(<String>[r'$65K', r'$70K', r'$75K', r'$80K']));
      // Linear, so the title does not say otherwise, and the curve is
      // plotted in the amounts themselves.
      expect(texts, contains('PRICE HISTORY'));
      expect(texts, isNot(contains('PRICE HISTORY · LOG SCALE')));
      expect(
        data.lineBarsData.single.spots.first.y,
        closeTo(63474.26282448312, 1e-6),
      );
    });

    testWidgets('in euros the gridlines fall on round euro amounts', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
        money: _inEuros(),
      );
      await tester.pumpAndSettle();

      final data = tester.widget<LineChart>(find.byType(LineChart)).data;
      final spots = data.lineBarsData.single.spots;
      expect(spots.first.y, closeTo(63474.26282448312 * 0.86088154, 1e-6));
      for (final line in data.extraLinesData.horizontalLines) {
        expect(line.y % 1000, 0, reason: '${line.y} is a round amount');
      }
      final texts = _chartTexts(tester);
      expect(texts.where((text) => text.startsWith('€')), isNotEmpty);
      expect(texts.where((text) => text.contains(r'$')), isEmpty);
    });

    testWidgets('every range up to a year labels its gridlines, each one '
        'differently', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: _allCaptures(),
        money: _inEuros(),
        locale: const Locale('de'),
      );
      await tester.pumpAndSettle();

      for (final range in PriceRange.values) {
        if (range == PriceRange.all) continue;
        await tester.tap(find.text(_rangeLabelDe(range)));
        await tester.pumpAndSettle();

        final data = tester.widget<LineChart>(find.byType(LineChart)).data;
        final lines = data.extraLinesData.horizontalLines;
        expect(
          lines.length,
          inInclusiveRange(LinearPriceAxis.minTicks, LinearPriceAxis.maxTicks),
          reason: range.key,
        );
        final labels = _chartTexts(
          tester,
        ).where((text) => text.endsWith('$_nbsp€')).toList();
        expect(labels, hasLength(lines.length), reason: range.key);
        expect(labels.toSet(), hasLength(labels.length), reason: range.key);
        // Below a million German writes the grouped amount (#256).
        expect(
          labels.where((label) => RegExp(r'^\d{4,}').hasMatch(label)),
          isEmpty,
          reason: '${range.key}: $labels',
        );
        expect(
          _chartTexts(tester),
          contains('KURSVERLAUF'),
          reason: '${range.key} is linear',
        );
      }
    });

    testWidgets('the gutter fits the widest gridline label', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pumpTrend(
        tester,
        histories: {PriceRange.oneMonth: _capture('1M')},
        money: _inEuros(),
        locale: const Locale('de'),
      );
      await tester.pumpAndSettle();

      final labels = _chartTexts(
        tester,
      ).where((text) => text.endsWith('$_nbsp€')).toList();
      expect(labels, isNotEmpty);
      for (final label in labels) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byType(PriceTrendChart),
            matching: find.text(label),
          ),
        );
        expect(
          paragraph.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(paragraph.size.width + 0.01),
          reason: '$label must fit its gutter',
        );
        expect(
          paragraph.size.height,
          paragraph.getMinIntrinsicHeight(double.infinity),
          reason: '$label must stay on one line',
        );
      }
    });

    testWidgets('a document without a currency draws its gridlines '
        'unlabelled', (tester) async {
      useView(tester, TestView.tallPhone);
      final capture = _capture('1M');
      await _pumpTrend(
        tester,
        histories: {
          PriceRange.oneMonth: PriceHistory(
            fetchedAt: capture.fetchedAt,
            points: capture.points,
          ),
        },
      );
      await tester.pumpAndSettle();

      final data = tester.widget<LineChart>(find.byType(LineChart)).data;
      expect(data.extraLinesData.horizontalLines, isNotEmpty);
      expect(data.titlesData.leftTitles.sideTitles.showTitles, isFalse);
      expect(_chartTexts(tester), isNot(contains(r'$70K')));
      expect(find.text('+21.7 %'), findsOneWidget);
    });
  });
}

/// The German label of [range] in the range strip.
String _rangeLabelDe(PriceRange range) {
  final l10n = lookupAppL10n(const Locale('de'));
  return switch (range) {
    PriceRange.oneDay => l10n.priceRange1D,
    PriceRange.oneWeek => l10n.priceRange1W,
    PriceRange.oneMonth => l10n.priceRange1M,
    PriceRange.threeMonths => l10n.priceRange3M,
    PriceRange.oneYear => l10n.priceRange1Y,
    PriceRange.all => l10n.priceRangeAll,
  };
}
