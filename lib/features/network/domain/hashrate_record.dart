import '../../../core/bands/band_scale.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Where the hashrate's 7-day mean stands against its all-time high (#120).
///
/// The key resolves its own words through `AppL10n` — verdict and
/// sentence — so no screen assembles them (CLAUDE.md §5).
enum HashrateRecord {
  belowRecord,
  atRecord;

  /// The verdict, in two words.
  String label(AppL10n l10n) => switch (this) {
    HashrateRecord.belowRecord => l10n.hashrateRecordBelow,
    HashrateRecord.atRecord => l10n.hashrateRecordAt,
  };

  /// The statement's sentence: how far the hashrate is from its record,
  /// and the two levels behind that distance.
  ///
  /// [distance] is the distance without its sign, [current] and [record]
  /// the two 7-day means as shown. "At record" does not name the distance
  /// — it may still be up to 3 % — and adds the one thing decision 5 of
  /// #120 allows it to: that more computing power than ever secures the
  /// network. "Below record" names the distance and nothing about causes.
  String insight(
    AppL10n l10n, {
    required String distance,
    required String current,
    required String record,
  }) => switch (this) {
    HashrateRecord.belowRecord => l10n.hashrateRecordInsightBelow(
      distance,
      current,
      record,
    ),
    HashrateRecord.atRecord => l10n.hashrateRecordInsightAt(current, record),
  };
}

/// The two levels of the distance to the record, in percent, read on the
/// distance rounded to one decimal (decision 3 of #120).
///
/// | Band         | Distance to the record          | Tone     |
/// |--------------|---------------------------------|----------|
/// | below record | further than −3 %               | neutral  |
/// | at record    | −3 % or closer, −3.0 included   | positive |
///
/// Below the record is neutral, not a warning: a hashrate 12 % under its
/// peak is the ordinary state of the network (decision 4). The distance
/// cannot be positive — the current week is one of the windows the record
/// is the highest of — so the top band has no upper bound to declare.
const BandScale<HashrateRecord> hashrateRecordScale =
    BandScale<HashrateRecord>(<Band<HashrateRecord>>[
      Band(
        HashrateRecord.belowRecord,
        from: double.negativeInfinity,
        tone: StatementTone.neutral,
      ),
      Band(HashrateRecord.atRecord, from: -3, tone: StatementTone.positive),
    ]);
