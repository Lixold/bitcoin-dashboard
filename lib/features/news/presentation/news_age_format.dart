import '../../../l10n/generated/app_localizations.dart';
import '../domain/news_age.dart';

/// A headline's age, as the row prints it: "3 h ago", "vor 3 Std.".
String newsAgeAgo(AppL10n l10n, NewsAge age) => switch (age.unit) {
  NewsAgeUnit.justNow => l10n.newsAgeJustNow,
  NewsAgeUnit.minutes => l10n.newsAgeMinutes(age.count),
  NewsAgeUnit.hours => l10n.newsAgeHours(age.count),
  NewsAgeUnit.days => l10n.newsAgeDays(age.count),
};

/// The list's age inside the stale notice: "3 h", "3 Std.".
///
/// The notice only appears once a fetch has failed or the producer has
/// been silent for 45 minutes, so "just now" cannot reach it from the
/// second case; from the first it can, and reads as one minute rather than
/// as a sentence that calls a fresh list old.
String newsDuration(AppL10n l10n, NewsAge age) => switch (age.unit) {
  NewsAgeUnit.justNow => l10n.newsDurationMinutes(1),
  NewsAgeUnit.minutes => l10n.newsDurationMinutes(age.count),
  NewsAgeUnit.hours => l10n.newsDurationHours(age.count),
  NewsAgeUnit.days => l10n.newsDurationDays(age.count),
};
