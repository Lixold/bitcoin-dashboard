import 'package:bitcoin_dashboard/features/network/data/hashrate_record_api.dart';
import 'package:bitcoin_dashboard/features/network/data/hashrate_record_provider.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_record_snapshot.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_snapshot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/harness.dart';

/// A reading whose only varying field is [current], in EH/s, so a test
/// can tell one fetch from the next.
HashrateRecordSnapshot _reading(int current) => HashrateRecordSnapshot(
  currentAverage: current * hashesPerExahash,
  currentStart: DateTime.utc(2026, 11, 15),
  currentEnd: DateTime.utc(2026, 11, 21),
  recordAverage: 1153 * hashesPerExahash,
  recordStart: DateTime.utc(2025, 10, 13),
  recordEnd: DateTime.utc(2025, 10, 19),
  observedAt: DateTime.utc(2026, 11, 22, 8, 27),
);

/// Answers each fetch with the next entry of [answers] — a reading, or an
/// error to throw — and counts how often it was asked.
class _ScriptedApi implements HashrateRecordApi {
  _ScriptedApi(this.answers);

  final List<Object> answers;
  int calls = 0;

  @override
  Future<HashrateRecordSnapshot> fetch() async {
    final answer = answers[calls < answers.length ? calls : answers.length - 1];
    calls++;
    if (answer is HashrateRecordSnapshot) return answer;
    throw answer;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Renders the provider's state as one line of text.
class _Probe extends ConsumerWidget {
  const _Probe();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref
        .watch(hashrateRecordProvider)
        .when(
          loading: () => 'loading',
          error: (_, _) => 'error',
          data: (snapshot) =>
              'data ${(snapshot.currentAverage / hashesPerExahash).round()}',
        );
    return Text(text, textDirection: TextDirection.ltr);
  }
}

/// The probe in a scope whose API is [api]. `testWidgets` runs on fake
/// time, so the hourly timer advances only when the test pumps it.
Future<void> _pump(
  WidgetTester tester,
  _ScriptedApi api, {
  bool onScreen = true,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [hashrateRecordApiProvider.overrideWithValue(api)],
    child: TickerMode(enabled: onScreen, child: const _Probe()),
  ),
);

void main() {
  test('polls once an hour, decision 7 of #120', () {
    expect(hashrateRecordRefreshInterval, const Duration(hours: 1));
  });

  testWidgets('loads, then shows the reading', (tester) async {
    final api = _ScriptedApi([_reading(1)]);

    await _pump(tester, api);
    expect(find.text('loading'), findsOneWidget);

    await tester.pump();
    expect(find.text('data 1'), findsOneWidget);
  });

  testWidgets('replaces the reading every hour, not before', (tester) async {
    final api = _ScriptedApi([_reading(1), _reading(2)]);

    await _pump(tester, api);
    await tester.pump();

    await tester.pump(const Duration(minutes: 59, seconds: 59));
    expect(api.calls, 1, reason: 'nothing is fetched before the hour');

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(api.calls, 2);
    expect(find.text('data 2'), findsOneWidget);
  });

  testWidgets('declines retries: one failed fetch is one request', (
    tester,
  ) async {
    final api = _ScriptedApi([Exception('unreachable')]);

    await _pump(tester, api);
    await tester.pump();
    expect(find.text('error'), findsOneWidget);

    // Riverpod's default would have retried ten times within this window.
    await tester.pump(const Duration(minutes: 5));
    expect(api.calls, 1);
  });

  testWidgets('an error replaces the earlier reading instead of keeping it', (
    tester,
  ) async {
    final api = _ScriptedApi([_reading(1), Exception('unreachable')]);

    await _pump(tester, api);
    await tester.pump();

    await tester.pump(hashrateRecordRefreshInterval);
    await tester.pump();
    expect(find.text('error'), findsOneWidget);
    expect(find.text('data 1'), findsNothing);
  });

  testWidgets('recovers by itself on the next scheduled fetch', (tester) async {
    final api = _ScriptedApi([Exception('unreachable'), _reading(2)]);

    await _pump(tester, api);
    await tester.pump();
    expect(find.text('error'), findsOneWidget);

    await tester.pump(hashrateRecordRefreshInterval);
    await tester.pump();
    expect(find.text('data 2'), findsOneWidget);
  });

  testWidgets('stops polling once nothing watches it', (tester) async {
    final api = _ScriptedApi([_reading(1)]);

    await _pump(tester, api);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());

    await tester.pump(hashrateRecordRefreshInterval * 3);
    expect(api.calls, 1);
  });

  group('while nobody can see it (#133)', () {
    testWidgets('no request in the background, one on resume', (tester) async {
      final api = _ScriptedApi([_reading(1)]);
      reportLifecycle(tester, AppLifecycleState.resumed);
      await _pump(tester, api);
      await tester.pump();

      reportLifecycle(tester, AppLifecycleState.paused);
      await tester.pump(hashrateRecordRefreshInterval * 3);
      await tester.pump();
      expect(api.calls, 1, reason: 'nothing is fetched while paused');

      reportLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(api.calls, 2, reason: 'one refresh, not one per missed hour');
    });

    testWidgets('no request while offstage, one when back on screen', (
      tester,
    ) async {
      final api = _ScriptedApi([_reading(1)]);
      await _pump(tester, api);
      await tester.pump();

      await _pump(tester, api, onScreen: false);
      await tester.pump(hashrateRecordRefreshInterval * 2);
      await tester.pump();
      expect(api.calls, 1);

      // Back on screen: the held refresh runs once the resumed listener
      // has rebuilt, which takes the frames until the tree settles.
      await _pump(tester, api);
      await tester.pumpAndSettle();
      expect(api.calls, 2);
    });
  });
}
