/// The unit a relative age is stated in.
enum NewsAgeUnit { justNow, minutes, hours, days }

/// How long ago something happened, rounded down to the largest whole
/// unit: "5 min", "3 h", "2 days".
///
/// Used twice on the News screen — a headline's age, read with the
/// headline as its date, and the age of the whole list in the stale
/// notice. The wording lives in the ARB files; this only decides the unit
/// and the count, so both locales round the same way.
class NewsAge {
  const NewsAge(this.unit, this.count);

  /// The age of [then] at [now].
  ///
  /// Under a minute — or a moment in the future, which a publisher's clock
  /// can produce — reads as "just now" rather than as a negative age.
  factory NewsAge.between(DateTime then, DateTime now) {
    final elapsed = now.toUtc().difference(then.toUtc());
    if (elapsed.inMinutes < 1) return const NewsAge(NewsAgeUnit.justNow, 0);
    if (elapsed.inHours < 1) {
      return NewsAge(NewsAgeUnit.minutes, elapsed.inMinutes);
    }
    if (elapsed.inDays < 1) return NewsAge(NewsAgeUnit.hours, elapsed.inHours);
    return NewsAge(NewsAgeUnit.days, elapsed.inDays);
  }

  final NewsAgeUnit unit;
  final int count;

  @override
  bool operator ==(Object other) =>
      other is NewsAge && other.unit == unit && other.count == count;

  @override
  int get hashCode => Object.hash(unit, count);

  @override
  String toString() => 'NewsAge($unit, $count)';
}
