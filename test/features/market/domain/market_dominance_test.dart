import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/market/domain/market_dominance.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('boundaries', () {
    test('exactly at the high threshold is already dominant', () {
      expect(MarketDominance.verdictFor(55), DominanceVerdict.high);
    });

    test('a hair under the high threshold is still leading', () {
      expect(MarketDominance.verdictFor(54.99), DominanceVerdict.moderate);
    });

    test('exactly at the low threshold is still leading', () {
      expect(MarketDominance.verdictFor(45), DominanceVerdict.moderate);
    });

    test('a hair under the low threshold is a low share', () {
      expect(MarketDominance.verdictFor(44.99), DominanceVerdict.low);
    });
  });

  group('derivation', () {
    test('reads the payload share and derives the remainder', () {
      final dominance = MarketDominance.from(58.38111273322796)!;

      expect(dominance.share, closeTo(58.38, 0.01));
      expect(dominance.rest, closeTo(41.62, 0.01));
      expect(dominance.verdict, DominanceVerdict.high);
    });

    test('the two bars always account for the whole market', () {
      for (final share in [0.0, 12.5, 45.0, 58.4, 100.0]) {
        final dominance = MarketDominance.from(share)!;
        expect(dominance.share + dominance.rest, closeTo(100, 1e-9));
      }
    });

    test('no statement without a share', () {
      expect(MarketDominance.from(null), isNull);
    });

    test('a share outside 0–100 is not a share', () {
      // Not clamped: a payload claiming 130 % of the market is not a
      // figure to draw, it is a document to ignore.
      expect(MarketDominance.from(130), isNull);
      expect(MarketDominance.from(-1), isNull);
    });
  });

  group('dominanceScale', () {
    test('carries the tone the screen drew before #99', () {
      expect(dominanceScale.bandFor(40).tone, StatementTone.warning);
      expect(dominanceScale.bandFor(50).tone, StatementTone.neutral);
      expect(dominanceScale.bandFor(60).tone, StatementTone.positive);
    });

    test('both interior bounds are inclusive', () {
      expect(dominanceScale.boundaries, [45, 55]);
      expect(
        dominanceScale.bands.every((band) => band.fromIsInclusive),
        isTrue,
      );
    });

    test('the bands ascend', () {
      final bounds = dominanceScale.bands.map((band) => band.from).toList();
      expect(bounds, [...bounds]..sort());
    });

    test('the model carries the band it was read into', () {
      final dominance = MarketDominance.from(57.2)!;
      expect(dominance.band, same(dominanceScale.bands.last));
    });
  });

  group('words', () {
    // The payload carries one share and no series, so a verdict or a badge
    // that names a direction claims something the statement cannot know
    // (#263). These stems cover the words the labels used before and the
    // obvious synonyms in both languages.
    const directionStems = [
      'declin',
      'rising',
      'falling',
      'stable',
      'grow',
      'shrink',
      'gain',
      'los',
      'rückläufig',
      'steigend',
      'fallend',
      'stabil',
      'wachs',
      'sink',
      'schrumpf',
    ];

    for (final code in ['en', 'de']) {
      test('every level is named as a level in $code', () {
        final l10n = lookupAppL10n(Locale(code));
        for (final verdict in DominanceVerdict.values) {
          for (final word in [verdict.label(l10n), verdict.badge(l10n)]) {
            for (final stem in directionStems) {
              expect(word.toLowerCase(), isNot(contains(stem)), reason: word);
            }
          }
        }
      });
    }
  });
}
