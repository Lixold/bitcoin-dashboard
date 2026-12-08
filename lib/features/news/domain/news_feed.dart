import '../../../core/links/url_opener.dart';
import 'html_entities.dart';
import 'news_sentiment.dart';

/// Age past which a news list says how old it is.
///
/// Both news Workers run every fifteen minutes, so 45 minutes is three
/// missed runs — the same number, for the same cadence, as `market.json`'s
/// `marketStaleAge` and the watchdog's `FAST_MAX_AGE` (decision 7 of #33).
const Duration newsStaleAge = Duration(minutes: 45);

/// One headline as the News section shows it.
///
/// Only the fields the row renders are kept: the description and the tags
/// are in the payload and stay out (decision 2 of #33).
class NewsItem {
  const NewsItem({
    required this.id,
    required this.title,
    required this.url,
    required this.source,
    required this.publishedAt,
    required this.sentiment,
  });

  /// Stable per article — the list key.
  final String id;

  /// Decoded from HTML entities, ready to render.
  final String title;

  /// Always an address [isAllowedLinkUrl] accepts.
  final Uri url;

  final String source;
  final DateTime publishedAt;
  final NewsSentiment sentiment;

  /// Reads one entry of `news`, or returns `null` when it cannot be shown.
  ///
  /// **One unreadable item costs one row, not the list.** A missing field,
  /// an unknown sentiment word or a link the opener would refuse drops the
  /// item; the other headlines are as good as they were. A row that cannot
  /// open its article would be a dead control, and a sentiment the app
  /// does not know would have to be guessed into a colour.
  static NewsItem? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final id = raw['id'];
    final title = raw['title'];
    final url = raw['url'];
    final source = raw['source'];
    final publishedAt = raw['publishedAt'];
    if (id is! String ||
        title is! String ||
        url is! String ||
        source is! String ||
        publishedAt is! String) {
      return null;
    }
    final sentiment = NewsSentiment.fromWire(raw['sentiment']);
    final uri = Uri.tryParse(url);
    final published = DateTime.tryParse(publishedAt);
    final decoded = decodeHtmlEntities(title).trim();
    if (sentiment == null ||
        uri == null ||
        !isAllowedLinkUrl(uri) ||
        published == null ||
        decoded.isEmpty) {
      return null;
    }
    return NewsItem(
      id: id,
      title: decoded,
      url: uri,
      source: source,
      publishedAt: published.toUtc(),
      sentiment: sentiment,
    );
  }
}

/// The part of `news-{lang}.json` the News section reads.
///
/// Only an unreadable *document* is an error: no `_meta.fetchedAt`, or no
/// `news` list. Without the timestamp nothing on screen could say how old
/// the list is; without the list there is nothing to say it about. An
/// empty list is a valid reading — the empty state, not the error state.
class NewsFeed {
  NewsFeed({required this.fetchedAt, required List<NewsItem> items})
    : items = List<NewsItem>.unmodifiable(
        <NewsItem>[...items]..sort(
          (NewsItem a, NewsItem b) => b.publishedAt.compareTo(a.publishedAt),
        ),
      );

  factory NewsFeed.fromJson(Map<String, dynamic> json) {
    final meta = json['_meta'];
    final fetchedAt = meta is Map<String, dynamic>
        ? DateTime.tryParse(meta['fetchedAt'] as String? ?? '')
        : null;
    if (fetchedAt == null) {
      throw const FormatException('news payload is missing _meta.fetchedAt');
    }
    final news = json['news'];
    if (news is! List<dynamic>) {
      throw const FormatException('news payload has no news list');
    }
    return NewsFeed(
      fetchedAt: fetchedAt.toUtc(),
      items: [for (final raw in news) ?NewsItem.tryParse(raw)],
    );
  }

  /// When the producer wrote the list.
  final DateTime fetchedAt;

  /// Newest first by `publishedAt` (decision 4). The Worker already sorts
  /// that way; the model does not rely on it.
  final List<NewsItem> items;

  /// Whether the producer has been silent for longer than [newsStaleAge]
  /// at [now].
  bool isStaleAt(DateTime now) =>
      now.toUtc().difference(fetchedAt) > newsStaleAge;
}
