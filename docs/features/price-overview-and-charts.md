# Feature: price overview and charts

The core module of the app and the Price section. It answers thesis 1: what a
Bitcoin costs right now, in the reader's currency and in sats, and where the
price is heading. The requirements are F01.1 to F01.7 in the
[functional requirements](../product/functional-requirements.md#thesis-1--what-does-a-bitcoin-cost-right-now-and-what-is-that-in-my-world).
Every figure on this screen sits inside a statement
([CLAUDE.md §5](../../CLAUDE.md)).

## Elements

**Price header.** The current price, large, in the chosen currency; the
percentage change over a switchable period (24 h, 7 d, 30 d); the absolute
change; the time of the last update. The sats line says how many sats one unit
of the chosen currency buys.

**Chart.** A line chart of the price over the chosen range: 1D, 1W, 1M, 3M,
1Y, and all. The chart takes the colour of the trend in that range. Zoom and
pinch-to-zoom on touch devices; a tooltip with the exact value on hover or
touch. Charts are drawn with `fl_chart`.

**Market cards.** Market capitalisation, 24-hour volume, circulating supply,
and the all-time high and low with their dates and the distance in percent.
The volume is shown with a reference that makes it readable (F01.5); see the
notes below.

## Data

| Element | Source | Notes |
|---|---|---|
| Live price | Binance public API, called by the app; mempool.space `/api/v1/prices` when Binance fails | Every 60 seconds ([ADR-0002](../adr/0002-data-sources-and-apis.md)) |
| History | `data/history-{range}.json`, from `cron-history` | Ranges 1D, 1W, 1M, 3M, 1Y; a series of timestamps and prices ([ADR-0005](../adr/0005-static-json-api-via-cdn.md)) |
| Long-range history | `data/history-ALL.json`, seeded once, appended daily by `cron-history` | The `ALL` range: one weekly close since 2010-07-19 ([ADR-0009](../adr/0009-long-range-price-history.md)) |
| Market snapshot | `data/market.json`, from `cron-history` | Market cap, volume, supply, all-time high and low. The same file's Bitcoin dominance is stated in the Market section ([market valuation](market-valuation.md#bitcoins-share-of-the-crypto-market-f075)) |
| Currency | `data/fx-rates.json`, from `cron-fx-rates` | About 30 currencies, converted on the device |

The cache lifetimes are in ADR-0005. The price is polled every 60 seconds, and
after a failure it backs off exponentially up to five minutes.

**The header and the source.** The live price heads its block like every other
statement: the label `LIVE PRICE` with its live dot, and under it the time of
the price and the source that answered — `Binance`, or on the fallback
`mempool.space` followed by the age of its price, as relative time in the
reader's language: "just now" under a minute, then minutes, hours and days, as
every age on this screen is stated. The source names are proper names; the
layout and the age come from the ARB files. The age is stated, not judged: no
band and no warning tone. While loading, and when both sources failed before
any price arrived, that line says so instead, because no source answered; a
failure is set in the negative colour. A failure after a price keeps that price,
its time and its source on screen, in the negative colour. When the fallback is
used and why Binance is skipped for the rest of the session after a 451 or 403
is in [ADR-0002](../adr/0002-data-sources-and-apis.md).

**The conversion sentence.** Under the amount and the sats line one sentence
says which market the price comes from and what was done with it (issue #229):

- converted into the reader's currency — the pair, the source, the currency and
  the date of the ECB reference rates used, with the weekday when the rate is
  not from today, because that is what explains a weekend gap;
- USD selected and a `USDT` pair — the market, and that USDT is pegged to the US
  dollar and shown as USD, so no conversion is needed;
- USD selected and a `USD` pair, or a conversion that could not be made — the
  market alone.

The pair is in this sentence and not in the header: the header says when and
from whom, the sentence says which market. The time of day of the rate is not
stated, the date is. A rate older than four days and a conversion that could
not be made keep their amber notice above the sentence; while the rates are
still loading there is no amount and no sentence.

## Notes

- The ranges follow F01.3, and every range reads the same way (issue #228):
  - **A signed change in percent over the measured span.** The figure is the
    change from the first to the last point, under it "over N hours" or
    "over N days" — the measured span, not the nominal length of the range.
    Below 1,000 % the change keeps one decimal; from 1,000 % in either
    direction it is a whole, grouped percent (`+55,289,975 %` rather than
    `+55,289,974.6 %`), and the span moves under the figure, because the two
    side by side are wider than a phone. Day counts are grouped
    (`5,987 days`, `5.987 Tage`).
  - **A labelled price axis.** Dashed gridlines on round amounts, each
    labelled with its amount in a measured gutter at the left. The axis is
    fitted to the amounts converted into the display currency first, so the
    gridlines fall on round amounts of the reader's currency. 1D to 1Y are
    linear, with three to five gridlines a step of 1, 2, 2.5 or 5 × 10ⁿ apart,
    labelled in the short form (`$65K`) where that writes every gridline's
    exact amount and tells them apart, otherwise as the whole amount
    (`45.750 €`).
  - **Axis amounts are grouped like every other figure** (issue #256). From
    1,000 on, a label takes the short form only where the locale actually
    abbreviates; otherwise it is the grouped whole amount. English abbreviates
    from a thousand (`$56K`), German only from a million, so a German axis
    reads `56.000 €` and `100.000 €` below a million and `1 Mio. €` from it —
    never `56000 €`. This holds on both axes. A linear axis keeps one form all
    the way up: one that crosses a million in German is written whole
    (`950.000 kr`, `1.000.000 kr`) rather than half in each form. The log axis
    spans several orders of magnitude by design and keeps its per-gridline
    form (`100.000 €`, `1 Mio. €`).
  - **Waiting for the rates.** Because every range draws amounts, every range
    shows its loading state while the exchange rates are still loading. Without
    a `currency` in the file the gridlines are drawn unlabelled; the figure, a
    percentage, still stands.
- The `ALL` range reads `history-ALL.json` alone and never falls back to, or
  splices in, the five shorter ranges (issue #215). It differs from them in
  three ways:
  - **A logarithmic price axis.** The series runs from $0.086 to tens of
    thousands of dollars; on a linear axis everything before 2017 would lie on
    the floor. The chart plots `log10` of each amount, converted into the
    display currency first, with a dashed gridline at every power of ten
    inside the plotted range, labelled as an amount ($0.10 … $100K), never as
    an exponent. The title says "log scale".
  - **A daily cadence.** The file is rewritten once a day, so the statement
    carries no live dot and says "updated daily" beside its age. It turns
    stale after 26 hours and gains the alert glyph after 48, the watchdog's
    threshold; the other ranges keep 45 minutes and 24 hours.
  - **Weekly closes.** The chart header counts "weekly closes", not points,
    and the start label names month and year.
- The history payload is a price series, not candles. A candlestick view would
  need open, high, low and close values in a payload that does not exist, and
  is not planned.
- The 24-hour volume is read against its 30-day mean (`volume30d`, issue #93):
  the statement says how far today sits above or below that mean, in three
  bands — quiet from −25 % down, usual between, heavy from +25 % up; both
  bounds belong to the outer band (issue #182). A
  mean over fewer than 30 days names its real day count, and without a mean
  the volume is left out of the Price section rather than shown bare.
