# ADR-0002 — Public data sources and APIs

- **Date:** 2026-05-06
- **Status:** Accepted (updated 2026-05-10 to reflect Cloudflare Workers;
  2026-09-06 to record the CDN as an app-side host; 2026-09-13 to follow the
  node census from bitnodes.io to btcnodes.io; 2026-11-22 to name
  `PRIVACY.md` as the host allowlist; 2026-12-08 to add mempool.space as
  the source of the long-range price history)
- **Decider:** Lixold
- **Depends on:** [ADR-0003](0003-backend-cloudflare-workers-r2.md)

## Context

The Flutter app pulls live data straight from public APIs (no API key
required) and consumes batch data — price history, news, FX rates,
network statistics, prognoses, comparison data — as static JSON files
produced by Cloudflare Workers and served via Cloudflare R2 / CDN.

## Decision

This ADR records why each source is used. The list of hosts itself —
every host the app, the Workers and the CDN watchdog connect to, one row
each — is the allowlist in [`PRIVACY.md`](../../PRIVACY.md), which
scripts read. A new source lands in both, in the same pull request.

### Live data (Flutter fetches directly)

| Data point | Source | Cadence |
|---|---|---|
| Live BTC price | Binance public API (`GET /api/v3/ticker/price?symbol=BTCUSDT`); fallback mempool.space (`GET /api/v1/prices`, `USD`) | 60 s |
| Mempool, fees | mempool.space | 60 s |
| Hashrate, difficulty, block info | mempool.space | 5 min |
| Hashrate record (full daily series, `GET /api/v1/mining/hashrate/all`) | mempool.space | 1 h |
| Fear & Greed Index | alternative.me (`GET /fng/?limit=30`) | 1 h |

All these endpoints are key-less and rate-limit-friendly for client-side
polling. No vendor sees user identity beyond standard request metadata.

The hashrate record (#120) departs from the five-minute line for hashrate:
it reads the whole series since 2009, about 430 KB, and the record can only
change at a day boundary, so it is fetched once an hour. The host is the
same mempool.space; no new outbound host.

The live price has a fallback (#134). Binance answers HTTP 451 to readers
in locations it does not serve, the United States among them, and with one
source the price stayed in its error state for them. Each tick now asks
Binance first and, when that request fails for any reason — 451, 403, any
other 4xx or 5xx, a timeout, a body that does not parse, a price that is
not a positive number — asks mempool.space's `/api/v1/prices` in the same
tick. Both parsers reject a price that is not positive, so a `0` from
either source fails the tick rather than reading as a price of zero
(#209). Only when both fail is the tick a failure; the cadence and the
backoff are unchanged.

- **451 and 403 are sticky for the session.** Both mean the location is
  refused, and asking again will not change that, so after either the app
  stops asking Binance until its process restarts. The flag lives in memory
  only: nothing is persisted. Any other Binance failure is per tick.
- **The fallback says how old it is.** mempool.space aggregates exchange
  prices and refreshes every few minutes; its `time` field dates the price,
  and the screen states that age next to the source. Binance's answer
  carries no time, so its tick is dated when it arrived.
- **The source is named.** The price line says which source answered and
  which pair it quoted: `BTC/USDT` for Binance, `BTC/USD` for mempool.space.
  Both convert through the same FX path; the `EUR` and other currencies in
  the mempool.space payload are not read.
- **Why mempool.space.** It is already a host the app talks to. Coinbase,
  Kraken and Bitstamp would each be a new host and a new party that sees
  readers' IP addresses. mempool.space as the only source was rejected: it
  would make the price minutes old for every reader.

### Published data (Flutter reads the CDN)

| Data point | Source | Client cache |
|---|---|---|
| Mining pool shares, network health | `https://data.bitcoin-dashboard.app/data/network-health.json` | 60 min |

Until the mining-pool slice the app spoke only to the four live APIs
above; the CDN was a Worker output that nothing in `lib/` read. It is now
an **outbound host of the app**, which CLAUDE.md §1 requires to be
recorded here rather than left implicit because the domain is ours.

Being ours changes nothing about the privacy posture, and that is worth
stating rather than assuming:

- The bucket serves world-readable static JSON. Every reader receives the
  identical document, so a request reveals only that some client asked
  for a public file.
- There is no write path, no cookie, no auth header and no query string —
  the app issues a bare `GET` through the shared `dio` instance with the
  same `User-Agent` it sends everywhere else.
- Nothing is logged back to us that a CDN does not log for any static
  asset. No identifier travels with the request, and the app has no
  identity to attach to one.

The client cache above is the app's, not the CDN's: a payload is reused
for 60 minutes before it is re-requested, and is kept and shown at any
age when a fetch fails — see
[ADR-0005](0005-static-json-api-via-cdn.md) for the payload contract and
the staleness rule that goes with it.

### Batch data (Cloudflare Workers → R2 → CDN)

| Data point | Worker | Source | Output |
|---|---|---|---|
| Price history | `cron-history` (every 15 min) | CoinGecko Demo API | `data/history-{range}.json` |
| Long-range price history (weekly closes since 2010) | `tools/history-seed` (once), then `cron-history` (once a day, inside its 15-min tick) | mempool.space | `data/history-ALL.json` |
| Market snapshot | `cron-history` (every 15 min) | CoinGecko Demo API | `data/market.json` |
| FX rates (~30 currencies) | `cron-fx-rates` (daily) | ECB XML feed | `data/fx-rates.json` |
| News (EN / DE; more languages planned) | `cron-news-en`, `cron-news-de` (every 15 min) | RSS feeds | `data/news-{lang}.json` |
| Network health | `cron-network-stats` (daily) | BTCNodes.io, mempool.space | `data/network-health.json` |
| Prognosis models *(Phase 4)* | TBD | CoinGecko + computed | `data/prognosis-{model}.json` |

### Long-range price history

CoinGecko's Demo tier stops at 365 days, which rules out an `ALL` chart
range and the 200-week moving average. The weekly closes since 2010 come
from mempool.space's price history instead
(`GET /api/v1/historical-price?currency=USD`, #44): the full series is one
key-less request, and the same endpoint with `&timestamp=<unix s>` answers
with the newest single point not after that moment, which is all the daily
append needs. The host is already contacted by the app and by
`cron-network-stats`; this adds two components to its rows in
`PRIVACY.md`, not a new host. How the file is seeded and kept current, and
why the Worker never reads the full series, is
[ADR-0009](0009-long-range-price-history.md).

Rejected: exchange candles (a new host, and paging over many requests to
reach 2010) and an R2 archive seeded once from a third-party dataset (a
licence to check, and an import from somewhere this repository does not
read otherwise).

**Known risk.** mempool.space does not document where its prices before
2015 come from. The series is plausible — it starts at $0.086 on
2010-07-19 — but it cannot be traced to a named source. A reader of the
long-range chart sees the shape of the early years, and no claim in the app
should rest on a single early weekly close.

### News feeds (MVP and planned)

| Language | Sources (selection) |
|---|---|
| English | Bitcoin Magazine, Cointelegraph, The Block, NewsBTC, CoinDesk |
| German | Blocktrainer, BitcoinBlog.de, BTC-ECHO, CryptoMonday |
| *(Roadmap)* Spanish, Portuguese (BR), French, Italian, Japanese, Korean, Chinese, Turkish | TBD |

Each language ships as its own JSON file. Topic tags (regulation,
technology, market, mining, adoption) and sentiment (positive / neutral
/ negative) are derived from a small per-language keyword lexicon
applied on a Unicode-folded copy of title + description.

### Currency conversion

Client-side only: `price_in_local = price_usd × fx_rates["USD"]["LOCAL"]`. The
ECB feed publishes rates against EUR; the Worker materialises the full
cross-rate matrix so the app needs no inversion logic.

## Open data points (under evaluation)

- MVRV, NUPL, Realized Price — CoinMetrics Community API is the primary
  candidate. Glassnode's free tier is insufficient (weekly only).
- Whale activity, exchange flows, HODL waves — no fully free,
  daily-resolution source yet.
- Yahoo Finance via `yfinance` (gold, S&P 500) — ToS for commercial use
  still to be confirmed.
- CoinGlass ETF flows — ToS for open-source display still to be
  confirmed.
- S2F model attribution (PlanB, CC BY-SA) — requires authorship credit.

## Consequences

**Positive**

- CoinGecko key kept inside Cloudflare Workers (not reverse-engineerable
  from the client)
- New languages and news sources land without an app release
- Multi-currency works without paid FX APIs
- All live endpoints are key-less — no tracking surface for end users
- The CDN adds no identity surface: static, world-readable, read-only

**Negative / risks**

- RSS feed URLs occasionally change; manual monitoring needed
- CoinGecko Demo tier is 10 000 requests/month — comfortably enough for
  the cron cadence but a regression to one-per-minute would not fit
- Some Phase 4 features depend on data sources that are still
  unconfirmed
- mempool.space's prices before 2015 have no documented provenance (see
  "Long-range price history")
