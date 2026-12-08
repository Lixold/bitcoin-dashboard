// MIT License — Copyright (c) 2026 Lixold
//
// Tests for [priceLiveProvider]: the pure backoff schedule; that the
// provider's own timer is the only thing that schedules a request — no
// retry from Riverpod underneath it (#135); and which source answers a
// tick when Binance cannot (#134).

import 'dart:convert';
import 'dart:typed_data';

import 'package:bitcoin_dashboard/core/http/dio_provider.dart';
import 'package:bitcoin_dashboard/core/time/clock.dart';
import 'package:bitcoin_dashboard/features/price/data/price_live_provider.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_tick.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fixtures.dart';

/// One scripted reply on the wire: a status and a body, or a timeout.
class _Reply {
  const _Reply(this.status, this.body) : timesOut = false;
  const _Reply.timeout() : status = 0, body = '', timesOut = true;

  final int status;
  final String body;
  final bool timesOut;
}

const _Reply _binanceOk = _Reply(
  200,
  '{"symbol":"BTCUSDT","price":"96442.50"}',
);
const _Reply _binance451 = _Reply(
  451,
  '{"code":0,"msg":"Service unavailable from a restricted location"}',
);
const _Reply _binance403 = _Reply(403, '');
const _Reply _binance502 = _Reply(502, 'Bad Gateway');
const _Reply _binanceMalformed = _Reply(200, '{"symbol":"BTCUSDT"}');
const _Reply _mempoolDown = _Reply(503, '');

/// The captured mempool.space answer, untouched.
final _Reply _mempoolOk = _Reply(
  200,
  jsonEncode(loadJsonFixture('mempool-space-prices.json')),
);

/// The app's real dio path with a scripted wire: each host answers from its
/// own script, the last reply repeating once the script runs out, and every
/// request is counted. The two API clients, their parsing and dio's own
/// error mapping all stay the app's — only the socket is replaced.
class _Wire implements HttpClientAdapter {
  _Wire({required this.binance, required this.mempool});

  final List<_Reply> binance;
  final List<_Reply> mempool;
  int binanceCalls = 0;
  int mempoolCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final _Reply reply;
    switch (options.uri.host) {
      case 'api.binance.com':
        reply =
            binance[binanceCalls < binance.length
                ? binanceCalls
                : binance.length - 1];
        binanceCalls++;
      case 'mempool.space':
        // Not `expect`: this runs inside a pump, where the test API is
        // guarded. A wrong path fails the tick, and the test with it.
        if (options.uri.path != '/api/v1/prices') {
          throw StateError('Unexpected path ${options.uri.path}');
        }
        reply =
            mempool[mempoolCalls < mempool.length
                ? mempoolCalls
                : mempool.length - 1];
        mempoolCalls++;
      default:
        throw StateError('Unexpected host ${options.uri.host}');
    }
    if (reply.timesOut) {
      throw DioException.receiveTimeout(
        timeout: const Duration(seconds: 10),
        requestOptions: options,
      );
    }
    return ResponseBody.fromString(
      reply.body,
      reply.status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

final DateTime _now = DateTime.utc(2026, 12, 8, 20, 49, 3);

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

  /// Lets the in-flight tick finish. dio hands the request to its adapter
  /// from a zero-length timer, which a bare `pump()` does not fire; a
  /// microsecond of fake time does, and is far below the one-millisecond
  /// margins the schedule assertions use.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(microseconds: 1));
    }
  }

  /// Advances to the next tick and lets it finish.
  Future<void> nextTick(WidgetTester tester, Duration interval) async {
    await tester.pump(interval);
    await settle(tester);
  }

  // testWidgets runs inside a fake clock, so `tester.pump(duration)`
  // advances the provider's Timer — and any retry Riverpod would
  // schedule — without waiting in real time. Each test disposes its
  // container in the body: the binding checks for pending timers before
  // tearDown runs, and disposing is what cancels the provider's timer.
  Future<ProviderContainer> listen(
    WidgetTester tester,
    _Wire wire, {
    ProviderContainer? parent,
  }) async {
    final container = ProviderContainer(
      parent: parent,
      overrides: parent != null
          ? const []
          : [
              clockProvider.overrideWithValue(() => _now),
              dioProvider.overrideWith((ref) {
                final dio = Dio()..httpClientAdapter = wire;
                ref.onDispose(dio.close);
                return dio;
              }),
            ],
    );
    container.listen(priceLiveProvider, (_, _) {});
    await settle(tester);
    return container;
  }

  group('priceLiveProvider sources', () {
    testWidgets('Binance answers, so mempool.space is never asked', (
      tester,
    ) async {
      final wire = _Wire(binance: [_binanceOk], mempool: [_mempoolOk]);
      final container = await listen(tester, wire);
      await settle(tester);

      final tick = container.read(priceLiveProvider).value!;
      expect(tick.source, PriceSource.binance);
      expect(tick.symbol, 'BTCUSDT');
      expect(tick.price, 96442.50);
      expect(wire.mempoolCalls, 0);

      await nextTick(tester, nextInterval(0));
      expect(wire.binanceCalls, 2);
      expect(wire.mempoolCalls, 0);

      container.dispose();
    });

    for (final (name, refusal) in [
      ('451', _binance451),
      ('403', _binance403),
    ]) {
      testWidgets(
        'Binance $name: this tick comes from mempool.space, and later '
        'ticks skip Binance',
        (tester) async {
          final wire = _Wire(
            binance: [refusal, _binanceOk],
            mempool: [_mempoolOk],
          );
          final container = await listen(tester, wire);
          await settle(tester);

          final tick = container.read(priceLiveProvider).value!;
          expect(tick.source, PriceSource.mempool);
          expect(tick.symbol, 'BTCUSD');
          expect(tick.price, 47635);
          expect(wire.binanceCalls, 1);
          expect(wire.mempoolCalls, 1);

          await nextTick(tester, nextInterval(0));
          await nextTick(tester, nextInterval(0));
          expect(wire.binanceCalls, 1, reason: 'refusal is sticky');
          expect(wire.mempoolCalls, 3);

          container.dispose();
        },
      );
    }

    testWidgets('the refusal outlives the price provider: a rebuild after '
        'pull-to-refresh still skips Binance', (tester) async {
      final wire = _Wire(
        binance: [_binance451, _binanceOk],
        mempool: [_mempoolOk],
      );
      final container = await listen(tester, wire);
      await settle(tester);
      expect(wire.binanceCalls, 1);

      container.invalidate(priceLiveProvider);
      await tester.pump();
      await settle(tester);

      expect(wire.binanceCalls, 1);
      expect(wire.mempoolCalls, 2);
      expect(
        container.read(priceLiveProvider).value!.source,
        PriceSource.mempool,
      );

      container.dispose();
    });

    for (final (name, failure) in [
      ('timeout', const _Reply.timeout()),
      ('502', _binance502),
      ('malformed body', _binanceMalformed),
    ]) {
      testWidgets(
        'Binance $name: this tick comes from mempool.space, and the next '
        'tick tries Binance again',
        (tester) async {
          final wire = _Wire(
            binance: [failure, _binanceOk],
            mempool: [_mempoolOk],
          );
          final container = await listen(tester, wire);
          await settle(tester);

          expect(
            container.read(priceLiveProvider).value!.source,
            PriceSource.mempool,
          );
          expect(wire.mempoolCalls, 1);

          // A tick answered by the fallback is a success: base cadence.
          await nextTick(tester, nextInterval(0));
          expect(wire.binanceCalls, 2);
          expect(wire.mempoolCalls, 1);
          expect(
            container.read(priceLiveProvider).value!.source,
            PriceSource.binance,
          );

          container.dispose();
        },
      );
    }

    testWidgets('both fail: the tick is an error and the backoff grows', (
      tester,
    ) async {
      final wire = _Wire(binance: [_binance502], mempool: [_mempoolDown]);
      final container = await listen(tester, wire);
      await settle(tester);

      final state = container.read(priceLiveProvider);
      expect(state.hasError, isTrue);
      expect(state.isLoading, isFalse);
      expect(wire.binanceCalls, 1);
      expect(wire.mempoolCalls, 1);

      // Second attempt at nextInterval(1), third nextInterval(2) later —
      // and not a moment earlier.
      await nextTick(tester, nextInterval(1));
      expect(wire.binanceCalls, 2);
      await tester.pump(nextInterval(2) - const Duration(milliseconds: 1));
      expect(wire.binanceCalls, 2);
      await nextTick(tester, const Duration(milliseconds: 1));
      expect(wire.binanceCalls, 3);
      expect(wire.mempoolCalls, 3);

      container.dispose();
    });

    testWidgets('after an error the next request waits nextInterval(1), '
        'with no retry from Riverpod underneath', (tester) async {
      final wire = _Wire(
        binance: [_binance502, _binanceOk],
        mempool: [_mempoolDown],
      );
      final container = await listen(tester, wire);
      await settle(tester);
      expect(wire.binanceCalls, 1);

      // Riverpod's default retry would rebuild the provider within
      // 200 ms of the error and fire a second request at once.
      await tester.pump(nextInterval(1) - const Duration(milliseconds: 1));
      expect(wire.binanceCalls, 1);

      await nextTick(tester, const Duration(milliseconds: 1));
      expect(wire.binanceCalls, 2);
      expect(
        container.read(priceLiveProvider).value!.source,
        PriceSource.binance,
      );

      container.dispose();
    });

    testWidgets('a mempool.space tick is dated by the payload, not by the '
        'moment it arrived', (tester) async {
      final wire = _Wire(binance: [_binance451], mempool: [_mempoolOk]);
      final container = await listen(tester, wire);
      await settle(tester);

      final tick = container.read(priceLiveProvider).value!;
      expect(tick.observedAt, DateTime.utc(2026, 12, 8, 20, 45, 3));
      expect(tick.ageAt(_now), const Duration(minutes: 4));

      container.dispose();
    });
  });

  group('isLocationRefusal', () {
    DioException status(int code) {
      final options = RequestOptions(path: '/');
      return DioException.badResponse(
        statusCode: code,
        requestOptions: options,
        response: Response<void>(requestOptions: options, statusCode: code),
      );
    }

    test('451 and 403 are refusals of the location', () {
      expect(isLocationRefusal(status(451)), isTrue);
      expect(isLocationRefusal(status(403)), isTrue);
    });

    test('any other failure is not', () {
      expect(isLocationRefusal(status(429)), isFalse);
      expect(isLocationRefusal(status(500)), isFalse);
      expect(
        isLocationRefusal(
          DioException.receiveTimeout(
            timeout: const Duration(seconds: 10),
            requestOptions: RequestOptions(path: '/'),
          ),
        ),
        isFalse,
      );
      expect(isLocationRefusal(const FormatException('bad')), isFalse);
    });
  });
}
