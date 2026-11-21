import '../../../core/bands/band_scale.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Which way the network hashrate went over the last week (#116).
///
/// The key resolves its own words through `AppL10n` — verdict and
/// sentence — so no screen assembles them (CLAUDE.md §5).
enum HashrateTrend {
  fellSharply,
  fell,
  held,
  rose;

  /// The one-word verdict.
  String label(AppL10n l10n) => switch (this) {
    HashrateTrend.fellSharply => l10n.hashrateTrendFellSharply,
    HashrateTrend.fell => l10n.hashrateTrendFell,
    HashrateTrend.held => l10n.hashrateTrendHeld,
    HashrateTrend.rose => l10n.hashrateTrendRose,
  };

  /// The statement's sentence: what the hashrate did over the week, and
  /// what that means for the computing power securing the network.
  ///
  /// [size] is the change without its sign, [signed] the same change with
  /// it. Rose, fell and fell sharply say the direction in words and take
  /// [size]; "held" does not say which way, so it takes [signed]. One
  /// whole sentence per band rather than a shared frame with the verb
  /// dropped in, so each locale keeps its own word order.
  ///
  /// "Fell sharply" adds that a fall of this size is unusual. That rests
  /// on the measurement in decision 2 of #116: a weekly fall of more than
  /// 8 % happened in 5.5 % of the weeks of the two years before it.
  String insight(
    AppL10n l10n, {
    required String size,
    required String signed,
  }) => switch (this) {
    HashrateTrend.fellSharply => l10n.hashrateInsightFellSharply(size),
    HashrateTrend.fell => l10n.hashrateInsightFell(size),
    HashrateTrend.held => l10n.hashrateInsightHeld(signed),
    HashrateTrend.rose => l10n.hashrateInsightRose(size),
  };
}

/// The four levels of the weekly change, in percent, read on the change
/// rounded to one decimal (decision 2 of #116).
///
/// | Band         | Change                          | Tone     |
/// |--------------|---------------------------------|----------|
/// | fell sharply | below −8 %                      | warning  |
/// | fell         | −8 % (included) to below −3 %   | neutral  |
/// | held         | −3 % to +3 %, both included     | neutral  |
/// | rose         | above +3 %                      | positive |
///
/// A held level and an ordinary fall are neutral: a fall of 3–8 % happens
/// in about one week of five and is normal swing. Only a fall of more than
/// 8 % warns (decision 3). Nothing is negative.
const BandScale<HashrateTrend> hashrateTrendScale =
    BandScale<HashrateTrend>(<Band<HashrateTrend>>[
      Band(
        HashrateTrend.fellSharply,
        from: double.negativeInfinity,
        tone: StatementTone.warning,
      ),
      Band(HashrateTrend.fell, from: -8, tone: StatementTone.neutral),
      Band(HashrateTrend.held, from: -3, tone: StatementTone.neutral),
      Band(
        HashrateTrend.rose,
        from: 3,
        fromIsInclusive: false,
        tone: StatementTone.positive,
      ),
    ]);
