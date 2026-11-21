// MIT License — Copyright (c) 2026 Lixold
//
// Tests for [priceLiveProvider]: the pure backoff schedule, and that the
// provider's own timer is the only thing that schedules a request — no
// retry from Riverpod underneath it (#135).

import 'package:bitcoin_dashboard/features/price/data/binance_api.dart';
import 'package:bitcoin_dashboard/features/price/data/price_live_provider.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_tick.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Counts calls and answers each from [_answers], failing when the
/// answer is an [Exception]. No socket is opened.
class _ScriptedBinanceApi implements BinanceApi {
  _ScriptedBinanceApi(this._answers);

  final List<Object> _answers;
  int calls = 0;

  @override
  Future<PriceTick> tickerPrice({String symbol = BinanceApi.defaultSymbol}) {
    final answer =
        _answers[calls < _answers.length ? calls : _answers.length - 1];
    calls++;
    if (answer is Exception) return Future<PriceTick>.error(answer);
    return Future<PriceTick>.value(answer as PriceTick);
  }
}

final PriceTick _tick = PriceTick(
  symbol: BinanceApi.defaultSymbol,
  price: 100000,
  observedAt: DateTime.utc(2026, 11, 21),
);

void main() {
  group('nextInterval', () {
    test('returns the base 60s interval when no failures have occurred', () {
      expect(nextInterval(0), const Duration(seconds: 60));
    });

    test('negative input falls back to the base interval', () {
      // The provider always increments by 1 on failure so negative values
      // are not produced in normal code. Still, we contract for safety.
      expect(nextInterval(-1), const Duration(seconds: 60));
    });

    test('doubles on each consecutive failure', () {
      // First failure waits one base interval; subsequent failures
      // wait base * 2^(n-1).
      expect(nextInterval(1), const Duration(seconds: 60));
      expect(nextInterval(2), const Duration(seconds: 120));
      expect(nextInterval(3), const Duration(seconds: 240));
    });

    test('caps at 5 minutes regardless of how long the outage lasts', () {
      // The audit calls out the 5-min ceiling explicitly — battery
      // budget on mobile is the constraint, not server pressure.
      expect(nextInterval(4), const Duration(minutes: 5));
      expect(nextInterval(10), const Duration(minutes: 5));
      expect(nextInterval(1000), const Duration(minutes: 5));
    });

    test('never produces a duration below the base interval', () {
      // Any failureStreak >= 1 must wait at least the base interval.
      for (var n = 0; n < 50; n++) {
        expect(
          nextInterval(n) >= const Duration(seconds: 60),
          isTrue,
          reason: 'failureStreak=$n produced ${nextInterval(n)}',
        );
      }
    });

    test('never produces a duration above the cap', () {
      // Symmetric upper-bound contract.
      for (var n = 0; n < 50; n++) {
        expect(
          nextInterval(n) <= const Duration(minutes: 5),
          isTrue,
          reason: 'failureStreak=$n produced ${nextInterval(n)}',
        );
      }
    });
  });

  // testWidgets runs inside a fake clock, so `tester.pump(duration)`
  // advances the provider's Timer — and any retry Riverpod would
  // schedule — without waiting in real time. Each test disposes its
  // container in the body: the binding checks for pending timers before
  // tearDown runs, and disposing is what cancels the provider's timer.
  group('priceLiveProvider schedule', () {
    Future<ProviderContainer> listen(
      WidgetTester tester,
      _ScriptedBinanceApi api,
    ) async {
      final container = ProviderContainer(
        overrides: [binanceApiProvider.overrideWithValue(api)],
      );
      container.listen(priceLiveProvider, (_, _) {});
      await tester.pump();
      return container;
    }

    testWidgets('after an error the next request waits nextInterval(1)', (
      tester,
    ) async {
      final api = _ScriptedBinanceApi([Exception('offline'), _tick]);
      final container = await listen(tester, api);
      expect(api.calls, 1);

      // Riverpod's default retry would rebuild the provider within
      // 200 ms of the error and fire a second request at once.
      await tester.pump(nextInterval(1) - const Duration(milliseconds: 1));
      expect(api.calls, 1);

      await tester.pump(const Duration(milliseconds: 1));
      expect(api.calls, 2);
      expect(container.read(priceLiveProvider).value, same(_tick));

      container.dispose();
    });

    testWidgets('consecutive errors follow the backoff and nothing else', (
      tester,
    ) async {
      final api = _ScriptedBinanceApi([Exception('offline')]);
      final container = await listen(tester, api);
      expect(api.calls, 1);

      // Second request at nextInterval(1), third nextInterval(2) later.
      await tester.pump(nextInterval(1));
      expect(api.calls, 2);
      await tester.pump(nextInterval(2) - const Duration(milliseconds: 1));
      expect(api.calls, 2);
      await tester.pump(const Duration(milliseconds: 1));
      expect(api.calls, 3);

      container.dispose();
    });

    testWidgets('the error reaches the listener instead of a retry loop', (
      tester,
    ) async {
      final api = _ScriptedBinanceApi([Exception('offline')]);
      final container = await listen(tester, api);

      // With a retry pending, Riverpod keeps the state on loading.
      final state = container.read(priceLiveProvider);
      expect(state.hasError, isTrue);
      expect(state.isLoading, isFalse);

      container.dispose();
    });
  });
}
