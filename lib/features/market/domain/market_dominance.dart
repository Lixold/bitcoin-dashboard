import '../../../core/bands/band_scale.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';

/// How Bitcoin's share of the crypto market reads.
///
/// Every key names a level of the one share the payload carries, never a
/// direction: without a series the statement cannot know whether the share
/// is rising or falling (#263).
///
/// The key resolves its own words through `AppL10n`, so no screen maps it
/// to ARB getters (CLAUDE.md §5).
enum DominanceVerdict {
  high,
  moderate,
  low;

  /// The one-word verdict.
  String label(AppL10n l10n) => switch (this) {
    DominanceVerdict.high => l10n.marketDominanceVerdictHigh,
    DominanceVerdict.moderate => l10n.marketDominanceVerdictModerate,
    DominanceVerdict.low => l10n.marketDominanceVerdictLow,
  };

  /// The badge beside the verdict.
  String badge(AppL10n l10n) => switch (this) {
    DominanceVerdict.high => l10n.marketDominanceBadgeHigh,
    DominanceVerdict.moderate => l10n.marketDominanceBadgeModerate,
    DominanceVerdict.low => l10n.marketDominanceBadgeLow,
  };
}

/// The three levels of Bitcoin's share, in percent — the matrix of issue
/// #30 (#99 moved it onto the #52 mechanism).
///
/// **Both bounds belong to the level above them**, as in
/// `athDistanceScale`: exactly 45.0 % is already moderate, exactly 55.0 % is
/// already high.
const BandScale<DominanceVerdict> dominanceScale =
    BandScale<DominanceVerdict>(<Band<DominanceVerdict>>[
      Band(DominanceVerdict.low, from: 0, tone: StatementTone.warning),
      Band(
        DominanceVerdict.moderate,
        from: MarketDominance.lowThreshold,
        tone: StatementTone.neutral,
      ),
      Band(
        DominanceVerdict.high,
        from: MarketDominance.highThreshold,
        tone: StatementTone.positive,
      ),
    ]);

/// Bitcoin's share of the total crypto market capitalisation, as a
/// verdict the screen can state in words.
///
/// The market capitalisation the share is a share *of* is not part of
/// this class. It is evidence under the statement, never the statement:
/// on its own a total in the trillions answers no question the reader
/// asked.
class MarketDominance {
  const MarketDominance({required this.share, required this.band});

  /// Threshold matrix from issue #30, as two named numbers — the bounds
  /// of [dominanceScale]. [verdictFor] is tested on both boundaries.
  static const double lowThreshold = 45;
  static const double highThreshold = 55;

  /// Bitcoin's share, in percent.
  final double share;

  /// What the rest of the market holds, in percent — the second bar.
  ///
  /// Derived rather than read: the payload carries one share, and a
  /// remainder computed anywhere else would be a second definition of
  /// the same number.
  double get rest => (100 - share).clamp(0.0, 100.0);

  /// The level the share reads as, with its tone.
  final Band<DominanceVerdict> band;

  /// The level's key — what the statement says.
  DominanceVerdict get verdict => band.key;

  /// Derives the statement, or returns `null` when the share is missing
  /// or outside the range a share can occupy.
  static MarketDominance? from(double? share) {
    if (share == null || share < 0 || share > 100) return null;
    return MarketDominance(share: share, band: dominanceScale.bandFor(share));
  }

  /// The key of the band [share] falls into.
  static DominanceVerdict verdictFor(double share) =>
      dominanceScale.bandFor(share).key;
}
