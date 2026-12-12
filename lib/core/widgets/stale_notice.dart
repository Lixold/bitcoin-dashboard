import 'package:flutter/material.dart';

import '../../l10n/generated/app_localizations.dart';
import '../format/age_format.dart';
import '../market/market_snapshot.dart';
import 'notice_pill.dart';

/// The age hint, in its two stages.
///
/// At [PayloadFreshness.stale] the line turns amber and the live dot is
/// already gone. At [PayloadFreshness.longStale] it gains the alert glyph:
/// a few missed runs are a hiccup, a much longer silence means nobody is
/// writing. Where each stage starts is the payload's to say, by its
/// producer's cadence, not this widget's. **The figures stay in both
/// stages** — this says how old they are, it does not withdraw them.
///
/// It takes the stamp and the age rather than a payload: the documents
/// that report an age through it are not all the same type.
class StaleNotice extends StatelessWidget {
  const StaleNotice({
    super.key,
    required this.fetchedAt,
    required this.age,
    required this.freshness,
  });

  final DateTime fetchedAt;
  final Duration age;
  final PayloadFreshness freshness;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();

    return NoticePill(
      text: l10n
          .dataStaleNotice(formatAge(l10n, age), formatStamp(locale, fetchedAt))
          .toUpperCase(),
      showAlert: freshness == PayloadFreshness.longStale,
    );
  }
}
