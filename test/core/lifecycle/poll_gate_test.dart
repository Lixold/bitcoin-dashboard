// Tests for [PollGate] (#133), through the four providers that use it:
// no request while nobody can see the reading — the app in the background
// or the section offstage — and one when it can be seen again.
//
// `testWidgets` runs on a fake clock, so `tester.pump(duration)` fires the
// providers' timers without waiting; the lifecycle is driven through the
// binding, the way the platform drives it.

import 'package:bitcoin_dashboard/features/network/data/difficulty_provider.dart';
import 'package:bitcoin_dashboard/features/network/data/hashrate_provider.dart';
import 'package:bitcoin_dashboard/features/network/data/mempool_provider.dart';
import 'package:bitcoin_dashboard/features/price/data/price_live_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/harness.dart';

/// Watches all four polling providers, the way their sections do.
class _Probe extends ConsumerWidget {
  const _Probe();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref
      ..watch(priceLiveProvider)
      ..watch(mempoolProvider)
      ..watch(hashrateProvider)
      ..watch(difficultyProvider);
    return const SizedBox();
  }
}

/// The longest cadence of the four: after it, every provider has come due
/// at least once.
const Duration _everyCadence = Duration(minutes: 5);

typedef _Calls = ({int price, int mempool, int hashrate, int difficulty});

const _Calls _once = (price: 1, mempool: 1, hashrate: 1, difficulty: 1);
const _Calls _twice = (price: 2, mempool: 2, hashrate: 2, difficulty: 2);

void main() {
  late CountingApis apis;

  /// Pumps the probe, visible or offstage, and lets the first fetches run.
  Future<void> pump(WidgetTester tester, {bool onScreen = true}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: apis.overrides,
        child: TickerMode(enabled: onScreen, child: const _Probe()),
      ),
    );
    await tester.pump();
  }

  setUp(() => apis = CountingApis());

  group('in the background', () {
    testWidgets('no request while paused, one on resume', (tester) async {
      reportLifecycle(tester, AppLifecycleState.resumed);
      await pump(tester);
      expect(apis.calls, _once);

      reportLifecycle(tester, AppLifecycleState.paused);
      // Ten minutes: ten mempool cadences, ten price ticks, two of the
      // five-minute ones.
      await tester.pump(_everyCadence * 2);
      await tester.pump();
      expect(apis.calls, _once, reason: 'nothing is fetched while paused');

      reportLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(
        apis.calls,
        _twice,
        reason: 'one refresh on resume, not one per missed interval',
      );

      // The cadence is back: the next mempool and price fetch a minute on.
      await tester.pump(mempoolRefreshInterval);
      await tester.pump();
      expect(apis.calls, (price: 3, mempool: 3, hashrate: 2, difficulty: 2));
    });

    testWidgets('hidden pauses as paused does', (tester) async {
      reportLifecycle(tester, AppLifecycleState.resumed);
      await pump(tester);

      reportLifecycle(tester, AppLifecycleState.hidden);
      await tester.pump(_everyCadence);
      await tester.pump();
      expect(apis.calls, _once);
    });

    testWidgets('an unfocused desktop window keeps polling', (tester) async {
      reportLifecycle(tester, AppLifecycleState.resumed);
      await pump(tester);

      reportLifecycle(tester, AppLifecycleState.inactive);
      await tester.pump(_everyCadence);
      await tester.pump();
      expect(apis.calls.mempool, greaterThan(1));
      expect(apis.calls.price, greaterThan(1));
      expect(apis.calls.difficulty, 2);
    });

    testWidgets('a trip shorter than the cadence costs no request', (
      tester,
    ) async {
      reportLifecycle(tester, AppLifecycleState.resumed);
      await pump(tester);

      reportLifecycle(tester, AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 20));
      reportLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(apis.calls, _once);

      // The pending timers fire at their own time.
      await tester.pump(const Duration(seconds: 40));
      await tester.pump();
      expect(apis.calls, (price: 2, mempool: 2, hashrate: 1, difficulty: 1));
    });
  });

  group('offstage', () {
    testWidgets('no request while offstage, one when back on screen', (
      tester,
    ) async {
      await pump(tester);
      await pump(tester, onScreen: false);

      await tester.pump(_everyCadence * 2);
      await tester.pump();
      expect(apis.calls, _once);

      await pump(tester);
      await tester.pump();
      expect(apis.calls, _twice);
    });

    testWidgets('offstage and backgrounded: one request, once both end', (
      tester,
    ) async {
      reportLifecycle(tester, AppLifecycleState.resumed);
      await pump(tester);
      await pump(tester, onScreen: false);
      reportLifecycle(tester, AppLifecycleState.paused);

      await tester.pump(_everyCadence);
      reportLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(apis.calls, _once, reason: 'still offstage');

      await pump(tester);
      await tester.pump();
      expect(apis.calls, _twice);
    });
  });

  group('a held request', () {
    testWidgets('a manual retry while one is held costs exactly one fetch', (
      tester,
    ) async {
      reportLifecycle(tester, AppLifecycleState.resumed);
      await pump(tester);
      reportLifecycle(tester, AppLifecycleState.paused);
      await tester.pump(mempoolRefreshInterval);

      // The reader taps retry the moment the app is back: the held refresh
      // and the retry must not add up to two requests.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(_Probe)),
      );
      reportLifecycle(tester, AppLifecycleState.resumed);
      container.invalidate(mempoolProvider);
      await tester.pump();
      await tester.pump();
      expect(apis.calls.mempool, 2);
    });

    testWidgets('is dropped when nothing watches the provider any more', (
      tester,
    ) async {
      // A container rather than a widget: Flutter builds no frames while
      // the app is paused, so unmounting a widget would wait for resume.
      reportLifecycle(tester, AppLifecycleState.resumed);
      final container = ProviderContainer(overrides: apis.overrides);
      addTearDown(container.dispose);
      final subscription = container.listen(mempoolProvider, (_, _) {});
      await tester.pump();
      reportLifecycle(tester, AppLifecycleState.paused);
      await tester.pump(mempoolRefreshInterval);

      subscription.close();
      await tester.pump();
      reportLifecycle(tester, AppLifecycleState.resumed);
      await tester.pump(mempoolRefreshInterval * 3);
      expect(apis.calls.mempool, 1);
    });
  });
}
