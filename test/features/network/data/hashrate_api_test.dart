import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bitcoin_dashboard/features/network/data/hashrate_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers every request with [body] and [status], and records every URL
/// asked for. Replacing the adapter rather than faking [Dio] keeps the
/// real request path in the test, as `mempool_api_test.dart` does.
///
/// A [String] body is sent as it is, so the captured bytes reach dio's
/// decoder with their literals untouched: re-encoding the decoded fixture
/// would rewrite the 21-digit integers the payload actually sends.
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
  'test/support/fixtures/mempool-space-hashrate-1m.json',
).readAsStringSync();

final DateTime _now = DateTime.utc(2026, 11, 21, 14, 52);

HashrateApi _api(_FakeAdapter adapter) {
  final dio = Dio()..httpClientAdapter = adapter;
  addTearDown(dio.close);
  return HashrateApi(dio, () => _now);
}

void main() {
  test('reads the one endpoint on mempool.space and no other host', () async {
    final adapter = _FakeAdapter(_captured());

    await _api(adapter).fetch();

    expect(adapter.requested.map((uri) => uri.toString()), [
      'https://mempool.space/api/v1/mining/hashrate/1m',
    ]);
  });

  test('parses the reading and stamps it with the fetch time', () async {
    final snapshot = await _api(_FakeAdapter(_captured())).fetch();

    expect(snapshot.lastWeekEnd, DateTime.utc(2026, 11, 20));
    expect(snapshot.shownChangePercent, 8.5);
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
