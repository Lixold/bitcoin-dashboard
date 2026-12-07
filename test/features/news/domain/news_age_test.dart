import 'package:bitcoin_dashboard/features/news/domain/news_age.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime _now = DateTime.utc(2026, 12, 7, 21, 15, 32);

NewsAge _ago(Duration d) => NewsAge.between(_now.subtract(d), _now);

void main() {
  group('NewsAge.between, with a frozen clock', () {
    test('under a minute is just now', () {
      expect(_ago(Duration.zero), const NewsAge(NewsAgeUnit.justNow, 0));
      expect(
        _ago(const Duration(seconds: 59)),
        const NewsAge(NewsAgeUnit.justNow, 0),
      );
    });

    test('a moment in the future is just now, not a negative age', () {
      expect(
        NewsAge.between(_now.add(const Duration(minutes: 5)), _now),
        const NewsAge(NewsAgeUnit.justNow, 0),
      );
    });

    test('minutes up to the hour, rounded down', () {
      expect(
        _ago(const Duration(minutes: 1)),
        const NewsAge(NewsAgeUnit.minutes, 1),
      );
      expect(
        _ago(const Duration(minutes: 59, seconds: 59)),
        const NewsAge(NewsAgeUnit.minutes, 59),
      );
    });

    test('hours up to the day, rounded down', () {
      expect(
        _ago(const Duration(hours: 1)),
        const NewsAge(NewsAgeUnit.hours, 1),
      );
      expect(
        _ago(const Duration(hours: 23, minutes: 59)),
        const NewsAge(NewsAgeUnit.hours, 23),
      );
    });

    test('days from there on', () {
      expect(_ago(const Duration(days: 1)), const NewsAge(NewsAgeUnit.days, 1));
      expect(
        _ago(const Duration(days: 3, hours: 5)),
        const NewsAge(NewsAgeUnit.days, 3),
      );
    });

    test('compares instants, whatever their time zone', () {
      final then = DateTime.parse('2026-12-07T22:10:16+02:00');
      expect(NewsAge.between(then, _now), const NewsAge(NewsAgeUnit.hours, 1));
    });
  });
}
