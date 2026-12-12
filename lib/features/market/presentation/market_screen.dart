import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/market/market_provider.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_header.dart';
import '../../settings/data/money_display_provider.dart';
import '../../settings/presentation/currency_picker_sheet.dart';
import '../data/average_provider.dart';
import '../data/sentiment_provider.dart';
import 'average_statement.dart';
import 'dominance_statement.dart';
import 'sentiment_section_states.dart';
import 'sentiment_statement.dart';

/// Market section — three statements: how the mood stands and how it sits
/// in its own month (#47), how far the price sits from its 200-week
/// average (#35), and how much of the crypto market Bitcoin holds (#30,
/// moved here from the price screen in #226).
///
/// Three documents from three places feed them, and each statement shows
/// its own loading and error state: one of them failing says nothing
/// about the others. The composite market status (F02.1) is phase 4 and
/// is not stubbed.
class MarketScreen extends ConsumerWidget {
  const MarketScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sentimentAsync = ref.watch(sentimentProvider);
    final money = ref.watch(moneyDisplayProvider);

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(sentimentProvider)
            ..invalidate(longTermAverageProvider)
            ..invalidate(marketProvider);
        },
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
                      // The pill names the unit the 200-week statement's
                      // two amounts and the market capitalisation are in,
                      // and opens the sheet that changes it — as on the
                      // price screen.
                      AppHeader(
                        currency: money.currency,
                        onCurrencyTap: () => CurrencyPickerSheet.show(context),
                      ),
                      const SizedBox(height: AppSpacing.s6),
                      sentimentAsync.when(
                        loading: () => const SentimentLoading(),
                        error: (_, _) => SentimentError(
                          onRetry: () => ref.invalidate(sentimentProvider),
                        ),
                        data: (index) => SentimentStatement(index: index),
                      ),
                      const SizedBox(height: AppSpacing.s7),
                      const AverageSection(),
                      const SizedBox(height: AppSpacing.s7),
                      const DominanceSection(),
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
