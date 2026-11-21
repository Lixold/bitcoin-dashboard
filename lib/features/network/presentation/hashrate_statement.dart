import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brand_icon.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../data/hashrate_provider.dart';
import '../domain/hashrate_snapshot.dart';

/// Whether more or less computing power secures the network than a week
/// ago (thesis F04.2, #116).
///
/// **Its own loading and error, not the section's.** It reads
/// mempool.space every five minutes, like the difficulty statement, but a
/// different endpoint: one failing says nothing about the other.
///
/// **Three states and no fourth.** There is no stale reading to show: the
/// provider keeps no cache, and an error replaces whatever was on screen
/// (decision 6 of #116).
class HashrateStatement extends ConsumerWidget {
  const HashrateStatement({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(hashrateProvider);
    return reading.when(
      loading: () => const _HashrateLoading(),
      error: (_, _) =>
          _HashrateError(onRetry: () => ref.invalidate(hashrateProvider)),
      data: (snapshot) => _HashrateData(snapshot: snapshot),
    );
  }
}

// -- Formatting ---------------------------------------------------------------

/// A hashrate in whole EH/s with the locale's thousands separator
/// ("1,061"). A decimal of an exahash is noise next to a daily swing of
/// about 12 %.
String hashrateFigure(String locale, double hashesPerSecond) =>
    NumberFormat.decimalPattern(
      locale,
    ).format((hashesPerSecond / hashesPerExahash).round());

/// The change to one decimal, without its sign.
String _size(String locale, double change) => NumberFormat.decimalPatternDigits(
  locale: locale,
  decimalDigits: 1,
).format(change.abs());

/// The change with its sign: "+8.5", "−3.4", "0.0".
String _signed(String locale, double change) {
  final size = _size(locale, change);
  if (change > 0) return '+$size';
  if (change < 0) return '−$size';
  return size;
}

/// One day of the series, named by its UTC date: the series' days are UTC
/// midnights, and the local calendar could shift one by a day.
String _day(String locale, DateTime day) =>
    DateFormat.MMMd(locale).format(day.toUtc());

// -- Data ---------------------------------------------------------------------

class _HashrateData extends StatelessWidget {
  const _HashrateData({required this.snapshot});

  final HashrateSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final band = snapshot.trend;
    final change = snapshot.shownChangePercent;
    final time = DateFormat.Hm(locale).format(snapshot.observedAt.toLocal());

    return Statement(
      category: StatementCategory(
        label: l10n.hashrateCategory,
        isLive: true,
        trailing: [
          l10n.hashrateUpdatedAt(time),
          l10n.hashrateRefreshCadence(hashrateRefreshInterval.inMinutes),
        ],
      ),
      verdict: StatementVerdict(
        verdict: band.key.label(l10n),
        badgeLabel: l10n.hashrateBadge(_signed(locale, change)),
        tone: band.tone,
        infoLabel: l10n.hashrateInfoTrigger,
        onInfo: () => _showInfo(context, l10n),
      ),
      figures: _CurrentReading(snapshot: snapshot, locale: locale),
      insight: InsightPill(
        category: l10n.hashrateInsightCategory,
        text: band.key.insight(
          l10n,
          size: _size(locale, change),
          signed: _signed(locale, change),
        ),
        tone: band.tone,
      ),
      evidence: _Evidence(snapshot: snapshot, locale: locale),
    );
  }
}

/// The current reading: a serif figure, its unit, and the sentence that
/// says what it is.
class _CurrentReading extends StatelessWidget {
  const _CurrentReading({required this.snapshot, required this.locale});

  final HashrateSnapshot snapshot;
  final String locale;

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
          Text(
            l10n.hashrateFigureLabel.toUpperCase(),
            style: AppTypography.monoLabel.copyWith(
              color: AppColors.neutralFor(theme.brightness),
            ),
          ),
          const SizedBox(height: AppSpacing.s2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                hashrateFigure(locale, snapshot.currentHashrate),
                style: AppTypography.displayLarge.copyWith(
                  color: scheme.onSurface,
                  fontFeatures: AppTypography.figureFeatures,
                ),
              ),
              const SizedBox(width: AppSpacing.s2),
              Text(
                l10n.hashrateUnit,
                style: AppTypography.monoLabel.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s2),
          Text(
            l10n.hashrateCurrentNote,
            style: AppTypography.bodyMedium.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// The evidence: the two 7-day means the trend compares, and which days
/// they cover.
class _Evidence extends StatelessWidget {
  const _Evidence({required this.snapshot, required this.locale});

  final HashrateSnapshot snapshot;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppL10n.of(context);
    final neutral = AppColors.neutralFor(theme.brightness);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.hashrateEvidenceTitle.toUpperCase(),
            style: AppTypography.monoLabel.copyWith(color: neutral),
          ),
          const SizedBox(height: AppSpacing.s2),
          _AverageRow(
            label: l10n.hashrateLastWeek,
            value: hashrateFigure(locale, snapshot.lastWeekAverage),
          ),
          _AverageRow(
            label: l10n.hashratePreviousWeek,
            value: hashrateFigure(locale, snapshot.previousWeekAverage),
            isLast: true,
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            l10n.hashrateCompareNote(
              l10n.hashrateDateRange(
                _day(locale, snapshot.lastWeekStart),
                _day(locale, snapshot.lastWeekEnd),
              ),
              l10n.hashrateDateRange(
                _day(locale, snapshot.previousWeekStart),
                _day(locale, snapshot.previousWeekEnd),
              ),
            ),
            style: AppTypography.bodyMedium.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            l10n.hashrateSource.toUpperCase(),
            style: AppTypography.monoCaption.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _AverageRow extends StatelessWidget {
  const _AverageRow({
    required this.label,
    required this.value,
    this.isLast = false,
  });

  final String label;
  final String value;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppL10n.of(context);
    final rule = BorderSide(color: scheme.outline);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s3),
      decoration: BoxDecoration(
        border: Border(top: rule, bottom: isLast ? rule : BorderSide.none),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.bodyMedium.copyWith(color: scheme.onSurface),
            ),
          ),
          Text(
            value,
            style: AppTypography.displaySmall.copyWith(
              color: scheme.onSurface,
              fontFeatures: AppTypography.figureFeatures,
            ),
          ),
          const SizedBox(width: AppSpacing.s2),
          Text(
            l10n.hashrateUnit,
            style: AppTypography.monoValue.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showInfo(BuildContext context, AppL10n l10n) {
  final scheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: scheme.surface,
    constraints: const BoxConstraints(maxWidth: 600),
    // The sheet vocabulary of the statements above: 32 px top radius,
    // surface ground, the accent edge that marks an explanation.
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      side: BorderSide(color: scheme.primary, width: 2),
    ),
    builder: (context) => Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s5,
        AppSpacing.s6,
        AppSpacing.s5,
        AppSpacing.s7,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.hashrateInfoTitle,
            style: AppTypography.displayMedium.copyWith(color: scheme.primary),
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            l10n.hashrateInfoBody,
            style: AppTypography.bodyLarge.copyWith(color: scheme.onSurface),
          ),
        ],
      ),
    ),
  );
}

// -- Loading ------------------------------------------------------------------

/// The statement's frame with shimmer where the figures will be, sized
/// like what arrives so the section does not jump.
class _HashrateLoading extends StatelessWidget {
  const _HashrateLoading();

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return Statement(
      category: StatementCategory(
        label: l10n.hashrateCategory,
        trailing: [l10n.hashrateLoading],
      ),
      figures: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LoadingSkeleton(width: 180, height: 36),
            SizedBox(height: AppSpacing.s4),
            LoadingSkeleton(width: 200, height: 56),
          ],
        ),
      ),
      insight: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
        child: const LoadingSkeleton(height: 72, radius: 10),
      ),
      evidence: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
        child: const Column(
          children: [
            LoadingSkeleton(height: 20),
            SizedBox(height: AppSpacing.s4),
            LoadingSkeleton(height: 20),
          ],
        ),
      ),
    );
  }
}

// -- Error --------------------------------------------------------------------

/// mempool.space did not answer, or answered with something unreadable.
class _HashrateError extends StatelessWidget {
  const _HashrateError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppL10n.of(context);

    return Statement(
      category: StatementCategory(label: l10n.hashrateCategory),
      evidence: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                BrandIcon(
                  UiGlyph.alert,
                  size: 20,
                  color: AppColors.warningFor(theme.brightness),
                ),
                const SizedBox(width: AppSpacing.s3),
                Flexible(
                  child: Text(
                    l10n.hashrateErrorTitle,
                    style: AppTypography.displaySmall.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s3),
            Text(
              l10n.hashrateErrorBody,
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
                l10n.networkSectionRetry.toUpperCase(),
                style: AppTypography.monoLabel.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
