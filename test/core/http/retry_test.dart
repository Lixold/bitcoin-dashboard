import 'package:bitcoin_dashboard/core/http/retry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('neverRetry declines every attempt', () {
    expect(neverRetry(0, Exception('x')), isNull);
    expect(neverRetry(9, Exception('x')), isNull);
  });
}
