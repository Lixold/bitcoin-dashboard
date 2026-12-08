import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_sizes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brand_icon.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../navigation/domain/nav_section.dart';

/// The one line above a cached list that says how old it is (decision 7).
///
/// A notice, not an error: the headlines under it are still worth
/// reading, and they stay on screen.
class NewsStaleNotice extends StatelessWidget {
  const NewsStaleNotice({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = AppColors.warningFor(theme.brightness);

    return Container(
      constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.pillPaddingHorizontal,
        vertical: AppSpacing.s2,
      ),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(AppSpacing.radius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BrandIcon(UiGlyph.alert, size: AppSizes.pillGlyph, color: color),
          const SizedBox(width: AppSpacing.pillGlyphGap),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodyMedium.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A valid list with no items: nothing is wrong, there is just nothing to
/// show (decision 7). Drawn as the design system's empty state — a dashed
/// hole, not an error card.
class NewsEmpty extends StatelessWidget {
  const NewsEmpty({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppL10n.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              BrandIcon(
                NavSection.news,
                size: AppSizes.titleGlyph,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.s3),
              Flexible(
                child: Text(
                  l10n.newsEmptyTitle,
                  style: AppTypography.displaySmall.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            l10n.newsEmptyMessage,
            style: AppTypography.bodyLarge.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Nothing cached and the fetch failed: one sentence on what failed and
/// what still works, and a retry the reader chooses.
class NewsError extends StatelessWidget {
  const NewsError({super.key, required this.onRetry});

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
                  l10n.newsErrorTitle,
                  style: AppTypography.displaySmall.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            l10n.newsErrorMessage,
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
              l10n.newsRetry.toUpperCase(),
              style: AppTypography.monoLabel.copyWith(color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

/// First load with nothing cached: rows of shimmer shaped like the rows
/// that will arrive — a meta line and a two-line title.
class NewsLoading extends StatelessWidget {
  const NewsLoading({super.key});

  /// Enough rows to fill a phone screen, not a promise of a count.
  static const int rows = 5;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: AppL10n.of(context).newsLoading,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < rows; i++)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LoadingSkeleton(
                    width: 160,
                    height: AppSizes.skeletonBarHeight,
                  ),
                  SizedBox(height: AppSpacing.s3),
                  LoadingSkeleton(height: 16),
                  SizedBox(height: AppSpacing.s2),
                  LoadingSkeleton(width: 220, height: 16),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
