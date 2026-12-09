import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'market_error_block.dart';
import 'sentiment_sparkline.dart';

// -- Error ------------------------------------------------------------------

/// The index could not be read: what failed, what still works, and a
/// retry.
class SentimentError extends StatelessWidget {
  const SentimentError({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    // The body names what still works: this source has nothing to do with
    // the price or the network figures.
    return MarketErrorBlock(
      category: l10n.marketSentimentCategory,
      title: l10n.marketSentimentErrorTitle,
      body: l10n.marketSentimentErrorBody,
      retryLabel: l10n.marketSentimentRetry,
      onRetry: onRetry,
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
