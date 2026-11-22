import 'dart:convert';
import 'dart:io';

import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/network/data/hashrate_record_provider.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_record_snapshot.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_snapshot.dart';
import 'package:bitcoin_dashboard/features/network/presentation/hashrate_record_statement.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';

/// The reading the captured payload of 2026-11-22 makes: 1,033 EH/s
/// against a record of 1,153 EH/s in the week to 2025-10-19, −10.5 %.
///
/// Decoded from the file's own bytes rather than through
/// `loadJsonFixture`, which would give the same map: the point is that the
/// literals reach the parser as `dart:convert` decodes them.
final HashrateRecordSnapshot _captured = HashrateRecordSnapshot.fromJson(
  jsonDecode(
        File(
          'test/support/fixtures/mempool-space-hashrate-all.json',
        ).readAsStringSync(),
      )
      as Map<String, dynamic>,
  observedAt: DateTime.utc(2026, 11, 22, 8, 27),
);

/// A reading with the given 7-day means, in EH/s.
HashrateRecordSnapshot _reading(double current, double record) =>
    HashrateRecordSnapshot(
      currentAverage: current * hashesPerExahash,
      currentStart: DateTime.utc(2026, 11, 15),
      currentEnd: DateTime.utc(2026, 11, 21),
      recordAverage: record * hashesPerExahash,
      recordStart: DateTime.utc(2025, 10, 13),
      recordEnd: DateTime.utc(2025, 10, 19),
      observedAt: DateTime.utc(2026, 11, 22, 8, 27),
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
    child: const SingleChildScrollView(child: HashrateRecordStatement()),
    overrides: [reading],
    locale: locale,
    brightness: brightness,
  );
}

String _insight(WidgetTester tester) =>
    tester.widget<InsightPill>(find.byType(InsightPill)).text;

StatementTone _tone(WidgetTester tester) =>
    tester.widget<StatementVerdict>(find.byType(StatementVerdict)).tone;

void main() {
  group('loading', () {
    testWidgets('names its subject and judges nothing yet', (tester) async {
      await _pump(tester, hashrateRecordProvider.overrideWith(asyncLoading()));
      await tester.pump();

      expect(find.text('HASHRATE RECORD'), findsOneWidget);
      expect(find.text('LOADING HASHRATE RECORD…'), findsOneWidget);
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
        hashrateRecordProvider.overrideWith(
          asyncError(Exception('unreachable')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hashrate record not available'), findsOneWidget);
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
        hashrateRecordProvider.overrideWith((ref) async {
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
    testWidgets('below the record: verdict, figure and sentence', (
      tester,
    ) async {
      await _pump(
        tester,
        hashrateRecordProvider.overrideWith(asyncData(_captured)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Below record'), findsOneWidget);
      expect(find.text('−10.5 % VS. RECORD'), findsOneWidget);
      expect(find.text('7-DAY AVERAGE'), findsOneWidget);
      expect(find.text('1,033'), findsNWidgets(2));
      expect(
        find.text(
          'The mean of the last seven complete days — the same measure the '
          'record is taken on.',
        ),
        findsOneWidget,
      );
      expect(
        _insight(tester),
        'The hashrate is 10.5 % below its all-time high: over the last week '
        'it averaged 1,033 EH/s, against 1,153 EH/s in the record week.',
      );
      expect(_tone(tester), StatementTone.neutral);
      expect(find.byType(LiveDot), findsWidgets);
      expect(find.textContaining('REFRESHES EVERY HOUR'), findsOneWidget);
    });

    testWidgets('shows both means, the record day and the current days', (
      tester,
    ) async {
      await _pump(
        tester,
        hashrateRecordProvider.overrideWith(asyncData(_captured)),
      );
      await tester.pumpAndSettle();

      expect(find.text('WHAT THE RECORD COMPARES'), findsOneWidget);
      expect(find.text('7-day average, last 7 days'), findsOneWidget);
      expect(find.text('Highest 7-day average'), findsOneWidget);
      expect(find.text('1,153'), findsOneWidget);
      expect(
        find.text(
          'The record week ended on Oct 19, 2025: the highest average of '
          'seven consecutive days since 2009. The current average covers '
          'Nov 15 – Nov 21, complete days only.',
        ),
        findsOneWidget,
      );
      expect(find.text('SOURCE · MEMPOOL.SPACE'), findsOneWidget);
    });

    testWidgets('at the record: positive, and more power than ever', (
      tester,
    ) async {
      await _pump(
        tester,
        hashrateRecordProvider.overrideWith(asyncData(_reading(1139, 1153))),
      );
      await tester.pumpAndSettle();

      expect(find.text('At record'), findsOneWidget);
      expect(find.text('−1.2 % VS. RECORD'), findsOneWidget);
      expect(
        _insight(tester),
        'The hashrate is at its all-time high: over the last week it '
        'averaged 1,139 EH/s, against 1,153 EH/s in the record week, so '
        'more computing power than ever secures the network.',
      );
      expect(_tone(tester), StatementTone.positive);
      expect(
        tester.widget<InsightPill>(find.byType(InsightPill)).tone,
        StatementTone.positive,
      );
    });

    testWidgets('on the record itself the badge carries no sign', (
      tester,
    ) async {
      await _pump(
        tester,
        hashrateRecordProvider.overrideWith(asyncData(_reading(1153, 1153))),
      );
      await tester.pumpAndSettle();

      expect(find.text('At record'), findsOneWidget);
      expect(find.text('0.0 % VS. RECORD'), findsOneWidget);
    });

    testWidgets('−3.0 shown is at the record', (tester) async {
      // 1,000 against 1,031: −3.007 %, shown as −3.0.
      await _pump(
        tester,
        hashrateRecordProvider.overrideWith(asyncData(_reading(1000, 1031))),
      );
      await tester.pumpAndSettle();
      expect(find.text('−3.0 % VS. RECORD'), findsOneWidget);
      expect(find.text('At record'), findsOneWidget);
    });

    testWidgets('−3.1 shown is below the record', (tester) async {
      // 1,000 against 1,032: −3.10 %, shown as −3.1.
      await _pump(
        tester,
        hashrateRecordProvider.overrideWith(asyncData(_reading(1000, 1032))),
      );
      await tester.pumpAndSettle();
      expect(find.text('−3.1 % VS. RECORD'), findsOneWidget);
      expect(find.text('Below record'), findsOneWidget);
    });

    testWidgets('speaks German with German numbers and dates', (tester) async {
      await _pump(
        tester,
        hashrateRecordProvider.overrideWith(asyncData(_captured)),
        locale: const Locale('de'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Unter Rekord'), findsOneWidget);
      expect(find.text('−10,5 % GGÜ. REKORD'), findsOneWidget);
      expect(find.text('1.153'), findsOneWidget);
      expect(
        _insight(tester),
        'Die Hashrate liegt 10,5 % unter ihrem Allzeithoch: In der letzten '
        'Woche lag sie im Schnitt bei 1.033 EH/s, gegenüber 1.153 EH/s in '
        'der Rekordwoche.',
      );
      expect(find.textContaining('19. Okt. 2025'), findsOneWidget);
    });

    testWidgets('opens the explanation from the info trigger', (tester) async {
      await _pump(
        tester,
        hashrateRecordProvider.overrideWith(asyncData(_captured)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(InfoTrigger));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('over seven consecutive days since 2009'),
        findsOneWidget,
      );
    });

    testWidgets('fits a phone without overflow, in both themes', (
      tester,
    ) async {
      for (final brightness in Brightness.values) {
        await _pump(
          tester,
          hashrateRecordProvider.overrideWith(asyncData(_captured)),
          view: TestView.phone,
          locale: const Locale('de'),
          brightness: brightness,
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Unter Rekord'), findsOneWidget);
      }
    });
  });
}
