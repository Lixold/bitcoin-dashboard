import 'dart:async';

import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/price/data/market_provider.dart';
import 'package:bitcoin_dashboard/features/price/data/price_live_provider.dart';
import 'package:bitcoin_dashboard/features/price/domain/market_snapshot.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_tick.dart';
import 'package:bitcoin_dashboard/features/price/presentation/ath_statement.dart';
import 'package:bitcoin_dashboard/features/price/presentation/price_screen.dart';
import 'package:bitcoin_dashboard/features/price/presentation/volume_statement.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';

/// The payload the CDN served on 2026-11-23 at 20:15:09 UTC — the first
/// capture that carries `volume30d` (#93): 38.6 bn traded against a
/// 31.5 bn mean of 30 days, 22.6 % above it.
Map<String, dynamic> _capture() => loadJsonFixture('market-volume.json');

/// Four minutes after the capture: inside the 45-minute threshold.
final DateTime _fresh = DateTime.utc(2026, 11, 23, 20, 19);

final PriceTick _tick = PriceTick(
  symbol: 'BTCUSDT',
  price: 86000,
  observedAt: DateTime.utc(2026, 11, 23, 20, 18, 30),
  source: PriceSource.binance,
);

Stream<PriceTick> _oneTick(Ref ref) {
  final controller = StreamController<PriceTick>();
  ref.onDispose(controller.close);
  controller.add(_tick);
  return controller.stream;
}

/// The capture with its volume figures replaced — for the bands and the
/// window, which one capture cannot show at once. Everything else stays
/// as the CDN served it.
MarketSnapshot _with({Object? volume24h = _keep, Object? volume30d = _keep}) {
  final json = _capture();
  if (!identical(volume24h, _keep)) json['volume24h'] = volume24h;
  if (!identical(volume30d, _keep)) json['volume30d'] = volume30d;
  return MarketSnapshot.fromJson(json);
}

const Object _keep = Object();

Future<void> _pump(
  WidgetTester tester, {
  MarketSnapshot? snapshot,
  DateTime? now,
  Locale locale = const Locale('en'),
}) => pumpApp(
  tester,
  child: const PriceScreen(),
  locale: locale,
  now: now ?? _fresh,
  overrides: [
    priceLiveProvider.overrideWith(_oneTick),
    marketProvider.overrideWith(
      asyncData(snapshot ?? MarketSnapshot.fromJson(_capture())),
    ),
  ],
);

void main() {
  setUpTestHive();

  group('data', () {
    testWidgets('states how today compares with the 30-day average', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pump(tester);
      await tester.pumpAndSettle();

      expect(find.text('TRADING VOLUME'), findsOneWidget);
      expect(find.text('Usual trading'), findsOneWidget);
      expect(find.text('VOLUME NORMAL'), findsOneWidget);
      expect(find.text('+22.6 %'), findsOneWidget);
      expect(find.text('above the 30-day average'), findsOneWidget);
    });

    testWidgets('shows both volumes as bars on one scale', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pump(tester);
      await tester.pumpAndSettle();

      expect(find.text('Last 24 h'), findsOneWidget);
      expect(find.text(r'$38.6B'), findsOneWidget);
      expect(find.text('30-day average'), findsOneWidget);
      expect(find.text(r'$31.5B'), findsOneWidget);
      expect(find.text('AVERAGE OVER'), findsOneWidget);
      expect(find.text('30 full days'), findsOneWidget);
    });

    testWidgets('sits under the distance, as the second market statement', (
      tester,
    ) async {
      // The share of the market used to sit between the two; it is stated
      // on the Market screen since #226.
      useView(tester, TestView.tallPhone);
      await _pump(tester);
      await tester.pumpAndSettle();

      final distance = tester.getTopLeft(find.byType(AthStatement)).dy;
      final volume = tester.getTopLeft(find.text('Usual trading')).dy;
      expect(volume, greaterThan(distance));
    });

    testWidgets('carries its explanation, and no insight pill', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pump(tester);
      await tester.pumpAndSettle();

      final statement = find.byType(VolumeStatement);
      expect(
        find.descendant(of: statement, matching: find.byType(InfoTrigger)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: statement, matching: find.byType(InsightPill)),
        findsNothing,
      );
    });
  });

  group('bands', () {
    testWidgets('25 % or more above the mean is heavy trading, a warning', (
      tester,
    ) async {
      // The 22 Nov reading measured on #182: 56.8 bn against 30.6 bn.
      useView(tester, TestView.tallPhone);
      await _pump(
        tester,
        snapshot: _with(
          volume24h: 56.8e9,
          volume30d: {'mean': 30.6e9, 'days': 30},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Heavy trading'), findsOneWidget);
      expect(find.text('VOLUME HIGH'), findsOneWidget);
      expect(find.text('+85.6 %'), findsOneWidget);
      final verdict = tester.widget<StatementVerdict>(
        find.descendant(
          of: find.byType(VolumeStatement),
          matching: find.byType(StatementVerdict),
        ),
      );
      expect(verdict.tone, StatementTone.warning);
    });

    testWidgets('25 % or more below the mean is quiet trading, neutral', (
      tester,
    ) async {
      // The 2 Nov reading measured on #182: 17.3 bn against 27.8 bn.
      useView(tester, TestView.tallPhone);
      await _pump(
        tester,
        snapshot: _with(
          volume24h: 17.3e9,
          volume30d: {'mean': 27.8e9, 'days': 30},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Quiet trading'), findsOneWidget);
      expect(find.text('VOLUME LOW'), findsOneWidget);
      expect(find.text('−37.8 %'), findsOneWidget);
      expect(find.text('below the 30-day average'), findsOneWidget);
      final verdict = tester.widget<StatementVerdict>(
        find.descendant(
          of: find.byType(VolumeStatement),
          matching: find.byType(StatementVerdict),
        ),
      );
      expect(verdict.tone, StatementTone.neutral);
    });
  });

  group('short window', () {
    testWidgets('a mean over 29 days is never called a 30-day average', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pump(
        tester,
        snapshot: _with(volume30d: {'mean': 31492307904, 'days': 29}),
      );
      await tester.pumpAndSettle();

      expect(find.text('above the 29-day average'), findsOneWidget);
      expect(find.text('29-day average'), findsOneWidget);
      expect(find.text('29 of 30 days'), findsOneWidget);
      expect(find.textContaining('30-day'), findsNothing);
    });
  });

  group('empty', () {
    testWidgets('without a mean the statement is not there, and no bare '
        'volume is either', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pump(tester, snapshot: _with(volume30d: null));
      await tester.pumpAndSettle();

      expect(find.byType(VolumeStatement), findsNothing);
      expect(find.text('TRADING VOLUME'), findsNothing);
      expect(find.text(r'$38.6B'), findsNothing);
      // The distance to the high stays whole.
      expect(find.byType(AthStatement), findsOneWidget);
    });

    testWidgets('without the 24-hour volume the statement is not there', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await _pump(tester, snapshot: _with(volume24h: null));
      await tester.pumpAndSettle();

      expect(find.byType(VolumeStatement), findsNothing);
    });

    testWidgets('a payload from before #93 shows no volume statement', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: DateTime.utc(2026, 9, 9, 18, 35),
        overrides: [
          priceLiveProvider.overrideWith(_oneTick),
          marketProvider.overrideWith(
            asyncData(MarketSnapshot.fromJson(loadJsonFixture('market.json'))),
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.byType(VolumeStatement), findsNothing);
    });
  });

  group('stale', () {
    testWidgets('past the threshold it says how old it is and keeps the '
        'figures', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pump(tester, now: DateTime.utc(2026, 11, 23, 22, 15));
      await tester.pumpAndSettle();

      final statement = find.byType(VolumeStatement);
      expect(
        find.descendant(
          of: statement,
          matching: find.textContaining('NO UPDATE SINCE'),
        ),
        findsOneWidget,
      );
      expect(find.text('+22.6 %'), findsOneWidget);
    });
  });

  group('loading and error', () {
    testWidgets('loads with the market section and prints no figure', (
      tester,
    ) async {
      useView(tester, TestView.tallPhone);
      await pumpApp(
        tester,
        child: const PriceScreen(),
        now: _fresh,
        overrides: [
          priceLiveProvider.overrideWith(_oneTick),
          marketProvider.overrideWith(asyncLoading()),
        ],
      );
      await tester.pump();

      expect(find.byType(VolumeStatement), findsNothing);
      expect(find.text('TRADING VOLUME'), findsNothing);
    });

    testWidgets('falls away with the market section on an error', (
      tester,
    ) async {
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

      expect(find.byType(VolumeStatement), findsNothing);
      expect(find.text('Market data unreachable'), findsOneWidget);
    });
  });

  group('localisation', () {
    testWidgets('renders German copy and German decimals', (tester) async {
      useView(tester, TestView.tallPhone);
      await _pump(tester, locale: const Locale('de'));
      await tester.pumpAndSettle();

      expect(find.text('HANDELSVOLUMEN'), findsOneWidget);
      expect(find.text('Üblicher Handel'), findsOneWidget);
      expect(find.text('+22,6 %'), findsOneWidget);
      expect(find.text('über dem 30-Tage-Schnitt'), findsOneWidget);
      expect(find.text('30 volle Tage'), findsOneWidget);
    });
  });

  group('narrow viewport', () {
    for (final locale in const [Locale('en'), Locale('de')]) {
      testWidgets('lays out on a 390 px phone in ${locale.languageCode}', (
        tester,
      ) async {
        useView(tester, TestView.tallPhone);
        await _pump(
          tester,
          locale: locale,
          snapshot: _with(volume30d: {'mean': 31492307904, 'days': 29}),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('lays out on a desktop frame without overflowing', (
      tester,
    ) async {
      useView(tester, TestView.tallDesktop);
      await _pump(tester);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });
}
