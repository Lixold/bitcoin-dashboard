import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/http/dio_provider.dart';
import '../domain/price_tick.dart';

/// The fallback source of the live price: mempool.space's aggregated
/// exchange price (#134).
///
/// Endpoint: `GET /api/v1/prices` — no auth, no key. No new host:
/// mempool.space is already an outbound host in ADR-0002, and this adds a
/// path on it.
///
/// Takes no clock, unlike `BinanceApi`: the payload says when its price
/// was taken, and that is the moment the tick records.
class MempoolPriceApi {
  MempoolPriceApi(this._dio);

  static const String host = 'https://mempool.space';
  static const String path = '/api/v1/prices';

  final Dio _dio;

  Future<PriceTick> latestPrice() async {
    final response = await _dio.get<Map<String, dynamic>>('$host$path');
    final data = response.data;
    if (data == null) {
      throw const FormatException('Empty body from mempool.space $path');
    }
    return PriceTick.fromMempoolPrices(data);
  }
}

final mempoolPriceApiProvider = Provider<MempoolPriceApi>((ref) {
  return MempoolPriceApi(ref.watch(dioProvider));
});
