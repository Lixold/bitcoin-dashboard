# ADR-0005 — Client ↔ CDN API: static JSON objects

- **Date:** 2026-05-06
- **Updated:** 2026-12-08 — v5: `data/history-ALL.json`, weekly closes since 2010
- **Status:** Accepted (v5 — aligned with [ADR-0003](0003-backend-cloudflare-workers-r2.md))
- **Decider:** Lixold

## Version history

| Version | Date | Change |
|---|---|---|
| v1 | 2026-05-06 | Initial contract: static JSON on R2 behind the CDN |
| v2 | 2026-05-10 | Aligned with ADR-0003 (Cloudflare Workers) |
| v3 | 2026-08-28 | Time representation stated explicitly (see below) |
| v4 | 2026-09-13 | `aggregatedHealth` gains `unknown`; node source is BTCNodes.io |
| v5 | 2026-12-08 | `data/history-ALL.json`: one close per ISO week since 2010 ([ADR-0009](0009-long-range-price-history.md)) |

## Context

Following [ADR-0003](0003-backend-cloudflare-workers-r2.md), there is no
API server. The Flutter app reads pre-computed JSON files from the CDN
and live data straight from public APIs. The "API design" therefore
covers three concerns:

1. The shape of the static JSON files on R2 / CDN.
2. The direct HTTP calls the app makes against public APIs.
3. The Hive cache strategy on the client.

## Data access matrix

| Data point | Source | Type | Cadence |
|---|---|---|---|
| Live BTC price | Binance direct; mempool.space direct as fallback | Live | 60 s |
| Mempool / fees | mempool.space direct | Live | 60 s |
| Fear & Greed | alternative.me direct | Live | 1 h |
| Hashrate / difficulty | mempool.space direct | Live | 5 min |
| Price history | CDN `data/history-{range}.json` | Batch | 15–60 min |
| Long-range price history | CDN `data/history-ALL.json` | Batch | daily |
| Market snapshot | CDN `data/market.json` | Batch | 15 min |
| FX rates | CDN `data/fx-rates.json` | Batch | daily |
| News | CDN `data/news-{lang}.json` | Batch | 15 min |
| Prognosis models *(Phase 4)* | CDN `data/prognosis-{model}.json` | Batch | daily |
| Network health | CDN `data/network-health.json` | Batch | daily |
| Meta / supported languages *(planned)* | CDN `data/meta.json` | Batch | on change |

## Time representation

Two forms, and no others:

- **Instants that describe a payload** (`fetchedAt`, `publishedAt`, `date`)
  are ISO-8601 strings with an explicit UTC offset:
  `YYYY-MM-DDTHH:MM:SS+00:00`, produced by `isoUtcSeconds` in
  `workers/_shared/lib.js`.
- **Numeric epochs inside data series** are **milliseconds, UTC**. The only
  such field today is `timestamps` in `history-{range}.json` and
  `history-ALL.json`.

One documented exception: `athDate` and `atlDate` in `market.json` are passed
through from CoinGecko unchanged and arrive in the `Z` form with milliseconds
(`2025-10-06T10:57:42.000Z`) rather than the `+00:00` form above. They are not
produced by `isoUtcSeconds`, and normalising them in the Worker would rewrite a
source value for cosmetics. Clients parse both — `DateTime.parse` in the app
accepts either — so this is a note about what the payload *is*, not a licence
for new fields to pick a form.

Numeric epochs must never be passed through a bitwise operator in a Worker:
JavaScript converts to a signed 32-bit integer first, and a millisecond
epoch (~1.79e12) wraps. `Number(p[0]) | 0` in `cron-history` shipped exactly
that corruption — timestamps decoded to 2006-2009 and the 3M and 1Y series
lost monotonicity because the wraparound fell inside the array.

## CDN file formats

### `data/market.json`

```json
{
  "fetchedAt": "2026-09-09T18:30:59+00:00",
  "currency": "usd",
  "marketCap": 1578083556466,
  "volume24h": 34469991545,
  "ath": 126080,
  "athDate": "2025-10-06T10:57:42.000Z",
  "atl": 67.81,
  "atlDate": "2013-07-05T16:00:00.000Z",
  "circulatingSupply": 20081962,
  "totalSupply": 20081975,
  "maxSupply": 21000000,
  "btcDominance": 58.38111273322796
}
```

Verified against the live CDN on 2026-09-09; `test/support/fixtures/market.json`
is the capture that reading is taken from.

Three things this example is here to pin down, because each one has already
been read the other way:

- **`ath` is an integer**, and `marketCap`, `volume24h` and the supply figures
  are too. Only `atl`, `btcDominance` and any future ratio arrive fractional.
  A client that types `ath` as a floating-point field is right by accident;
  one that types it as `int` breaks the day CoinGecko returns a fraction. Parse
  the numeric fields as numbers.
- **`circulatingSupply` and `totalSupply` are no longer equal.** They were on
  2026-08-28 and are not now. Whoever shows them must not treat them as one
  value.
- **`currency` says what every amount in the file is quoted in.** It is the
  field a client formats against; the app does not assume USD, and until FX
  conversion ships it renders what this field says.

#### `volume30d` — the 30-day volume mean

`volume24h` alone does not say whether trading is high or low, so the file
also carries the mean it is read against:

```json
"volume30d": { "mean": 31492307904, "days": 30 }
```

- **`mean`** is the mean daily trading volume, in `currency`, rounded to a
  whole amount (`volume24h` is an integer too).
- **`days`** is the number of daily samples the mean was taken over. It is
  `30` for a full window and smaller when the source series is short or has
  gaps. A client calls the figure a 30-day mean only when `days` is `30`; a
  mean over six days is not one.
- **`volume30d` is `null`** when no sample was available — the upstream
  request that feeds it failed, or returned no usable point. `market.json`
  is still written in that case; only the mean is missing.

The samples come from the `total_volumes` of the CoinGecko `market_chart`
request `cron-history` already makes for `history-1Y.json` — no extra
upstream call and no state kept in R2. That series holds one point per
calendar day at 00:00 UTC, each the volume of the 24 hours ending there,
followed by one live point at the time of the request — the same rolling
24-hour figure `volume24h` carries, read there in a separate request, so the
two are close but not identical. The mean covers the daily points of the 30 days before
that live point, so it never contains the value it is compared with: on a
run at 09:36 UTC on 23 November it averages the days that ended at
00:00 UTC on 25 October through 23 November (the example above is that run,
computed from the capture in `workers/cron-history/fixtures/`). The window
is calendar days, not a trailing 720 hours, because the source is daily.

Two consequences for whoever writes the statement that reads it:

- **The newest sample overlaps the live figure.** The day that ended at
  00:00 UTC today and the 24 hours behind the live point share the hours
  between midnight and the run. The mean never contains the live value, but
  it is not fully independent of it either.
- **`days` can read `29` for a run or two after midnight.** Until CoinGecko
  publishes the new day's point, the oldest midnight falls just outside the
  window. That is the contract working — the mean covers 29 days and says
  so — not a defect to smooth over.

### `data/history-{range}.json`

```json
{
  "range": "1M",
  "currency": "usd",
  "fetchedAt": "2026-05-12T08:00:00+00:00",
  "timestamps": [1743531600000, 1743618000000],
  "prices": [82450.20, 83120.50]
}
```

`timestamps` are **milliseconds since the Unix epoch, UTC** — the unit
CoinGecko returns, passed through unmodified. The client reads them with
`DateTime.fromMillisecondsSinceEpoch(ts, isUtc: true)`; the values are
exactly representable as `double`, so fl_chart can use them as x-values
without remapping.

The two arrays are index-aligned and equally long: a pair whose timestamp
or price is not a finite number is dropped from both, never emitted as
`null`. Within one file the series is strictly increasing. Spacing follows
the range (1D 5 min, 1W/1M/3M 1 h, 1Y 1 d) but is not guaranteed constant —
the client must not derive a timestamp from an index.

`cron-history` checks each payload before it writes it, and a payload that
fails is not written, so the previous file stays in place and its
`fetchedAt` ages instead. A history file holds at least half the points a
healthy range returns (1D 288, 1W 169, 1M 721, 3M 2161, 1Y 366, measured on
the CDN) and ascends strictly; `market.json` carries `ath` and `marketCap`
as numbers. A client may still meet a `null` in any other `market.json`
field, `volume30d` included.

Currency conversion happens client-side using `fx-rates.json`.

### `data/history-ALL.json`

```text
{
  "range": "ALL",
  "currency": "usd",
  "fetchedAt": "2026-12-08T21:05:00+00:00",
  "timestamps": [1279497600000, 1280102400000, …, 1796763600000],
  "prices": [0.08584, 0.0505, …, 47461]
}
```

The shape of the other history files, with `range` `"ALL"`: `timestamps` in
milliseconds UTC and `prices` in USD, index-aligned, strictly increasing.
What differs is what a point is (#44,
[ADR-0009](0009-long-range-price-history.md)):

- **One point per ISO week** — Monday 00:00 UTC up to the next Monday — since
  the week of 2010-07-19. The point is the **last mempool.space price inside
  that week, with that price's own timestamp**: a Sunday 23:00 UTC hourly
  point from 2023 on, a Thursday or Monday 00:00 UTC weekly point before
  2022, a mix in between. The client must not assume the points are seven
  days apart or that a week ends where its point is.
- **A week with no upstream point has no point.** None was missing in the
  2026-12-08 capture (856 weeks, 856 points), but the series does not invent
  one if it ever is.
- **The current, incomplete week carries its latest price**, so the series
  ends at the most recent price at `fetchedAt`, not at the last finished
  week. A client that wants finished weeks only drops the last point when its
  week has not ended.
- **`fetchedAt` moves once a day.** `tools/history-seed/` writes the file
  once; `cron-history` rewrites it when `fetchedAt` is a day old, inside its
  15-minute tick. A healthy file is therefore up to about 24 h 15 min old,
  and a client must not hold it to the 45-minute staleness of the other
  history files.
- **About 860 points and 18 KB** (the example's first two and last pair
  are the seed of 2026-12-08), one point more each week.
- **The client reads `currency`** (#215): the `ALL` range states its first
  and latest close as amounts and labels its logarithmic axis in money, so it
  converts from the currency the file names, before taking the logarithm. A
  file without `currency` renders the series with no amount. The client holds
  the file to 26 hours before it calls it stale, not to 45 minutes.

Before it writes, `cron-history` holds the file to the guard of the other
history files — half of the 856 weeks measured, strictly ascending, finite
pairs — and to a first point no later than 2010-08-01 00:00 UTC. A file that
fails is not written.

### `data/fx-rates.json`

```json
{
  "_meta": {
    "fetchedAt": "2026-09-10T16:15:46+00:00",
    "date": "2026-09-10",
    "source": "ECB",
    "currencies": ["AUD","BRL","...","ZAR"]
  },
  "EUR": { "EUR": 1, "USD": 1.1616, "...": 0 },
  "USD": { "EUR": 0.86088154, "USD": 1, "...": 0 }
}
```

Verified against the live CDN on 2026-09-10; `test/support/fixtures/fx-rates.json`
is the capture that reading is taken from, kept whole rather than reduced to the
row the app reads.

The Worker materialises the full base→quote matrix so the app does not
have to invert rates. Three properties the client depends on:

- **`_meta.currencies` lists 30 codes and the matrix is 30 × 30.** Every code
  appears both as a base and as a quote of every base, so a conversion is one
  lookup and never a walk through a base currency.
- **An identity rate is the integer `1`**, not `1.0`. A row is therefore `num`
  and a client that casts to `double` throws on the diagonal.
- **`_meta.fetchedAt` is the only field the client treats as required.** It is
  what dates the rate on screen, and a rate whose age cannot be stated is worse
  than an absent one.

### `data/news-{lang}.json`

```json
{
  "_meta": {
    "fetchedAt": "2026-05-12T08:00:00+00:00",
    "language": "en",
    "feedCount": 5,
    "itemCount": 42,
    "validatedFeeds": ["Bitcoin Magazine", "Cointelegraph", "..."]
  },
  "news": [
    {
      "id": "9a3c7e1f8b0d5a2e",
      "title": "Bitcoin crosses 95,000 USD",
      "url": "https://example.org/article",
      "source": "BTC-ECHO",
      "publishedAt": "2026-05-12T07:30:00+00:00",
      "tags": ["market"],
      "sentiment": "positive",
      "description": "Short plain-text excerpt up to 150 chars …"
    }
  ]
}
```

`id` is `SHA1(url + publishedAt)` truncated to 16 hex chars. Items are
sorted newest first. Each language ships its own file.

`url` is always an absolute URL that starts with `https://`, has a host
and contains no whitespace or control characters. Items whose feed link
has any other scheme, is relative or fails to parse are dropped by the
Worker and counted in its log; the app applies the same rule again
before it opens a link (see SECURITY.md).

### `data/network-health.json`

```json
{
  "_meta": {
    "fetchedAt": "2026-05-12T01:13:00+00:00",
    "date": "2026-05-12",
    "sources": ["BTCNodes.io", "Mempool.space"]
  },
  "fullNodes": { "count": 17234, "percentChange24h": 0.21, "trend": "stable" },
  "miningPools": [
    { "name": "Foundry USA", "hashratePercent": 28.4, "blockCount": 41, "alert": false }
  ],
  "poolConcentrationAlert": false,
  "aggregatedHealth": "good"
}
```

`fullNodes` is always present as an object, never dropped: when the node
census cannot be read it is `{ "count": null, "percentChange24h": null,
"trend": "unknown" }`, so the client keeps one code path. `trend` is one
of `up`, `down`, `stable`, `unknown`; `unknown` also covers a count that
arrived without a usable 24h reference point.

`aggregatedHealth` is one of `good`, `warning`, `critical`, `unknown` —
and `unknown` is **not** a fourth step on the severity scale. It means
one of the two dimensions had no reading, so the reassuring answer cannot
honestly be given. The verdict of the dimension that did arrive still
wins: a pool share above 40 % reads `critical` whether or not the node
count came in. A consumer must never render `unknown` as "not bad".

The first consumer discharges that by rendering `aggregatedHealth` not at
all: the network screen states both dimensions as their own statements,
so a third verdict over them would only be a fourth place for the same
reading to disagree. It is not a proxy for "the node comparison is
missing" either — `unknown` follows from **either** dimension being
absent, so the screen hangs that hint on `fullNodes.percentChange24h`.

## Direct live calls

```
GET https://api.binance.com/api/v3/ticker/price?symbol=BTCUSDT
GET https://mempool.space/api/v1/prices          # live price fallback (#134)
GET https://mempool.space/api/mempool
GET https://mempool.space/api/v1/fees/recommended
GET https://mempool.space/api/v1/mining/hashrate/1m
GET https://mempool.space/api/v1/mining/hashrate/all
GET https://mempool.space/api/v1/difficulty-adjustment
GET https://api.alternative.me/fng/?limit=30
```

The hashrate window is one month, not three days (#116): the weekly trend
compares the mean of the last seven complete days with the seven before, so
it needs fifteen daily points, and three days carry four. Every hashrate in
that response is around 1e21 H/s, beyond a signed 64-bit integer, and the
same field arrives as a digit-only integer literal on some days and as an
exponent float on others; the client reads each as a number and converts it
to a double, never to an integer.

The hashrate record (#120) reads the whole daily series instead, from the
same host: `hashrate/all`, about 430 KB and more than 6,500 points since
2009-01-03. The app consumes `hashrates[].timestamp`,
`hashrates[].avgHashrate` and `currentHashrate`, nothing else of the body.
The current level is the mean of the last seven complete days (the last,
partial day is dropped, as for the trend); the record is the highest mean of
seven consecutive daily points anywhere in the series, a window across the
one irregular gap between the first two points of 2009 not counting.
`currentHashrate` only checks the unit: a body whose `currentHashrate` is
not within a factor of three of the current mean, whose last eight points are
not one day apart, or which has fewer than 1,000 points is rejected whole.
Three literal forms arrive in one response — digit-only integers of up to 21
digits, exponent floats and plain floats in the early years — and every one
is read as a number and converted to a double. The record is read once an
hour, not every five minutes: it can only change at a day boundary. No Worker
output and no CDN payload stands in between; if the series proves too heavy
for the client, a Worker can take it over in its own slice.

The app converts client-side: `price_local = price_usd ×
fx_rates["USD"][selected_currency]`. One document serves every currency, so
changing the selection is immediate and costs no request — the fetch is
governed by the cache below, not by the picker.

## Hive cache strategy

| Hive key | Content | TTL |
|---|---|---|
| `settings` | language, currency, theme, news languages | persistent |
| `cache_market` | last `market.json` | 15 min |
| `cache_history_{range}` | last `history-{range}.json` | 15 min |
| `cache_fx_rates` | last `fx-rates.json` | 3 h |
| `cache_news_{lang}` | last `news-{lang}.json` | 15 min |
| `cache_network_health` | last `network-health.json` | 24 h |
| `cache_feargreed` | last F&G value | 1 h |

The history TTL is not range-dependent, although it reads as though it
should be. `cron-history` writes all five range documents on the same
fifteen-minute run, so a longer TTL for the long ranges would not save a
stale-free request — it would serve `1Y` as current while a newer copy of
it sat on the CDN. The span a document covers and the rate it is rewritten
at are different things.

The FX TTL is the one that does **not** follow its producer's cadence, and
deliberately. Everywhere else the two coincide: a document rewritten every
fifteen minutes is asked for every fifteen minutes, and a copy is never more
than one run behind. `cron-fx-rates` runs once a day at 16:15 UTC, and there a
matching TTL comes apart — a copy taken at 16:00 would be held until 16:00 the
next day and would miss the rate published fifteen minutes after it was stored,
by almost a full day. Three hours bounds that miss to part of an afternoon, at
a cost of at most eight requests a day for an 18 kB document, without making
the cache reason about the publication time. It is not the staleness threshold:
that one asks whether the ECB is still current and is four days.

Offline behaviour: the app boots from cache first, then refreshes in
the background. With no connectivity it surfaces a "Last updated X min
ago" notice and keeps the cached values.

## Versioning

Breaking schema changes go to a parallel path:

```
data/v1/market.json    (current — implicit v1)
data/v2/market.json    (new shape published alongside until clients update)
```

A future `meta.json` will expose `api_version` so the app can switch
deliberately.

## Consequences

**Positive**

- No server, no API code, no auth surface — only static files
- Easy to debug: open the JSON URL in any browser
- Additive field changes are non-breaking

**Negative / risks**

- No parameterised queries; client-side conversion compensates for
  currency
- Multiple files for multiple news languages; a single combined file
  would bloat the per-request payload

## Open questions

- [ ] Pagination strategy if a single language ever exceeds ~50
      items
- [ ] WebSocket for live price via Binance Stream as a polling
      alternative — to be evaluated in Phase 2
