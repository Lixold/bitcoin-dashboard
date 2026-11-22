import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/format/money_display_provider.dart';
import '../../../core/format/percent_format.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/progress_meter.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/ath_distance.dart';
import '../domain/market_snapshot.dart';
import 'price_statement_parts.dart';

/// How far below its record the price stands.
class AthStatement extends StatelessWidget {
  const AthStatement({
    super.key,
    required this.distance,
    required this.snapshot,
    required this.freshness,
    required this.now,
  });

  final AthDistance distance;
  final MarketSnapshot snapshot;
  final PayloadFreshness freshness;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final tone = _tone(distance.verdict);

    return Statement(
      category: StatementCategory(
        label: l10n.priceAthCategory,
        isLive: freshness == PayloadFreshness.fresh,
        trailing: [
          l10n.priceMarketAsOf(priceStamp(locale, snapshot.fetchedAt)),
          priceAge(l10n, snapshot.ageAt(now)),
        ],
      ),
      notice: freshness == PayloadFreshness.fresh
          ? null
          : PriceStaleNotice(
              fetchedAt: snapshot.fetchedAt,
              age: snapshot.ageAt(now),
              freshness: freshness,
            ),
      verdict: StatementVerdict(
        verdict: _verdictLabel(l10n, distance.verdict),
        badgeLabel: _badgeLabel(l10n, distance.verdict),
        tone: tone,
        // The explanation fits in a sentence, so the trigger carries it
        // rather than promising a sheet — see [InfoTrigger].
        infoLabel: l10n.priceAthInfoTrigger,
      ),
      // At or above the published high there is no distance to print.
      // The verdict word and its badge carry the reading instead: a `0`
      // under "% below the high" would be a figure claiming something the
      // price is not doing.
      figures: distance.verdict == AthVerdict.atOrAbove
          ? null
          : PriceFigure(
              value: formatPercent(locale, distance.percentBelow),
              unit: l10n.priceAthFigureUnit,
            ),
      evidence: _AthEvidence(
        distance: distance,
        snapshot: snapshot,
        tone: tone,
        now: now,
      ),
    );
  }

  StatementTone _tone(AthVerdict verdict) => switch (verdict) {
    // Amber, not green. Little room above is this product's overheated
    // zone, not its good news — the design says so explicitly.
    AthVerdict.atOrAbove => StatementTone.warning,
    AthVerdict.near => StatementTone.warning,
    AthVerdict.correction => StatementTone.neutral,
    AthVerdict.deep => StatementTone.negative,
  };

  String _verdictLabel(AppL10n l10n, AthVerdict verdict) => switch (verdict) {
    AthVerdict.atOrAbove => l10n.priceAthVerdictAtOrAbove,
    AthVerdict.near => l10n.priceAthVerdictNear,
    AthVerdict.correction => l10n.priceAthVerdictCorrection,
    AthVerdict.deep => l10n.priceAthVerdictDeep,
  };

  String _badgeLabel(AppL10n l10n, AthVerdict verdict) => switch (verdict) {
    AthVerdict.atOrAbove => l10n.priceAthBadgeAtOrAbove,
    AthVerdict.near => l10n.priceAthBadgeNear,
    AthVerdict.correction => l10n.priceAthBadgeCorrection,
    AthVerdict.deep => l10n.priceAthBadgeDeep,
  };
}

/// The record the distance is measured from, and how far along it the
/// price stands.
class _AthEvidence extends ConsumerWidget {
  const _AthEvidence({
    required this.distance,
    required this.snapshot,
    required this.tone,
    required this.now,
  });

  final AthDistance distance;
  final MarketSnapshot snapshot;
  final StatementTone tone;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final money = ref.watch(moneyDisplayProvider);
    final currency = snapshot.currency;
    final high = snapshot.ath;
    final athDate = snapshot.athDate;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.evidenceMaxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ProgressMeter(
            percent: distance.percentOfHigh,
            fill: tone.colorFor(theme.brightness),
            topLeft: l10n.priceAthMeterNow(
              formatPercent(locale, distance.percentOfHigh),
            ),
            topRight: l10n.priceAthMeterTop,
          ),
          const SizedBox(height: AppSpacing.s5),
          // The amount needs a currency to be labelled with, and the
          // payload is where that comes from. Without it the row is left
          // out rather than shown under a guessed symbol — and the same
          // while the rate that would convert it is still on its way.
          if (high != null && currency != null && !money.isPending)
            PriceEvidenceRow(
              label: l10n.priceAthEvidenceAth,
              value: money.format(locale, high, from: currency),
            ),
          if (athDate != null)
            PriceEvidenceRow(
              label: l10n.priceAthEvidenceDate,
              value: l10n.priceAthEvidenceDateValue(
                DateFormat.yMMMd(locale).format(athDate.toLocal()),
                now.toUtc().difference(athDate).inDays,
              ),
            ),
        ],
      ),
    );
  }
}
