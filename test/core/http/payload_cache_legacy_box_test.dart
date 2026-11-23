import 'package:bitcoin_dashboard/core/http/payload_cache.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/harness.dart';

/// A cached payload `hive` 2.2.3 wrote is still served after the switch to
/// `hive_ce` (#139). The issue allows the cache to be dropped; it is not,
/// and this pins that.
void main() {
  setUpTestHive(
    boxes: const [PayloadCache.boxName],
    seedFrom: legacyBoxFixtures,
  );

  test('a payload cached by hive 2.2.3 is read unchanged', () async {
    const market = PayloadCache(key: 'market', ttl: Duration(minutes: 15));

    final cached = await market.read();

    expect(cached, isNotNull);
    expect(cached!.cachedAt, DateTime.utc(2026, 11, 23, 10));
    expect(cached.payload, loadJsonFixture('market.json'));
  });
}
