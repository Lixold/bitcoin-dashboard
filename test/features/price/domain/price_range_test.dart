import 'package:bitcoin_dashboard/features/price/domain/market_snapshot.dart';
import 'package:bitcoin_dashboard/features/price/domain/price_range.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ALL reads history-ALL.json and nothing else', () {
    expect(PriceRange.all.key, 'ALL');
    expect(PriceRange.all.path, 'data/history-ALL.json');
    expect(PriceRange.all.cacheKey, 'history-ALL');
  });

  test('only ALL is drawn on the logarithmic scale', () {
    for (final range in PriceRange.values) {
      expect(
        range.scale,
        range == PriceRange.all ? PriceScale.logarithmic : PriceScale.linear,
        reason: range.key,
      );
    }
  });

  test('the fast ranges keep the market thresholds', () {
    for (final range in PriceRange.values.where((r) => r != PriceRange.all)) {
      expect(range.isDaily, isFalse, reason: range.key);
      expect(range.staleAge, marketStaleAge, reason: range.key);
      expect(range.longStaleAge, marketLongStaleAge, reason: range.key);
    }
  });

  test('the daily ALL document is stale past 26 hours and long stale '
      'past 48', () {
    expect(PriceRange.all.isDaily, isTrue);
    expect(PriceRange.all.staleAge, const Duration(hours: 26));
    expect(PriceRange.all.longStaleAge, const Duration(hours: 48));
  });
}
