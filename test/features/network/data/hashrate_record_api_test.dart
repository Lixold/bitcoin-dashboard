import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bitcoin_dashboard/features/network/data/hashrate_record_api.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_record.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers every request with [body] and [status], and records every URL
/// asked for. Replacing the adapter rather than faking [Dio] keeps the
/// real request path in the test, as `hashrate_api_test.dart` does.
///
/// A [String] body is sent as it is, so the captured bytes reach dio's
/// decoder with their literals untouched.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body, {this.status = 200});

  final Object? body;
  final int status;
  final List<Uri> requested = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requested.add(options.uri);
    final body = this.body;
    return ResponseBody.fromString(
      body is String ? body : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// The capture as mempool.space served it, byte for byte.
String _captured() => File(
  'test/support/fixtures/mempool-space-hashrate-all.json',
).readAsStringSync();

final DateTime _now = DateTime.utc(2026, 11, 22, 8, 27);

HashrateRecordApi _api(_FakeAdapter adapter) {
  final dio = Dio()..httpClientAdapter = adapter;
  addTearDown(dio.close);
  return HashrateRecordApi(dio, () => _now);
}

void main() {
  test('reads the one endpoint on mempool.space and no other host', () async {
    final adapter = _FakeAdapter(_captured());

    await _api(adapter).fetch();

    expect(adapter.requested.map((uri) => uri.toString()), [
      'https://mempool.space/api/v1/mining/hashrate/all',
    ]);
  });

  test('parses the reading and stamps it with the fetch time', () async {
    final snapshot = await _api(_FakeAdapter(_captured())).fetch();

    expect(snapshot.recordEnd, DateTime.utc(2025, 10, 19));
    expect(snapshot.shownDistancePercent, -10.5);
    expect(snapshot.band.key, HashrateRecord.belowRecord);
    expect(snapshot.observedAt, _now);
  });

  test('fails the reading on an error status', () async {
    await expectLater(
      _api(_FakeAdapter(const <String, dynamic>{}, status: 503)).fetch(),
      throwsA(isA<DioException>()),
    );
  });

  test('fails the reading on an empty body', () async {
    await expectLater(_api(_FakeAdapter(null)).fetch(), throwsFormatException);
  });
}
