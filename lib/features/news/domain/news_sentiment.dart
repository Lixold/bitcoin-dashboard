import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';

/// The tone of a headline's wording, as `cron-news-*` classifies it.
///
/// **The Worker's reading, not ours.** The pipeline scores each headline
/// against a keyword list and writes one of three words; the app shows
/// that word and does not second-guess it. It is a description of how the
/// headline is phrased, not a market signal, which is why there is no
/// threshold, no aggregate and no `BandScale` here (decision 3 of #33).
///
/// The tone colours come from [StatementTone]: positive and negative are
/// the signal colours, neutral is the neutral one. The label is always
/// shown beside the colour, never instead of it.
enum NewsSentiment {
  positive(StatementTone.positive),
  neutral(StatementTone.neutral),
  negative(StatementTone.negative);

  const NewsSentiment(this.tone);

  final StatementTone tone;

  /// The wire value of `sentiment` in `news-{lang}.json`, or `null` for
  /// anything ADR-0005 does not list.
  static NewsSentiment? fromWire(Object? value) => switch (value) {
    'positive' => NewsSentiment.positive,
    'neutral' => NewsSentiment.neutral,
    'negative' => NewsSentiment.negative,
    _ => null,
  };

  /// The localised word the marker carries.
  String label(AppL10n l10n) => switch (this) {
    NewsSentiment.positive => l10n.newsSentimentPositive,
    NewsSentiment.neutral => l10n.newsSentimentNeutral,
    NewsSentiment.negative => l10n.newsSentimentNegative,
  };
}
