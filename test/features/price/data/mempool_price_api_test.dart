import 'dart:convert';
import 'dart:typed_data';

import 'package:bitcoin_dashboard/core/http/dio_provider.dart';
import 'package:bitcoin_dashboard/features/price/data/mempool_price_api.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_tick.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fixtures.dart';

/// Answers every request with [body] and keeps what was asked for.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body);

  final String body;

  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

MempoolPriceApi _api(_FakeAdapter adapter) {
  final dio = Dio()..httpClientAdapter = adapter;
  addTearDown(dio.close);
  return MempoolPriceApi(dio);
}

/// The captured answer of 2026-12-08, untouched.
final String _capture = jsonEncode(
  loadJsonFixture('mempool-space-prices.json'),
);

void main() {
  test('reads the dollar price of the capture as a BTCUSD tick', () async {
    final tick = await _api(_FakeAdapter(_capture)).latestPrice();

    expect(tick.source, PriceSource.mempool);
    expect(tick.symbol, 'BTCUSD');
    expect(tick.price, 47635);
    expect(tick.quoteCurrency, 'USD');
  });

  test('dates the tick by the payload, in UTC', () async {
    final tick = await _api(_FakeAdapter(_capture)).latestPrice();

    expect(tick.observedAt, DateTime.utc(2026, 12, 8, 20, 45, 3));
    expect(tick.observedAt.isUtc, isTrue);
  });

  test('asks the endpoint ADR-0002 documents, and no other', () async {
    final adapter = _FakeAdapter(_capture);

    await _api(adapter).latestPrice();

    final request = adapter.lastRequest!;
    expect(request.method, 'GET');
    expect(request.uri.origin, 'https://mempool.space');
    expect(request.uri.path, '/api/v1/prices');
    expect(request.uri.queryParameters, isEmpty);
  });

  test('an empty body is a FormatException, not a null price', () async {
    await expectLater(
      _api(_FakeAdapter('')).latestPrice(),
      throwsA(isA<FormatException>()),
    );
  });

  test('a payload without a numeric USD fails the tick', () async {
    await expectLater(
      _api(_FakeAdapter('{"time":1796762703,"EUR":43838}')).latestPrice(),
      throwsA(isA<FormatException>()),
    );
  });

  test('the provider hands the API the app dio', () async {
    final adapter = _FakeAdapter(_capture);
    final container = ProviderContainer(
      overrides: [
        dioProvider.overrideWith((ref) {
          final dio = Dio()..httpClientAdapter = adapter;
          ref.onDispose(dio.close);
          return dio;
        }),
      ],
    );
    addTearDown(container.dispose);

    await container.read(mempoolPriceApiProvider).latestPrice();

    expect(adapter.lastRequest, isNotNull);
  });
}
