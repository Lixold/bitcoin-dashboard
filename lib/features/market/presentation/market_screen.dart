import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_header.dart';
import '../data/sentiment_provider.dart';
import 'sentiment_section_states.dart';
import 'sentiment_statement.dart';

/// Market section — currently one statement: how the mood stands, and how
/// it sits in its own month.
///
/// The other market figures (dominance, market capitalisation) already
/// ship inside the price screen from #30 and are deliberately not
/// repeated here; the 200-week average and the combined valuation signal
/// are #35 and are not stubbed. A section with one finished statement is
/// the shape CLAUDE.md §5 asks for.
class MarketScreen extends ConsumerWidget {
  const MarketScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sentimentAsync = ref.watch(sentimentProvider);

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async => ref.invalidate(sentimentProvider),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPad =
                constraints.maxWidth >= AppSpacing.tabletBreakpoint
                ? AppSpacing.screenMarginTablet
                : AppSpacing.screenMarginMobile;

            return ListView(
              padding: EdgeInsets.fromLTRB(
                horizontalPad,
                AppSpacing.s5,
                horizontalPad,
                AppSpacing.screenFootClearance,
              ),
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // No currency pill: the index is a dimensionless
                      // number on a 0–100 scale, which no fiat unit
                      // applies to.
                      const AppHeader(currency: null),
                      const SizedBox(height: AppSpacing.s6),
                      sentimentAsync.when(
                        loading: () => const SentimentLoading(),
                        error: (_, _) => SentimentError(
                          onRetry: () => ref.invalidate(sentimentProvider),
                        ),
                        data: (index) => SentimentStatement(index: index),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
