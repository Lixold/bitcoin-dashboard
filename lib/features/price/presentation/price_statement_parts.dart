import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_sizes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brand_icon.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/market_snapshot.dart';

/// The headline number and the unit that says what it counts.
class PriceFigure extends StatelessWidget {
  const PriceFigure({
    super.key,
    required this.value,
    required this.unit,
    this.unitBelow = false,
  });

  final String value;
  final String unit;

  /// Sets the unit on its own line under the value rather than beside it.
  ///
  /// For a unit that is a phrase rather than a word — the `ALL` range's
  /// "since Jul 19, 2010, from $0.09" — beside an amount: the two together
  /// are wider than a phone, and a phrase squeezed into what the amount
  /// leaves over wraps to a column of single words.
  final bool unitBelow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (unitBelow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: AppTypography.displayLarge.copyWith(
              color: scheme.onSurface,
              fontFeatures: AppTypography.figureFeatures,
            ),
          ),
          const SizedBox(height: AppSpacing.s1),
          Text(
            unit,
            style: AppTypography.monoValue.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          value,
          style: AppTypography.displayLarge.copyWith(
            color: scheme.onSurface,
            fontFeatures: AppTypography.figureFeatures,
          ),
        ),
        const SizedBox(width: AppSpacing.s2),
        Flexible(
          child: Text(
            unit,
            style: AppTypography.monoValue.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// One `label · value` line under a statement.
class PriceEvidenceRow extends StatelessWidget {
  const PriceEvidenceRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outline)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label.toUpperCase(),
              style: AppTypography.monoLabel.copyWith(
                color: AppColors.neutralFor(theme.brightness),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.s4),
          // Both halves flex. A German label is longer than its English
          // counterpart and an amount is longer than a share, so a fixed
          // side would push the other off the row on a narrow phone.
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppTypography.monoValue.copyWith(
                fontSize: 12,
                color: scheme.onSurface,
                fontFeatures: AppTypography.figureFeatures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether a notice reports something the reader should act on.
///
/// The amber outline is what makes a remark register at a glance, which is
/// why not every remark may have it: a rate that is simply from Friday is
/// the normal case, and a screen that flags it every weekend teaches the
/// reader to ignore the colour when it does mean something.
enum PriceNoticeTone {
  /// States a fact about the figures — where the rate is from, that no
  /// conversion was needed. Outline and text sit in the neutral pair.
  neutral,

  /// Something is old or missing. Amber outline, as everything on this
  /// screen that qualifies a figure has been so far.
  warning,
}

/// The lozenge every notice on this screen is set in: an amber outline,
/// mono caps, and the alert glyph when the state has earned it.
///
/// Three statements sit on this screen and each can qualify its figures.
/// One shape for all of them is what keeps "this is three quarters of an
/// hour old" and "this series is too short" reading as the same *kind* of
/// remark, told apart by what they say rather than by how they look.
class PriceNoticePill extends StatelessWidget {
  const PriceNoticePill({
    super.key,
    required this.text,
    this.tone = PriceNoticeTone.warning,
    this.showAlert = false,
  });

  /// Already localised and already upper-cased by its caller — the copy
  /// differs per notice and so does where the casing belongs.
  final String text;

  /// Whether the remark is a warning or a statement of fact.
  final PriceNoticeTone tone;

  /// The glyph is the second stage, not decoration: it marks the notices
  /// that mean something is wrong rather than merely old.
  final bool showAlert;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final warning = AppColors.warningFor(theme.brightness);
    final isWarning = tone == PriceNoticeTone.warning;

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.pillPaddingHorizontal,
          vertical: AppSpacing.s2,
        ),
        decoration: BoxDecoration(
          border: Border.all(color: isWarning ? warning : scheme.outline),
          borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showAlert) ...[
              BrandIcon(
                UiGlyph.alert,
                size: AppSizes.pillGlyph,
                color: warning,
              ),
              const SizedBox(width: AppSpacing.pillGlyphGap),
            ],
            Flexible(
              child: Text(
                text,
                style: AppTypography.monoCaption.copyWith(
                  color: isWarning ? scheme.onSurface : scheme.onSurfaceVariant,
                  letterSpacing: AppTypography.pillCaptionLetterSpacing,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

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

    return PriceNoticePill(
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
