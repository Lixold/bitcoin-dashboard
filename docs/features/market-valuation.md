# Feature: market valuation

Where the price stands against its own history, read as a valuation and never
as advice. These statements sit in the Market section and answer thesis 2; the
requirements are F02.1 to F02.7 in the
[functional requirements](../product/functional-requirements.md#thesis-2--is-bitcoin-currently-cheap-or-overheated).
The Fear & Greed Index (F02.2) shares the section and is described in
[news and sentiment](news-and-sentiment.md).
Bitcoin's share of the crypto market (F07.5, thesis 7) is the section's third
statement and is described at the end of this note.

## Distance to the 200-week average (F02.3)

One statement below the sentiment index: how far the latest price lies above
or below the mean of the last 200 weekly closes, the band that distance falls
in, and the band's sentence (#35).

**Source.** `data/history-ALL.json`, one close per ISO week since 2010
([ADR-0005](../adr/0005-static-json-api-via-cdn.md),
[ADR-0009](../adr/0009-long-range-price-history.md)). The payload carries no
derived field; the app computes everything from the closes.

**Computation** (`lib/features/market/domain/long_term_average.dart`):

- The average is the mean of the last 200 closes, the current, incomplete week
  included.
- The price is the last close, so the latest price at `fetchedAt`.
- The distance is `(price / average − 1) × 100`, in percent.
- With fewer than 200 closes there is no average; the statement says how many
  weeks the series holds instead.

**Bands** (`lib/features/market/domain/average_band.dart`). Lower bounds are
inclusive and in percent; the band is read at full precision, so −0.4 % shows
as "0 %" and still reads as below the average.

| Band | From | Tone | Reading |
|---|---|---|---|
| Below average | −∞ | negative | Under the long-term average, which few weeks of the history have been |
| Near average | 0 % | neutral | Less than half above it |
| Usual premium | 50 % | positive | The range more weeks since 2018 have spent in than any other |
| Stretched | 150 % | warning | A distance mostly reached in the months around cycle peaks |
| Extreme | 300 % | negative | Four times the average or more, reached only around earlier peaks |

**Figures.** The distance as a signed whole percent; the latest price and the
average in the display currency, converted through `fx-rates.json` like every
other amount. The category line names the date of `fetchedAt`.

**Freshness.** The file is cached in the shared CDN cache box under the same
entry the price chart's ALL range uses. This statement treats a copy younger
than six hours as current and fetches again once it is older, on resume
included; the Worker appends once a day. A copy served after a failed fetch,
or a `fetchedAt` older than 48 hours, adds one line saying how old the data
is.

**States.** Loading, error with a retry, too little history, stale, and the
data state.

## Bitcoin's share of the crypto market (F07.5)

The third statement in the section, below the 200-week average: how much of
the total crypto market capitalisation Bitcoin holds, the level that share
reads as, and the two bars that show it against the rest of the market. It
shipped on the Price screen (#30) and moved here, unchanged, in #226.

**Source.** `btcDominance` and `marketCap` in `data/market.json`, from
`cron-history` ([ADR-0005](../adr/0005-static-json-api-via-cdn.md)), read
through the same provider as the Price screen's distance to the all-time high
and trading volume. The rest of the market is derived as `100 − share`.

**Levels** (`lib/features/market/domain/market_dominance.dart`). Lower bounds
are inclusive and in percent: exactly 45.0 % is already "Leading", exactly
55.0 % already "Dominant". Verdict and badge name a level, never a
direction: the payload carries one share, so the statement cannot know
whether it is rising or falling (#263).

| Verdict | Badge | From | Tone |
|---|---|---|---|
| Challenged | Share low | 0 % | warning |
| Leading | Share moderate | 45 % | neutral |
| Dominant | Share high | 55 % | positive |

**Figures.** The share with one decimal; the market capitalisation as evidence
under the bars, in the short form and in the display currency, converted
through `fx-rates.json`. The market capitalisation is evidence, never a
statement of its own: without a share neither is drawn.

**Freshness.** The category line names the time of `fetchedAt` and its age.
Past 45 minutes the live dot goes and a line says how old the data is; past
24 hours that line gains the alert glyph. The figures stay in both stages.

**States.** Loading, error with a retry, stale, and the data state. A payload
without `btcDominance` draws nothing. Pulling to refresh reads the market
payload again along with the other two statements.

**Not here.** The statement reads the current share, not its direction: the
payload carries one value, no series. Dominance over time (F07.6) is planned
under *Relative value* in phase 4 of the [roadmap](../product/roadmap.md), in
this section next to this statement
([ADR-0007](../adr/0007-information-architecture-and-navigation.md)).
