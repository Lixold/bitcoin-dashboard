import 'package:intl/intl.dart';

import '../../l10n/generated/app_localizations.dart';

/// A producer's timestamp, in the reader's locale and local zone.
String formatStamp(String locale, DateTime at) =>
    DateFormat.yMMMd(locale).add_Hm().format(at.toLocal());

/// An age in the largest unit that still says something.
///
/// Under a minute it says "just now", then minutes up to an hour, then
/// hours up to a day, then days. "vor 4320 Min." is technically the same
/// fact and tells the reader nothing; "0 min ago" is not something a
/// person says. An age below zero — a source whose clock runs ahead of
/// the device's — reads as "just now" too: the figure is as fresh as it
/// can be, and a negative minute count is not an age.
String formatAge(AppL10n l10n, Duration age) {
  if (age < const Duration(minutes: 1)) return l10n.dataAgeJustNow;
  if (age.inHours < 1) return l10n.dataAgeMinutes(age.inMinutes);
  if (age.inDays < 1) return l10n.dataAgeHours(age.inHours);
  return l10n.dataAgeDays(age.inDays);
}
