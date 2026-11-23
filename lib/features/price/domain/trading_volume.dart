import '../../../core/bands/band_scale.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';

/// How today's trading reads against the days before it.
///
/// The key resolves its own words through `AppL10n`, so no screen maps it
/// to ARB getters (CLAUDE.md §5).
enum VolumeVerdict {
  quiet,
  usual,
  heavy;

  /// The one-word verdict.
  String label(AppL10n l10n) => switch (this) {
    VolumeVerdict.quiet => l10n.priceVolumeVerdictQuiet,
    VolumeVerdict.usual => l10n.priceVolumeVerdictUsual,
    VolumeVerdict.heavy => l10n.priceVolumeVerdictHeavy,
  };

  /// The badge beside the verdict.
  String badge(AppL10n l10n) => switch (this) {
    VolumeVerdict.quiet => l10n.priceVolumeBadgeQuiet,
    VolumeVerdict.usual => l10n.priceVolumeBadgeUsual,
    VolumeVerdict.heavy => l10n.priceVolumeBadgeHeavy,
  };
}

/// The three levels of today's volume against its mean, in percent —
/// approved on issue #182 from a year of daily readings.
///
/// **Both bounds belong to the level outside them**, as on
/// `priceTrendScale`: exactly −25.0 % is already quiet and exactly
/// +25.0 % is already heavy. On an ascending scale that makes the usual
/// band's lower bound exclusive and the heavy band's inclusive.
///
/// Tone: heavy is a warning because the days of heavy volume are the days
/// the price moves most (median move 2.2 % against 0.6 % on quiet days,
/// measured on #182). Quiet trading is not a risk on its own, so it
/// stays neutral beside the usual band.
const BandScale<VolumeVerdict> volumeScale =
    BandScale<VolumeVerdict>(<Band<VolumeVerdict>>[
      Band(
        VolumeVerdict.quiet,
        from: double.negativeInfinity,
        tone: StatementTone.neutral,
      ),
      Band(
        VolumeVerdict.usual,
        from: -TradingVolume.bandPercent,
        fromIsInclusive: false,
        tone: StatementTone.neutral,
      ),
      Band(
        VolumeVerdict.heavy,
        from: TradingVolume.bandPercent,
        tone: StatementTone.warning,
      ),
    ]);

/// Today's 24-hour volume against the mean of the days before it, as a
/// verdict the screen can state in words.
///
/// The mean covers [days] daily samples. That is 30 for a full window
/// and fewer when the producer's series was short or had gaps — and the
/// statement then names the real count rather than calling it a 30-day
/// average (`market.json` → `volume30d`, ADR-0005).
class TradingVolume {
  const TradingVolume({
    required this.today,
    required this.mean,
    required this.days,
    required this.band,
  });

  /// The width of the usual band either side of the mean, in percent.
  static const double bandPercent = 25;

  /// The longest window the producer averages over, in days.
  static const int fullWindowDays = 30;

  /// The 24-hour volume, in the payload's currency.
  final double today;

  /// The mean daily volume of the window, in the payload's currency.
  final double mean;

  /// How many daily samples [mean] was taken over: 1 to
  /// [fullWindowDays].
  final int days;

  /// The level [changePercent] reads as, with its tone.
  final Band<VolumeVerdict> band;

  /// The level's key — what the statement says.
  VolumeVerdict get verdict => band.key;

  /// How far today's volume sits above (positive) or below (negative)
  /// the mean, in percent.
  double get changePercent => (today / mean - 1) * 100;

  /// Whether the mean covers the whole window.
  bool get isFullWindow => days == fullWindowDays;

  /// Derives the statement, or returns `null` when a figure it needs is
  /// missing or cannot be a volume.
  ///
  /// A zero or negative mean is no baseline to compare against, and a
  /// window outside 1–30 days is not one the producer writes: both drop
  /// the statement rather than print a figure that means nothing.
  static TradingVolume? from({
    required double? today,
    required double? mean,
    required int? days,
  }) {
    if (today == null || mean == null || days == null) return null;
    if (today < 0 || mean <= 0) return null;
    if (days < 1 || days > fullWindowDays) return null;
    final change = (today / mean - 1) * 100;
    return TradingVolume(
      today: today,
      mean: mean,
      days: days,
      band: volumeScale.bandFor(change),
    );
  }

  /// The key of the band [changePercent] falls into.
  static VolumeVerdict verdictFor(double changePercent) =>
      volumeScale.bandFor(changePercent).key;
}
