# Feature: news and sentiment

Bitcoin-relevant news and indicators of market mood, so the reader gets a quick
picture of current events and of the general market psychology. News is the
News section and thesis 8; the Fear & Greed Index sits in the Market section
and belongs to thesis 2. The requirements are F08.1 to F08.7 and F02.2 in the
[functional requirements](../product/functional-requirements.md).

## Fear & Greed Index

- Today's score (0 to 100) and the band it falls in: extreme fear, fear,
  neutral, greed, extreme greed.
- The course of the last 30 days.
- Source: the alternative.me API, free and without a key, called by the app
  ([ADR-0002](../adr/0002-data-sources-and-apis.md)).

The five bands are declared as a `BandScale` in
`lib/features/market/domain/sentiment_band.dart`
([CLAUDE.md §5](../../CLAUDE.md)).

## News feed

The Workers read public RSS feeds per language, keep the Bitcoin items, add a
topic and a sentiment to each, and publish one file per language,
`data/news-{lang}.json` ([ADR-0005](../adr/0005-static-json-api-via-cdn.md)).
How items are filtered and classified, and how many a list carries — every
item of the last 24 hours, filled to ten from the last 72 hours on a quiet
day — is recorded in
[ADR-0006](../adr/0006-news-filtering-and-lexicon-tagging.md). New sources and
languages need no app update.

**Sources and rollout.** The feeds per language, and the five rollout waves, are
in [news feed sources](../research/news-feed-sources.md). English and German are
live; the others follow in waves.

**What ships first (#33).** One list in the app language: `news-de.json` when
the app is German, `news-en.json` for every other language. Switching the app
language switches the list; there is no news-language setting yet.

- Each row shows the title (decoded from HTML entities, at most three lines),
  the source, the relative age ("2 h ago", "vor 2 Std."), and the sentiment as
  a marker with its label — colour from the statement tones, the word always
  visible. Description and tags are not shown.
- Newest first by `publishedAt`, every item of the file, no pagination.
- The whole row is one tap target and opens the article in the system browser
  through the shared opener, which accepts only `https`. There is no in-app
  browser, for privacy.
- No header sentence above the list: the list is the statement, and nothing
  is derived from it.
- The list is cached per language and read again every 15 minutes while the
  section is on screen and when the app returns to the foreground. There is
  no pull to refresh.
- Five states: loading (nothing cached yet), error (nothing cached and the
  fetch failed), empty (a valid list with no items), data, and stale — the
  cached list with one line saying how old it is, shown when the fetch failed
  or the list is older than 45 minutes.

**Later.** The reader may enable any number of news languages, independent
of the app language — for example the app in German, news in German and
English — with an optional filter for a single language, and a language badge
on each row. Tags may become visible and filterable.

**Topics and sentiment.** Every item carries zero or more of the tags
regulation, technology, market, mining and adoption, and one sentiment:
positive, neutral or negative. Both come from word lists in the Worker, not
from a third-party service, and describe the wording of a headline
(ADR-0006).

## Open questions

- Once more than one news language can be chosen: a mixed feed, or separate
  tabs per language?
- Pagination, if a language grows well beyond the roughly 40 items a busy day
  produces today (also an open question in ADR-0005).
- Translate headlines automatically, for example through a translation API in
  the backend?
