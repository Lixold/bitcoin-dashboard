import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_sizes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brand_icon.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'sentiment_sparkline.dart';

// -- Error ------------------------------------------------------------------

/// The index could not be read: what failed, what still works, and a
/// retry.
class SentimentError extends StatelessWidget {
  const SentimentError({super.key, required this.onRetry});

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
          Text(
            l10n.marketSentimentCategory.toUpperCase(),
            style: AppTypography.monoCaption.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.s4),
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
                  l10n.marketSentimentErrorTitle,
                  style: AppTypography.displaySmall.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s3),
          // Names what still works. One section failing should not read
          // as the app failing — and this source has nothing to do with
          // the price or the network figures.
          Text(
            l10n.marketSentimentErrorBody,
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
              l10n.marketSentimentRetry.toUpperCase(),
              style: AppTypography.monoLabel.copyWith(color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

// -- Loading ----------------------------------------------------------------

/// The statement's shape while the index is on its way.
class SentimentLoading extends StatelessWidget {
  const SentimentLoading({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return Statement(
      category: StatementCategory(
        label: l10n.marketSentimentCategory,
        trailing: [l10n.marketSentimentLoadingLabel],
      ),
      figures: const _LoadingFigures(),
      insight: const LoadingSkeleton(height: 44),
      evidence: const _LoadingEvidence(),
    );
  }
}

class _LoadingFigures extends StatelessWidget {
  const _LoadingFigures();

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.evidenceMaxWidth),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The verdict's place, so the screen does not jump when the
          // word arrives.
          LoadingSkeleton(width: 240, height: 36),
          SizedBox(height: AppSpacing.s5),
          LoadingSkeleton(width: 110, height: 10),
          SizedBox(height: AppSpacing.s3),
          LoadingSkeleton(width: 150, height: 34),
          SizedBox(height: AppSpacing.s5),
          LoadingSkeleton(height: 10, radius: 3),
        ],
      ),
    );
  }
}

class _LoadingEvidence extends StatelessWidget {
  const _LoadingEvidence();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.evidenceMaxWidth),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.s5),
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border.all(color: scheme.outline),
          borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LoadingSkeleton(width: 180, height: 10),
            SizedBox(height: AppSpacing.s4),
            // The curve's own height, so the card does not resize under
            // the reader when the window arrives.
            LoadingSkeleton(height: SentimentSparkline.height, radius: 8),
            SizedBox(height: AppSpacing.s3),
            LoadingSkeleton(height: 10),
          ],
        ),
      ),
    );
  }
}
