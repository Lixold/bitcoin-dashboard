import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/http/dio_provider.dart';
import '../../../core/time/clock.dart';
import '../domain/hashrate_record_snapshot.dart';

/// The mempool.space endpoint the hashrate record statement reads: the
/// whole daily series since 2009 (#120).
///
/// No new host: mempool.space is already an outbound host in ADR-0002.
/// The full series rather than a window, because a record is the highest
/// 7-day mean the network has ever held (ADR-0005). About 430 KB, which is
/// why it is read once an hour and not with the five-minute trend.
class HashrateRecordApi {
  HashrateRecordApi(this._dio, this._now);

  static const String url = 'https://mempool.space/api/v1/mining/hashrate/all';

  final Dio _dio;
  final Clock _now;

  Future<HashrateRecordSnapshot> fetch() async {
    final response = await _dio.get<Map<String, dynamic>>(url);
    final data = response.data;
    if (data == null) {
      throw const FormatException('Empty body from mempool.space $url');
    }
    return HashrateRecordSnapshot.fromJson(data, observedAt: _now());
  }
}

final hashrateRecordApiProvider = Provider<HashrateRecordApi>((ref) {
  return HashrateRecordApi(ref.watch(dioProvider), ref.watch(clockProvider));
});
