import '../../../core/bands/band_scale.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';

/// How the distance to the all-time high reads.
///
/// Four levels, not three. [atOrAbove] is not a decoration of [near]: the
/// published high is up to fifteen minutes old, so a live price can stand
/// above it, and every sentence the other three levels use — "the price
/// is n % below the high" — is then false. A level with no sentence of
/// its own would print that falsehood.
///
/// The key resolves its own words through `AppL10n`, so no screen maps it
/// to ARB getters (CLAUDE.md §5).
enum AthVerdict {
  atOrAbove,
  near,
  correction,
  deep;

  /// The one-word verdict.
  String label(AppL10n l10n) => switch (this) {
    AthVerdict.atOrAbove => l10n.priceAthVerdictAtOrAbove,
    AthVerdict.near => l10n.priceAthVerdictNear,
    AthVerdict.correction => l10n.priceAthVerdictCorrection,
    AthVerdict.deep => l10n.priceAthVerdictDeep,
  };

  /// The badge beside the verdict.
  String badge(AppL10n l10n) => switch (this) {
    AthVerdict.atOrAbove => l10n.priceAthBadgeAtOrAbove,
    AthVerdict.near => l10n.priceAthBadgeNear,
    AthVerdict.correction => l10n.priceAthBadgeCorrection,
    AthVerdict.deep => l10n.priceAthBadgeDeep,
  };
}

/// The three levels of the distance below the high, in percent — the
/// matrix of issue #30 (#99 moved it onto the #52 mechanism).
///
/// **Both bounds belong to the level above them.** A price exactly
/// 10.0 % below the high is already a correction, one exactly 35.0 %
/// below is already a deep one — the design writes the upper level as
/// "from {threshold} %".
///
/// Tone: near the high is amber, not green. Little room above is this
/// product's overheated zone, not its good news — the design says so
/// explicitly.
const BandScale<AthVerdict> athDistanceScale =
    BandScale<AthVerdict>(<Band<AthVerdict>>[
      Band(AthVerdict.near, from: 0, tone: StatementTone.warning),
      Band(
        AthVerdict.correction,
        from: AthDistance.nearThreshold,
        tone: StatementTone.neutral,
      ),
      Band(
        AthVerdict.deep,
        from: AthDistance.deepThreshold,
        tone: StatementTone.negative,
      ),
    ]);

/// The level for a live price at or above the published high.
///
/// **Not a band of [athDistanceScale].** It answers a different question
/// — is the live price at or over the high — from a different figure, and
/// is resolved before the scale is consulted. It is declared as a [Band]
/// only so that its tone travels with it the way every other level's
/// does; its [Band.from] is the distance such a price has, which is
/// clamped to zero. Amber, like [AthVerdict.near], for the same reason.
const Band<AthVerdict> athAtOrAboveBand = Band<AthVerdict>(
  AthVerdict.atOrAbove,
  from: 0,
  tone: StatementTone.warning,
);

/// The distance between the live price and the highest price ever
/// recorded, as a verdict the screen can state in words.
///
/// The two figures come from different places on purpose: the high from
/// the fifteen-minute CDN payload, the price from the live socket. That
/// is what makes [atOrAbove] reachable, and it is also why this class
/// takes both rather than reading either.
class AthDistance {
  const AthDistance({
    required this.percentBelow,
    required this.percentOfHigh,
    required this.band,
  });

  /// Threshold matrix from issue #30, as two named numbers — the bounds
  /// of [athDistanceScale]. [verdictFor] is tested on both boundaries.
  static const double nearThreshold = 10;
  static const double deepThreshold = 35;

  /// How far under the high the price stands, in percent. Zero when the
  /// price is at or above it — never negative, because "−2 % below the
  /// high" is a sentence no reader should have to invert.
  final double percentBelow;

  /// What the price is as a share of the high, in percent. The meter's
  /// fill: 100 % is the high, not a target.
  final double percentOfHigh;

  /// The level the distance reads as, with its tone.
  final Band<AthVerdict> band;

  /// The level's key — what the statement says.
  AthVerdict get verdict => band.key;

  /// Derives the distance, or returns `null` when either figure is
  /// missing or the high is not a usable reference.
  ///
  /// A high of zero or less is not a payload this app corrects for — it
  /// would make every percentage a division by nothing. The statement
  /// falls away instead, the same as for an absent field.
  static AthDistance? from({required double? high, required double? price}) {
    if (high == null || price == null || high <= 0) return null;

    final share = price / high * 100;
    final below = (100 - share).clamp(0.0, double.infinity);

    return AthDistance(
      percentBelow: below,
      percentOfHigh: share,
      band: bandFor(percentBelow: below, isAtOrAbove: price >= high),
    );
  }

  /// The level for a distance: the at-or-above guard first, then the
  /// scale.
  static Band<AthVerdict> bandFor({
    required double percentBelow,
    required bool isAtOrAbove,
  }) => isAtOrAbove ? athAtOrAboveBand : athDistanceScale.bandFor(percentBelow);

  /// The key of [bandFor].
  static AthVerdict verdictFor({
    required double percentBelow,
    required bool isAtOrAbove,
  }) => bandFor(percentBelow: percentBelow, isAtOrAbove: isAtOrAbove).key;
}
