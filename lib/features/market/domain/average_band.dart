import '../../../core/bands/band_scale.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';

/// The five bands the distance to the 200-week average is read in (#35).
///
/// The key resolves its own copy through [AppL10n], the way
/// `SentimentBand` does: a label that names the band and a claim that
/// says what being in it means.
enum AverageBand {
  belowAverage,
  nearAverage,
  usual,
  stretched,
  extreme;

  /// The band's own words — the verdict the statement shows.
  String label(AppL10n l10n) => switch (this) {
    AverageBand.belowAverage => l10n.marketAverageBandBelow,
    AverageBand.nearAverage => l10n.marketAverageBandNear,
    AverageBand.usual => l10n.marketAverageBandUsual,
    AverageBand.stretched => l10n.marketAverageBandStretched,
    AverageBand.extreme => l10n.marketAverageBandExtreme,
  };

  /// What being in this band says about the price against its own
  /// history — the statement's insight sentence.
  ///
  /// **A valuation, never advice.** Each claim describes where the price
  /// sits against its long-term average and how often it has sat there;
  /// none suggests buying, selling or holding (functional requirements,
  /// "Valuation, not advice").
  String claim(AppL10n l10n) => switch (this) {
    AverageBand.belowAverage => l10n.marketAverageClaimBelow,
    AverageBand.nearAverage => l10n.marketAverageClaimNear,
    AverageBand.usual => l10n.marketAverageClaimUsual,
    AverageBand.stretched => l10n.marketAverageClaimStretched,
    AverageBand.extreme => l10n.marketAverageClaimExtreme,
  };
}

/// Where the five bands lie on the distance to the 200-week average, in
/// percent, and how a reading inside each is taken.
///
/// **The boundaries are the maintainer's, decided in #35** against the
/// whole published history: a median of +72 % since 2018, 90 % of those
/// weeks below +235 %, cycle peaks at +1244 % (2017), +478 % (2021) and
/// +144 % (2024), and 62 of 657 weeks since 2014 below the average. Every
/// lower bound is inclusive: 0 % is already near the average, 50 % is
/// already the usual premium.
///
/// **The tone is how unusual the position is, not a direction.** Below
/// the average and far above it both read `negative` — both are rare —
/// and the usual premium is the `positive` one. Neither end is a buying
/// or a selling signal, and the colour must not say otherwise.
const BandScale<AverageBand> averageDistanceScale =
    BandScale<AverageBand>(<Band<AverageBand>>[
      Band(
        AverageBand.belowAverage,
        // The lowest band catches everything below the next bound, so its
        // own bound only orders it; the distance has no floor above −100 %.
        from: double.negativeInfinity,
        tone: StatementTone.negative,
      ),
      Band(AverageBand.nearAverage, from: 0, tone: StatementTone.neutral),
      Band(AverageBand.usual, from: 50, tone: StatementTone.positive),
      Band(AverageBand.stretched, from: 150, tone: StatementTone.warning),
      Band(AverageBand.extreme, from: 300, tone: StatementTone.negative),
    ]);
