import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/network/data/hashrate_provider.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_snapshot.dart';
import 'package:bitcoin_dashboard/features/network/presentation/hashrate_statement.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';

/// The reading the captured payload of 2026-11-21 makes: 1,061 EH/s now,
/// 1,009 against 930 EH/s, +8.5 %.
final HashrateSnapshot _captured = HashrateSnapshot.fromJson(
  loadJsonFixture('mempool-space-hashrate-1m.json'),
  observedAt: DateTime.utc(2026, 11, 21, 14, 52),
);

/// A reading with the given weekly means, in EH/s.
HashrateSnapshot _reading(double lastWeek, double previousWeek) =>
    HashrateSnapshot(
      currentHashrate: lastWeek * hashesPerExahash,
      lastWeekAverage: lastWeek * hashesPerExahash,
      previousWeekAverage: previousWeek * hashesPerExahash,
      lastWeekStart: DateTime.utc(2026, 11, 14),
      lastWeekEnd: DateTime.utc(2026, 11, 20),
      previousWeekStart: DateTime.utc(2026, 11, 7),
      previousWeekEnd: DateTime.utc(2026, 11, 13),
      observedAt: DateTime.utc(2026, 11, 21, 14, 52),
    );

Future<void> _pump(
  WidgetTester tester,
  Override reading, {
  Size view = TestView.tallTablet,
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.dark,
}) async {
  useView(tester, view);
  await pumpApp(
    tester,
    child: const SingleChildScrollView(child: HashrateStatement()),
    overrides: [reading],
    locale: locale,
    brightness: brightness,
  );
}

String _insight(WidgetTester tester) =>
    tester.widget<InsightPill>(find.byType(InsightPill)).text;

void main() {
  group('loading', () {
    testWidgets('names its subject and judges nothing yet', (tester) async {
      await _pump(tester, hashrateProvider.overrideWith(asyncLoading()));
      await tester.pump();

      expect(find.text('HASHRATE'), findsOneWidget);
      expect(find.text('LOADING HASHRATE…'), findsOneWidget);
      expect(find.byType(StatementVerdict), findsNothing);
      expect(find.byType(InsightPill), findsNothing);
      expect(find.byType(LiveDot), findsNothing);
    });
  });

  group('error', () {
    testWidgets('says what failed and that nothing older stands in', (
      tester,
    ) async {
      await _pump(
        tester,
        hashrateProvider.overrideWith(asyncError(Exception('unreachable'))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hashrate not available'), findsOneWidget);
      expect(
        find.textContaining('other statements on this screen are not affected'),
        findsOneWidget,
      );
      expect(find.textContaining('no older reading'), findsOneWidget);
      expect(find.byType(StatementVerdict), findsNothing);
      expect(find.text('EH/s'), findsNothing);
    });

    testWidgets('retry asks mempool.space again', (tester) async {
      var calls = 0;
      await _pump(
        tester,
        hashrateProvider.overrideWith((ref) async {
          calls++;
          throw Exception('unreachable');
        }),
      );
      await tester.pumpAndSettle();
      expect(calls, 1);

      await tester.tap(find.text('TRY AGAIN'));
      await tester.pumpAndSettle();
      expect(calls, 2);
    });
  });

  group('data', () {
    testWidgets('states the verdict, the current reading and the sentence', (
      tester,
    ) async {
      await _pump(tester, hashrateProvider.overrideWith(asyncData(_captured)));
      await tester.pumpAndSettle();

      expect(find.text('Rose'), findsOneWidget);
      expect(find.text('+8.5 % VS. PRIOR WEEK'), findsOneWidget);
      expect(find.text('CURRENT READING'), findsOneWidget);
      expect(find.text('1,061'), findsOneWidget);
      expect(
        find.text(
          'Estimated from the latest blocks, so it moves more than the '
          'weekly averages below.',
        ),
        findsOneWidget,
      );
      expect(
        _insight(tester),
        'Over the last week the network hashrate rose 8.5 %, so more '
        'computing power secures the network.',
      );
      expect(find.byType(LiveDot), findsWidgets);
      expect(find.textContaining('REFRESHES EVERY 5 MIN'), findsOneWidget);
    });

    testWidgets('a rise reads positive', (tester) async {
      await _pump(tester, hashrateProvider.overrideWith(asyncData(_captured)));
      await tester.pumpAndSettle();

      final verdict = tester.widget<StatementVerdict>(
        find.byType(StatementVerdict),
      );
      expect(verdict.tone, StatementTone.positive);
      expect(
        tester.widget<InsightPill>(find.byType(InsightPill)).tone,
        StatementTone.positive,
      );
    });

    testWidgets('shows the two weekly means the trend compares, and their '
        'days', (tester) async {
      await _pump(tester, hashrateProvider.overrideWith(asyncData(_captured)));
      await tester.pumpAndSettle();

      expect(find.text('WHAT THE TREND COMPARES'), findsOneWidget);
      expect(find.text('7-day average, last 7 days'), findsOneWidget);
      expect(find.text('1,009'), findsOneWidget);
      expect(find.text('7-day average, the week before'), findsOneWidget);
      expect(find.text('930'), findsOneWidget);
      expect(
        find.text(
          'The change compares the averages of Nov 14 – Nov 20 and '
          'Nov 7 – Nov 13, complete days only. A single day swings by about '
          '12 %, so one day on its own says little.',
        ),
        findsOneWidget,
      );
      expect(find.text('SOURCE · MEMPOOL.SPACE'), findsOneWidget);
    });

    testWidgets('a held level is neutral and carries its sign', (tester) async {
      await _pump(
        tester,
        hashrateProvider.overrideWith(asyncData(_reading(988, 1000))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Held'), findsOneWidget);
      expect(find.text('−1.2 % VS. PRIOR WEEK'), findsOneWidget);
      expect(
        _insight(tester),
        'Over the last week the network hashrate held its level (−1.2 %), '
        'so about the same computing power secures the network.',
      );
      expect(
        tester.widget<StatementVerdict>(find.byType(StatementVerdict)).tone,
        StatementTone.neutral,
      );
    });

    testWidgets('an ordinary fall is neutral', (tester) async {
      await _pump(
        tester,
        hashrateProvider.overrideWith(asyncData(_reading(950, 1000))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fell'), findsOneWidget);
      expect(
        _insight(tester),
        'Over the last week the network hashrate fell 5.0 %, so less '
        'computing power secures the network.',
      );
      expect(
        tester.widget<StatementVerdict>(find.byType(StatementVerdict)).tone,
        StatementTone.neutral,
      );
    });

    testWidgets('a sharp fall warns and says it is unusual', (tester) async {
      await _pump(
        tester,
        hashrateProvider.overrideWith(asyncData(_reading(900, 1000))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fell sharply'), findsOneWidget);
      expect(find.text('−10.0 % VS. PRIOR WEEK'), findsOneWidget);
      expect(
        _insight(tester),
        endsWith('A weekly fall of this size is unusual.'),
      );
      expect(
        tester.widget<StatementVerdict>(find.byType(StatementVerdict)).tone,
        StatementTone.warning,
      );
    });

    testWidgets('speaks German with German numbers', (tester) async {
      await _pump(
        tester,
        hashrateProvider.overrideWith(asyncData(_captured)),
        locale: const Locale('de'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Gestiegen'), findsOneWidget);
      expect(find.text('+8,5 % GGÜ. VORWOCHE'), findsOneWidget);
      expect(find.text('1.061'), findsOneWidget);
      expect(
        _insight(tester),
        'In der letzten Woche ist die Hashrate des Netzwerks um 8,5 % '
        'gestiegen, also sichert mehr Rechenleistung das Netzwerk.',
      );
    });

    testWidgets('opens the explanation from the info trigger', (tester) async {
      await _pump(tester, hashrateProvider.overrideWith(asyncData(_captured)));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(InfoTrigger));
      await tester.pumpAndSettle();

      expect(find.textContaining('exahashes per second'), findsOneWidget);
    });

    testWidgets('fits a phone without overflow, in both themes', (
      tester,
    ) async {
      for (final brightness in Brightness.values) {
        await _pump(
          tester,
          hashrateProvider.overrideWith(asyncData(_reading(900, 1000))),
          view: TestView.phone,
          locale: const Locale('de'),
          brightness: brightness,
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Stark gesunken'), findsOneWidget);
      }
    });
  });
}
