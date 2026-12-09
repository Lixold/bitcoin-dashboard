# Feature: market valuation

Where the price stands against its own history, read as a valuation and never
as advice. These statements sit in the Market section and answer thesis 2; the
requirements are F02.1 to F02.7 in the
[functional requirements](../product/functional-requirements.md#thesis-2--is-bitcoin-currently-cheap-or-overheated).
The Fear & Greed Index (F02.2) shares the section and is described in
[news and sentiment](news-and-sentiment.md).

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
