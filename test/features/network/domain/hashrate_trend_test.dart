import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_snapshot.dart';
import 'package:bitcoin_dashboard/features/network/domain/hashrate_trend.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations_de.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations_en.dart';
import 'package:flutter_test/flutter_test.dart';

HashrateTrend _band(double change) => hashrateTrendScale.bandFor(change).key;

void main() {
  group('both sides of every boundary (decision 2 of #116)', () {
    test('+3 % is held, inclusive; +3.1 % rose', () {
      expect(_band(3.0), HashrateTrend.held);
      expect(_band(3.1), HashrateTrend.rose);
    });

    test('−3 % is held, inclusive; −3.1 % fell', () {
      expect(_band(-3.0), HashrateTrend.held);
      expect(_band(-3.1), HashrateTrend.fell);
    });

    test('−8 % fell, inclusive; −8.1 % fell sharply', () {
      expect(_band(-8.0), HashrateTrend.fell);
      expect(_band(-8.1), HashrateTrend.fellSharply);
    });

    test('the middle and the far ends', () {
      expect(_band(0), HashrateTrend.held);
      expect(_band(8.5), HashrateTrend.rose);
      expect(_band(40), HashrateTrend.rose);
      expect(_band(-40), HashrateTrend.fellSharply);
    });
  });

  group('the band is read on the change rounded to one decimal', () {
    test('2.95 % shows as 3.0 and holds', () {
      expect(HashrateSnapshot.shownChange(2.95), 3.0);
      expect(_band(HashrateSnapshot.shownChange(2.95)), HashrateTrend.held);
    });

    test('3.05 % shows as 3.1 and rose', () {
      expect(HashrateSnapshot.shownChange(3.05), 3.1);
      expect(_band(HashrateSnapshot.shownChange(3.05)), HashrateTrend.rose);
    });

    test('halves round away from zero on the falling side too', () {
      expect(HashrateSnapshot.shownChange(-2.95), -3.0);
      expect(HashrateSnapshot.shownChange(-3.05), -3.1);
      expect(HashrateSnapshot.shownChange(-8.05), -8.1);
      expect(_band(HashrateSnapshot.shownChange(-8.04)), HashrateTrend.fell);
    });
  });

  test('a rise is positive, held and fell neutral, a sharp fall warns, '
      'nothing is negative (decision 3)', () {
    final tones = {
      for (final band in hashrateTrendScale.bands) band.key: band.tone,
    };
    expect(tones, {
      HashrateTrend.fellSharply: StatementTone.warning,
      HashrateTrend.fell: StatementTone.neutral,
      HashrateTrend.held: StatementTone.neutral,
      HashrateTrend.rose: StatementTone.positive,
    });
  });

  group('words', () {
    final en = AppL10nEn();
    final de = AppL10nDe();

    test('every band has its verdict in both locales', () {
      expect(HashrateTrend.values.map((t) => t.label(en)), [
        'Fell sharply',
        'Fell',
        'Held',
        'Rose',
      ]);
      expect(HashrateTrend.values.map((t) => t.label(de)), [
        'Stark gesunken',
        'Gesunken',
        'Gehalten',
        'Gestiegen',
      ]);
    });

    test('the sentence names the direction in words and the size', () {
      expect(
        HashrateTrend.rose.insight(en, size: '8.5', signed: '+8.5'),
        'Over the last week the network hashrate rose 8.5 %, so more '
        'computing power secures the network.',
      );
      expect(
        HashrateTrend.fell.insight(en, size: '4.2', signed: '−4.2'),
        'Over the last week the network hashrate fell 4.2 %, so less '
        'computing power secures the network.',
      );
    });

    test('"held" takes the signed change, since it names no direction', () {
      expect(
        HashrateTrend.held.insight(en, size: '1.2', signed: '−1.2'),
        'Over the last week the network hashrate held its level (−1.2 %), '
        'so about the same computing power secures the network.',
      );
    });

    test('only a sharp fall calls itself unusual', () {
      for (final trend in HashrateTrend.values) {
        final sentence = trend.insight(en, size: '9.0', signed: '−9.0');
        expect(
          sentence.contains('unusual'),
          trend == HashrateTrend.fellSharply,
          reason: '$trend',
        );
      }
    });
  });
}
