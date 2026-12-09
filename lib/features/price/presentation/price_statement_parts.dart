import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_sizes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brand_icon.dart';
import '../../../core/widgets/notice_pill.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/market_snapshot.dart';

/// The age hint, in its two stages.
///
/// Past 45 minutes the line turns amber and the live dot is already gone.
/// Past 24 hours it gains the alert glyph: three quarters of an hour is a
/// hiccup, a full day means nobody is writing. **The figures stay in both
/// stages** — this says how old they are, it does not withdraw them.
///
/// It takes the stamp and the age rather than a payload: three documents
/// on this screen report an age and they are not the same type.
class PriceStaleNotice extends StatelessWidget {
  const PriceStaleNotice({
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
          .priceMarketStaleNotice(
            priceAge(l10n, age),
            priceStamp(locale, fetchedAt),
          )
          .toUpperCase(),
      showAlert: freshness == PayloadFreshness.longStale,
    );
  }
}

/// One section's failure: the glyph, what could not be reached, what is
/// unaffected, and a retry the reader chooses.
///
/// Two documents feed this screen and either can fail on its own, so the
/// block takes its copy rather than naming a source. Both failing at once
/// shows two of these, which is the truth — they are two documents, and
/// a single merged message would hide that one of them may have come
/// back.
class PriceErrorBlock extends StatelessWidget {
  const PriceErrorBlock({
    super.key,
    required this.title,
    required this.body,
    required this.onRetry,
  });

  final String title;
  final String body;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppL10n.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              BrandIcon(
                UiGlyph.alert,
                size: AppSizes.titleGlyph,
                color: AppColors.warningFor(theme.brightness),
              ),
              const SizedBox(width: AppSpacing.s3),
              Flexible(
                child: Text(
                  title,
                  style: AppTypography.displaySmall.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            body,
            style: AppTypography.bodyLarge.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.s4),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s4),
              side: BorderSide(color: scheme.outline),
              shape: const StadiumBorder(),
            ),
            child: Text(
              l10n.priceMarketRetry.toUpperCase(),
              style: AppTypography.monoLabel.copyWith(color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

// -- Formatting helpers -----------------------------------------------------

/// The producer's timestamp, in the reader's locale and local zone.
String priceStamp(String locale, DateTime fetchedAt) =>
    DateFormat.yMMMd(locale).add_Hm().format(fetchedAt.toLocal());

/// An age in the largest unit that still says something.
///
/// Under a minute it says "just now", then minutes up to an hour, then
/// hours up to a day, then days. "vor 4320 Min." is technically the same
/// fact and tells the reader nothing; "0 min ago" is not something a
/// person says. An age below zero — a source whose clock runs ahead of
/// the device's — reads as "just now" too: the price is as fresh as it
/// can be, and a negative minute count is not an age.
String priceAge(AppL10n l10n, Duration age) {
  if (age < const Duration(minutes: 1)) return l10n.priceMarketAgeJustNow;
  if (age.inHours < 1) return l10n.priceMarketAgeMinutes(age.inMinutes);
  if (age.inDays < 1) return l10n.priceMarketAgeHours(age.inHours);
  return l10n.priceMarketAgeDays(age.inDays);
}
