import 'package:bitcoin_dashboard/core/widgets/statement.dart';
import 'package:bitcoin_dashboard/features/news/domain/news_feed.dart';
import 'package:bitcoin_dashboard/features/news/domain/news_sentiment.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fixtures.dart';

Map<String, dynamic> _item({
  String id = 'a1',
  Object? title = 'Bitcoin headline',
  Object? url = 'https://example.org/article',
  Object? source = 'BTC-ECHO',
  Object? publishedAt = '2026-12-07T18:00:00+00:00',
  Object? sentiment = 'neutral',
}) => {
  'id': id,
  'title': title,
  'url': url,
  'source': source,
  'publishedAt': publishedAt,
  'tags': <String>[],
  'sentiment': sentiment,
  'description': 'not read',
};

Map<String, dynamic> _payload(
  List<Object?> news, {
  String fetchedAt = '2026-12-07T21:15:00+00:00',
}) => {
  '_meta': {'fetchedAt': fetchedAt, 'language': 'en'},
  'news': news,
};

void main() {
  group('NewsFeed.fromJson on the captured payloads', () {
    test('reads every item of news-en.json', () {
      final json = loadJsonFixture('news-en.json');
      final feed = NewsFeed.fromJson(json);

      expect(feed.items, hasLength((json['news'] as List).length));
      expect(feed.fetchedAt, DateTime.utc(2026, 12, 7, 21, 15, 32));
      expect(feed.items.first.source, 'Bitcoin Magazine');
      expect(
        feed.items.first.title,
        'Coinbase Gives \$1 Million to Localhost Research for '
        'Quantum-Resistant Bitcoin Signatures',
      );
      expect(feed.items.first.sentiment, NewsSentiment.positive);
    });

    test('reads every item of news-de.json', () {
      final json = loadJsonFixture('news-de.json');
      final feed = NewsFeed.fromJson(json);

      expect(feed.items, hasLength((json['news'] as List).length));
      expect(feed.items.map((i) => i.source).toSet(), {
        'BTC-ECHO',
        'Blocktrainer',
      });
    });

    test('keeps the ids unique, so they can key the list', () {
      final feed = NewsFeed.fromJson(loadJsonFixture('news-en.json'));
      expect(feed.items.map((i) => i.id).toSet(), hasLength(feed.items.length));
    });
  });

  group('order, decision 4 of #33', () {
    test('newest first by publishedAt, whatever order the file has', () {
      final feed = NewsFeed.fromJson(
        _payload([
          _item(id: 'old', publishedAt: '2026-12-07T08:00:00+00:00'),
          _item(id: 'new', publishedAt: '2026-12-07T20:00:00+00:00'),
          _item(id: 'mid', publishedAt: '2026-12-07T16:00:00+02:00'),
        ]),
      );
      expect(feed.items.map((i) => i.id), ['new', 'mid', 'old']);
    });
  });

  group('one item', () {
    test('decodes the title from HTML entities', () {
      final feed = NewsFeed.fromJson(
        _payload([_item(title: 'It&#8217;s Bitcoin &amp; more')]),
      );
      expect(feed.items.single.title, 'It’s Bitcoin & more');
    });

    test('maps the three sentiment words to their tone', () {
      final feed = NewsFeed.fromJson(
        _payload([
          _item(id: 'p', sentiment: 'positive'),
          _item(id: 'n', sentiment: 'neutral'),
          _item(id: 'x', sentiment: 'negative'),
        ]),
      );
      final tones = {for (final i in feed.items) i.id: i.sentiment.tone};
      expect(tones, {
        'p': StatementTone.positive,
        'n': StatementTone.neutral,
        'x': StatementTone.negative,
      });
    });

    test('drops an item it cannot show, and keeps the others', () {
      final feed = NewsFeed.fromJson(
        _payload([
          _item(id: 'ok'),
          _item(id: 'no-title', title: null),
          _item(id: 'blank-title', title: '   '),
          _item(id: 'no-source', source: 42),
          _item(id: 'bad-date', publishedAt: 'yesterday'),
          _item(id: 'bad-tone', sentiment: 'bullish'),
          _item(id: 'http', url: 'http://example.org/a'),
          _item(id: 'js', url: 'javascript:alert(1)'),
          'not an object',
        ]),
      );
      expect(feed.items.map((i) => i.id), ['ok']);
    });
  });

  group('the document', () {
    test('an empty list is a valid reading, not an error', () {
      expect(NewsFeed.fromJson(_payload([])).items, isEmpty);
    });

    test('without _meta.fetchedAt it cannot be read', () {
      expect(
        () => NewsFeed.fromJson({
          '_meta': <String, dynamic>{},
          'news': <Object>[],
        }),
        throwsFormatException,
      );
      expect(
        () => NewsFeed.fromJson({'news': <Object>[]}),
        throwsFormatException,
      );
    });

    test('without a news list it cannot be read', () {
      expect(
        () => NewsFeed.fromJson({
          '_meta': {'fetchedAt': '2026-12-07T21:15:00+00:00'},
        }),
        throwsFormatException,
      );
    });
  });

  group('isStaleAt, decision 7 of #33', () {
    final feed = NewsFeed.fromJson(_payload([]));
    final fetchedAt = DateTime.utc(2026, 12, 7, 21, 15);

    test('is 45 minutes, three missed runs', () {
      expect(newsStaleAge, const Duration(minutes: 45));
    });

    test('is not stale at exactly 45 minutes', () {
      expect(feed.isStaleAt(fetchedAt.add(newsStaleAge)), isFalse);
    });

    test('is stale one second past 45 minutes', () {
      expect(
        feed.isStaleAt(
          fetchedAt.add(newsStaleAge + const Duration(seconds: 1)),
        ),
        isTrue,
      );
    });
  });
}
