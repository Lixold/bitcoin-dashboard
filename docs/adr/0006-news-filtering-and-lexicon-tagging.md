# ADR-0006 — News: Bitcoin keyword filter, lexicon tagging, one Worker per language

- **Date:** 2026-05-10 (Workers deployed); recorded 2026-11-13
- **Status:** Accepted (amended 2026-12-07 for how many items a list carries)
- **Decider:** Lixold
- **Related:** [ADR-0002](0002-data-sources-and-apis.md),
  [ADR-0003](0003-backend-cloudflare-workers-r2.md),
  [ADR-0005](0005-static-json-api-via-cdn.md)

This ADR records a decision that was taken when the news Workers shipped
and until now lived only in the code and in a feature note. Nothing in it
changes behaviour.

## Context

The news section is meant to show Bitcoin news only, in the reader's
language, each item with a topic and a sentiment (functional requirements
F08.1, F08.7). The sources are public RSS feeds. In most languages the
well-known outlets are general crypto publications; a Bitcoin-only feed is
the exception (Bitcoin Magazine, Blocktrainer, BitcoinBlog.de). The feeds
have to be read on a schedule and published as static JSON, because there
is no server (ADR-0003, ADR-0005). The free Workers tier allows about 10 ms
of CPU per invocation (ADR-0003).

## Options considered

### Option A — Bitcoin-only feeds, no filter

Use only sources that publish nothing but Bitcoin. Simple, but there are too
few such sources per language to fill a feed, and the language plan
(15 languages, see [news feed sources](../research/news-feed-sources.md))
would stop at the first one that has none.

### Option B — Third-party sentiment and aggregation API

The feature note of 2026-05-06 planned per-article bullish/bearish labels
through CryptoPanic in a later phase. That adds an outbound dependency and
an API key to the pipeline, and its classification cannot be reproduced in a
test without the vendor.

### Option C — Keyword filter and per-language lexicon inside the Worker — chosen

Read the feeds, keep the items that mention Bitcoin, derive topic and
sentiment from word lists, and publish one JSON file per language.

## Decision

Option C, built as one shared pipeline with one thin Worker per language.

**Filter.** An item is kept when its title or description contains one of
`bitcoin`, `bitcoins`, `btc`, `satoshi`, `satoshis`, `lightning network`,
`lightning-network` or `lightning-netzwerk` as a whole word (`KEYWORD_FILTER` in
`workers/_shared/news_pipeline.js`, matched through `compileAlternation` like
the lexicon). The text is Unicode-folded first, so diacritics and case do not
matter. "blockchain" is deliberately not a keyword: it is too generic and lets
general crypto news through. A bare `lightning` is not one either: on its own
it matches weather stories, and next to a Bitcoin term the item passes on that
term anyway.

Before the filter reads the description, the WordPress footer — "The post …
appeared first on …" and "Der Beitrag … erschien zuerst auf …" — is stripped,
and the shipped description and the classifiers read it without the footer
too. The footer names the publisher, and a name such as BTC-ECHO reads as
`btc` on a word boundary.

A publisher's name is no evidence of the topic outside the footer either.
The filter reads the folded text with every occurrence of the feed's own
source name blanked out (`maskSourceName`: a literal substring match on the
folded, whitespace-collapsed text, not a whole-word match), so
"BTC-ECHO-Analyse zu Solana" from BTC-ECHO and an item that mentions Bitcoin
only as "Bitcoin Magazine" are dropped. This holds for every publisher, the Bitcoin-only ones included:
Bitcoin Magazine, BitcoinBlog.de and Blocktrainer get no exception. Only the
filter reads the masked text; sentiment, tags and the shipped description
keep the original.

*Amended 2026-11-22 (#131).* The filter was first a substring test against
`bitcoin`, `btc`, `satoshi` and `lightning`. That let `btc` hit publisher
names (`newsbtc`, `btc-echo`), so any item whose footer named NewsBTC or
BTC-ECHO passed whatever it was about. The plurals were added because a whole
word match no longer finds `bitcoin` inside `bitcoins`. Compounds written as
one word, such as German `Bitcoinkurs`, no longer match; the hyphenated form
(`Bitcoin-Kurs`) does.

*Amended 2026-11-22 (#150).* Stripping the footer left the publisher's name
in titles and bodies, where `BTC-ECHO` still passed as `btc`. The feed's own
name is now masked before the filter matches. Another publisher's name is not
masked: a BTC-ECHO mention in a Blocktrainer item still reads as `btc`.
Spellings that differ from the feed name after folding — a non-breaking
hyphen in `BTC‑ECHO`, an undecoded entity in a title — are not masked.

*Amended 2026-11-23 (#174).* Titles are now decoded like descriptions:
`cleanTitle` resolves the HTML character references fast-xml-parser leaves
in place (`&#8220;`, `&auml;`) once and collapses the whitespace, before the
filter, the classifiers and the payload read the title. No tags are
stripped from a title. An entity in a title therefore no longer escapes the
mask; a spelling that differs after decoding, such as the non-breaking
hyphen, still does.

**Sentiment.** Count the positive and the negative lexicon hits in title and
description. More positive hits give `positive`, more negative hits
`negative`, otherwise `neutral`. Matching is on whole words after folding
(`compileAlternation` in `workers/_shared/lib.js`).

**Topics.** Five tags — `regulation`, `technology`, `market`, `mining`,
`adoption` — each with its own word list. An item carries every tag whose
list it hits, or none.

**Per-language shells.** `workers/cron-news-<lang>/src/index.js` holds only
the feed list and the lexicon for its language and calls
`runNewsPipeline` from `workers/_shared/news_pipeline.js`. Everything that is
not language-specific — parsing, filtering, de-duplication, payload shape,
upload — lives in the shared pipeline. It reads at most 30 entries per feed,
selects the items by the fill rule below, skips a feed that fails and
publishes the rest; a run fails only when every feed fails. A new language is a new
shell with its own `wrangler.toml`, its own payload `data/news-<lang>.json`
and a row in `tools/cdn-watchdog/payloads.js`; the app needs no release for a
language whose payload it already knows how to read.

**Fill rule.** *Amended 2026-12-07 (#175).* Every item published in the
last 24 hours ships. If those are fewer than 10, the list is filled with the
next-newest items, newest first, until it holds 10. No item older than
72 hours ever ships: if 72 hours do not hold 10 items the list is shorter,
and it is never padded otherwise. Both bounds are inclusive. The three
numbers are `WINDOW_MS`, `MIN_ITEMS` and `MAX_AGE_MS` in
`workers/_shared/news_pipeline.js`, one rule for every language and not
configurable per Worker. Order, de-duplication, the keyword filter, the
per-feed limit and the tagging are unchanged; items are read from the feeds
back to 72 hours so the fill has older items to draw on. The payload is
unchanged too: there is no marker for a filled item, because `publishedAt`
already gives every item's age.

The rule replaces a fixed 24-hour drop. With that window the English list
fell to two to five items on every Sunday while all five feeds answered
(2026-11-22: two items at 08:15 UTC, `failures=0`), and to one item on four
Sundays between 2026-09-27 and 2026-10-11; on weekdays it carried 18 to 37.
The German list was not thin at weekends but sat at 7 on an ordinary
Tuesday, almost all from one source. More English feeds were rejected
because new feeds publish little at weekends too, and a list of one or two
items as the normal weekend state cannot be designed for. Accordingly the
list no longer stands for "the last 24 hours": the app presents it as the
latest headlines, each with its age. The watchdog floor for both files is 5
(`tools/cdn-watchdog/payloads.js`): with the fill, a list below that means
feeds failed or went stale, not a quiet day.

**Rollout.** Languages go live in five waves — EN and DE; TR and PT-BR; ES,
FR and JA; ZH, KO and IT; AR, RU, HI, BN and UR — ordered by source quality
and reach. Bengali and Urdu have no usable source yet. The feeds per language
are listed in [news feed sources](../research/news-feed-sources.md).

## Consequences

**Positive**

- No extra host and no key: the pipeline calls the feeds and nothing else.
- Deterministic. Parsing, filtering and classification are pure functions
  with `node --test` coverage in `workers/_shared/*.test.js`; no test needs
  a vendor or the live feeds.
- One Worker per language keeps each language inside its own CPU budget
  and gives it its own failure domain: a broken feed in one language leaves
  the others published.
- Languages and feeds are added without an app release.

**Negative / risks**

- The lexicon is a coarse instrument. Word lists know nothing about negation
  or context, and short cues such as "up" or "down" carry little signal.
  Sentiment describes the wording of a headline, not the market, and the app
  must present it as that.
- The filter keeps general crypto articles that happen to mention Bitcoin and
  drops Bitcoin articles that avoid every keyword.
- How many items a language publishes depends on its feed mix and the
  filter. The fill rule keeps a quiet day at 10 items, but a list can
  carry items up to three days old, and a language whose feeds publish
  fewer than 10 Bitcoin items in 72 hours still ships a shorter list.
- Every language needs its own word lists, ideally reviewed by a native
  speaker. German has them; further languages start without.

## Open questions

- [x] Floor and feed mix for the news list (issue #60): the fill rule
  above, with the existing feeds (#175).
