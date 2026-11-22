import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_record.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_snapshot.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations_de.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations_en.dart';
import 'package:flutter_test/flutter_test.dart';

/// The band a raw distance reads as, through the one-decimal rounding the
/// reader sees — the way the snapshot reads it.
HashrateRecord _shown(double distance) =>
    hashrateRecordScale.bandFor(HashrateSnapshot.shownChange(distance)).key;

void main() {
  group('the band matrix of decision 3', () {
    test('−3.0 is at the record: the bound is included', () {
      expect(hashrateRecordScale.bandFor(-3).key, HashrateRecord.atRecord);
    });

    test('−3.1 is below the record', () {
      expect(hashrateRecordScale.bandFor(-3.1).key, HashrateRecord.belowRecord);
    });

    test('the record itself is at the record', () {
      expect(hashrateRecordScale.bandFor(0).key, HashrateRecord.atRecord);
    });

    test('a distance of 12.5 % is below the record', () {
      expect(
        hashrateRecordScale.bandFor(-12.5).key,
        HashrateRecord.belowRecord,
      );
    });

    test('−2.95 shows as −3.0 and reads at the record', () {
      expect(HashrateSnapshot.shownChange(-2.95), -3.0);
      expect(_shown(-2.95), HashrateRecord.atRecord);
    });

    test('−3.05 shows as −3.1 and reads below the record', () {
      expect(HashrateSnapshot.shownChange(-3.05), -3.1);
      expect(_shown(-3.05), HashrateRecord.belowRecord);
    });

    test('at the record is positive, below it neutral, nothing warns', () {
      expect(hashrateRecordScale.bandFor(-1).tone, StatementTone.positive);
      expect(hashrateRecordScale.bandFor(-20).tone, StatementTone.neutral);
      expect(
        hashrateRecordScale.bands.map((band) => band.tone),
        isNot(contains(anyOf(StatementTone.warning, StatementTone.negative))),
      );
    });

    test('has the one boundary the issue declares', () {
      expect(hashrateRecordScale.boundaries, [-3]);
    });
  });

  group('copy', () {
    final en = AppL10nEn();
    final de = AppL10nDe();

    test('each band resolves its verdict in both locales', () {
      expect(HashrateRecord.belowRecord.label(en), 'Below record');
      expect(HashrateRecord.atRecord.label(en), 'At record');
      expect(HashrateRecord.belowRecord.label(de), 'Unter Rekord');
      expect(HashrateRecord.atRecord.label(de), 'Auf Rekordniveau');
    });

    test('below the record names the distance and both levels', () {
      expect(
        HashrateRecord.belowRecord.insight(
          en,
          distance: '10.5',
          current: '1,033',
          record: '1,153',
        ),
        'The hashrate is 10.5 % below its all-time high: over the last week '
        'it averaged 1,033 EH/s, against 1,153 EH/s in the record week.',
      );
    });

    test('at the record says more computing power than ever', () {
      expect(
        HashrateRecord.atRecord.insight(
          en,
          distance: '1.2',
          current: '1,139',
          record: '1,153',
        ),
        'The hashrate is at its all-time high: over the last week it '
        'averaged 1,139 EH/s, against 1,153 EH/s in the record week, so '
        'more computing power than ever secures the network.',
      );
    });
  });
}
