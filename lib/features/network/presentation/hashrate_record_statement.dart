import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/format/percent_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brand_icon.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../data/hashrate_record_provider.dart';
import '../domain/hashrate_record_snapshot.dart';
import 'hashrate_statement.dart' show hashrateFigure;

/// Whether the hashrate is at its all-time high, and if not, how far below
/// it (thesis F04.2, #120).
///
/// **Its own statement, not part of the weekly trend.** One statement per
/// claim (CLAUDE.md §5): the trend says which way the hashrate went over a
/// week, this one where its level stands against the highest it has ever
/// held. It sits directly below the trend (decision 6).
///
/// **Its own loading and error.** It reads a different mempool.space
/// endpoint on an hourly cadence; one failing says nothing about the
/// other. Three states and no fourth: there is no stale reading to show
/// (decision 7).
class HashrateRecordStatement extends ConsumerWidget {
  const HashrateRecordStatement({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(hashrateRecordProvider);
    return reading.when(
      loading: () => const _RecordLoading(),
      error: (_, _) =>
          _RecordError(onRetry: () => ref.invalidate(hashrateRecordProvider)),
      data: (snapshot) => _RecordData(snapshot: snapshot),
    );
  }
}

// -- Formatting ---------------------------------------------------------------

/// A day of the current week, by its UTC date: the series' days are UTC
/// midnights, and the local calendar could shift one by a day.
String _day(String locale, DateTime day) =>
    DateFormat.MMMd(locale).format(day.toUtc());

/// The record's day, with its year: the record can be more than a year
/// old, and "19 Oct" alone would read as this year.
String _recordDay(String locale, DateTime day) =>
    DateFormat.yMMMd(locale).format(day.toUtc());

// -- Data ---------------------------------------------------------------------

class _RecordData extends StatelessWidget {
  const _RecordData({required this.snapshot});

  final HashrateRecordSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final band = snapshot.band;
    final distance = snapshot.shownDistancePercent;
    final current = hashrateFigure(locale, snapshot.currentAverage);
    final record = hashrateFigure(locale, snapshot.recordAverage);
    final time = DateFormat.Hm(locale).format(snapshot.observedAt.toLocal());

    return Statement(
      category: StatementCategory(
        label: l10n.hashrateRecordCategory,
        isLive: true,
        trailing: [
          l10n.hashrateUpdatedAt(time),
          l10n.hashrateRecordRefreshCadence,
        ],
      ),
      verdict: StatementVerdict(
        verdict: band.key.label(l10n),
        badgeLabel: l10n.hashrateRecordBadge(
          formatSignedPercent(locale, distance),
        ),
        tone: band.tone,
        infoLabel: l10n.hashrateRecordInfoTrigger,
        onInfo: () => _showInfo(context, l10n),
      ),
      figures: _CurrentAverage(value: current),
      insight: InsightPill(
        category: l10n.hashrateRecordInsightCategory,
        text: band.key.insight(
          l10n,
          distance: formatPercent(locale, distance.abs()),
          current: current,
          record: record,
        ),
        tone: band.tone,
      ),
      evidence: _Evidence(
        snapshot: snapshot,
        locale: locale,
        current: current,
        record: record,
      ),
    );
  }
}

/// The current 7-day mean: a serif figure, its unit, and the sentence that
/// says it is the same measure as the record.
class _CurrentAverage extends StatelessWidget {
  const _CurrentAverage({required this.value});

  final String value;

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
            l10n.hashrateRecordFigureLabel.toUpperCase(),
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
                value,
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
            l10n.hashrateRecordCurrentNote,
            style: AppTypography.bodyMedium.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// The evidence: the two 7-day means the distance compares, when the
/// record week ended and which days the current one covers.
class _Evidence extends StatelessWidget {
  const _Evidence({
    required this.snapshot,
    required this.locale,
    required this.current,
    required this.record,
  });

  final HashrateRecordSnapshot snapshot;
  final String locale;
  final String current;
  final String record;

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
            l10n.hashrateRecordEvidenceTitle.toUpperCase(),
            style: AppTypography.monoLabel.copyWith(color: neutral),
          ),
          const SizedBox(height: AppSpacing.s2),
          _AverageRow(label: l10n.hashrateLastWeek, value: current),
          _AverageRow(
            label: l10n.hashrateRecordHighest,
            value: record,
            isLast: true,
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            l10n.hashrateRecordNote(
              _recordDay(locale, snapshot.recordEnd),
              l10n.hashrateDateRange(
                _day(locale, snapshot.currentStart),
                _day(locale, snapshot.currentEnd),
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
            l10n.hashrateRecordInfoTitle,
            style: AppTypography.displayMedium.copyWith(color: scheme.primary),
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            l10n.hashrateRecordInfoBody,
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
class _RecordLoading extends StatelessWidget {
  const _RecordLoading();

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return Statement(
      category: StatementCategory(
        label: l10n.hashrateRecordCategory,
        trailing: [l10n.hashrateRecordLoading],
      ),
      figures: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LoadingSkeleton(width: 220, height: 36),
            SizedBox(height: AppSpacing.s4),
            LoadingSkeleton(width: 200, height: 56),
          ],
        ),
      ),
      insight: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
        child: const LoadingSkeleton(height: 96, radius: 10),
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

/// mempool.space did not answer, or sent a series that fails the contract
/// checks of decision 8.
class _RecordError extends StatelessWidget {
  const _RecordError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppL10n.of(context);

    return Statement(
      category: StatementCategory(label: l10n.hashrateRecordCategory),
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
                    l10n.hashrateRecordErrorTitle,
                    style: AppTypography.displaySmall.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s3),
            Text(
              l10n.hashrateRecordErrorBody,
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
