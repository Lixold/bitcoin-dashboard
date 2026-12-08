import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/news/domain/news_sentiment.dart';
import 'package:bitcoin_dashboard/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads only the three words ADR-0005 lists', () {
    expect(NewsSentiment.fromWire('positive'), NewsSentiment.positive);
    expect(NewsSentiment.fromWire('neutral'), NewsSentiment.neutral);
    expect(NewsSentiment.fromWire('negative'), NewsSentiment.negative);
    expect(NewsSentiment.fromWire('bullish'), isNull);
    expect(NewsSentiment.fromWire(null), isNull);
    expect(NewsSentiment.fromWire(1), isNull);
  });

  test('neutral carries the neutral tone, not a warning', () {
    expect(NewsSentiment.positive.tone, StatementTone.positive);
    expect(NewsSentiment.neutral.tone, StatementTone.neutral);
    expect(NewsSentiment.negative.tone, StatementTone.negative);
  });

  test('labels come from the ARB files in both locales', () async {
    final en = await AppL10n.delegate.load(const Locale('en'));
    final de = await AppL10n.delegate.load(const Locale('de'));
    expect(NewsSentiment.values.map((s) => s.label(en)), [
      'Positive',
      'Neutral',
      'Negative',
    ]);
    expect(NewsSentiment.values.map((s) => s.label(de)), [
      'Positiv',
      'Neutral',
      'Negativ',
    ]);
  });
}
