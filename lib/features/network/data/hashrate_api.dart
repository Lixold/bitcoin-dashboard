import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/http/dio_provider.dart';
import '../../../core/time/clock.dart';
import '../domain/hashrate_snapshot.dart';

/// The one mempool.space endpoint the hashrate statement reads.
///
/// No new host: mempool.space is already an outbound host in ADR-0002.
/// The path is the one-month window, not the `3d` ADR-0005 listed before
/// #116: three days carry too few points for a weekly trend.
///
/// Takes the clock rather than reading it, as `DifficultyApi` does: the
/// response's timestamps are day boundaries, so the moment the reading
/// records is the moment this call returned.
class HashrateApi {
  HashrateApi(this._dio, this._now);

  static const String url = 'https://mempool.space/api/v1/mining/hashrate/1m';

  final Dio _dio;
  final Clock _now;

  Future<HashrateSnapshot> fetch() async {
    final response = await _dio.get<Map<String, dynamic>>(url);
    final data = response.data;
    if (data == null) {
      throw const FormatException('Empty body from mempool.space $url');
    }
    return HashrateSnapshot.fromJson(data, observedAt: _now());
  }
}

final hashrateApiProvider = Provider<HashrateApi>((ref) {
  return HashrateApi(ref.watch(dioProvider), ref.watch(clockProvider));
});
