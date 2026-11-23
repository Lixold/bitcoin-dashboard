import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/time/clock.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/ath_distance.dart';
import '../domain/market_dominance.dart';
import '../domain/market_snapshot.dart';
import '../domain/price_tick.dart';
import '../domain/trading_volume.dart';
import 'ath_statement.dart';
import 'dominance_statement.dart';
import 'price_statement_parts.dart';
import 'volume_statement.dart';

/// The three statements `market.json` carries, in the order the designs put
/// them: the distance to the high, the share of the market, and the
/// trading volume against its mean (#182).
///
/// **A missing field drops one statement, not the section.** `ath`,
/// `btcDominance` and the volume pair are read independently: without the
/// high the distance falls away and the others stay whole, and so on.
/// Without `volume30d` — a payload from before #93, or a run whose
/// upstream request failed — the volume statement is absent rather than
/// a bare 24-hour figure. With none of them there is nothing to say and
/// nothing is drawn — no dash, no empty frame, no substitute line.
class PriceMarketStatements extends ConsumerWidget {
  const PriceMarketStatements({
    super.key,
    required this.snapshot,
    required this.tickAsync,
  });

  final MarketSnapshot snapshot;
  final AsyncValue<PriceTick> tickAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Read rather than called directly: the age is a comparison against
    // now, and a test has to be able to say which now it means. Asking at
    // build time is also what lets a screen left open cross the threshold
    // when the clock does.
    final now = ref.watch(clockProvider)();
    final freshness = snapshot.freshnessAt(now);

    final distance = AthDistance.from(
      high: snapshot.ath,
      price: tickAsync.value?.price,
    );
    final dominance = MarketDominance.from(snapshot.btcDominance);
    final volume = TradingVolume.from(
      today: snapshot.volume24h,
      mean: snapshot.volumeMean,
      days: snapshot.volumeMeanDays,
    );

    final statements = <Widget>[
      if (distance != null)
        AthStatement(
          distance: distance,
          snapshot: snapshot,
          freshness: freshness,
          now: now,
        ),
      if (dominance != null)
        DominanceStatement(
          dominance: dominance,
          snapshot: snapshot,
          freshness: freshness,
          now: now,
        ),
      if (volume != null)
        VolumeStatement(
          volume: volume,
          snapshot: snapshot,
          freshness: freshness,
          now: now,
        ),
    ];

    if (statements.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < statements.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.s7),
          statements[i],
        ],
      ],
    );
  }
}

// -- Error ------------------------------------------------------------------

/// The CDN could not be reached and nothing was cached.
///
/// All three statements fall away together — they rest on one document — and
/// the copy names what still works, so a section that fails does not read
/// as the app failing.
class PriceMarketError extends StatelessWidget {
  const PriceMarketError({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return PriceErrorBlock(
      title: l10n.priceMarketErrorTitle,
      body: l10n.priceMarketErrorBody,
      onRetry: onRetry,
    );
  }
}

// -- Loading ----------------------------------------------------------------

/// Skeletons in the shape the statements will take: an eyebrow, a
/// verdict, a figure, and the evidence block. No verdict word, no number,
/// never a zero.
class PriceMarketLoading extends StatelessWidget {
  const PriceMarketLoading({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return Statement(
      category: StatementCategory(
        label: l10n.priceAthCategory,
        trailing: [l10n.priceMarketLoadingLabel],
      ),
      figures: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LoadingSkeleton(width: 240, height: 34),
          SizedBox(height: AppSpacing.s5),
          LoadingSkeleton(width: 180, height: 44),
        ],
      ),
      evidence: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Statement.evidenceMaxWidth),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LoadingSkeleton(height: 10),
            SizedBox(height: AppSpacing.s4),
            LoadingSkeleton(height: 10),
            SizedBox(height: AppSpacing.s3),
            LoadingSkeleton(height: 10),
          ],
        ),
      ),
    );
  }
}
