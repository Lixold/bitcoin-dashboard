# ADR-0003 — Backend: Cloudflare Workers + R2 + CDN

- **Date:** 2026-05-06
- **Updated:** 2027-01-01 — v8: catch-up runs for `cron-network-stats`
- **Status:** Accepted (v8; Workers deployed 2026-05-10)
- **Decider:** Lixold
- **Supersedes:** v1–v3 (GitHub Actions cron jobs)
- **Related:** [ADR-0002](0002-data-sources-and-apis.md), [ADR-0005](0005-static-json-api-via-cdn.md)

## Version history

| Version | Date | Change |
|---|---|---|
| v1 | 2026-05-06 | Initial decision: GitHub Actions + Cloudflare R2 |
| v2 | 2026-05-07 | Re-evaluation, scaling path |
| v3 | 2026-05-09 | Off-beat cron schedule, `fetch_network_stats.py` |
| v4 | 2026-05-10 | Migration to Cloudflare Workers (JS); GitHub Actions removed; deployed |
| v5 | 2026-11-13 | Text brought in line with what is deployed: Python scripts removed, shared helpers in `workers/_shared/`, `fast-xml-parser` for RSS, the cron schedules as configured, BTC Nodes as the node source, the `Cache-Control` values the Workers write, Worker settings (no public URLs, observability), the manual deploy workflow on Node 24 and Wrangler 4, and the CDN watchdog |
| v6 | 2026-11-22 | Cache-Control policy: the edge does not cache the JSON payloads (verified), and what has to change before a cache rule may |
| v7 | 2026-12-08 | `data/history-ALL.json`: seeded once by `tools/history-seed/`, appended daily by `cron-history` inside its existing trigger; the one object R2 holds that a Worker does not create ([ADR-0009](0009-long-range-price-history.md)) |
| v8 | 2027-01-01 | `cron-network-stats` fires every three hours from 01:00 UTC; the runs after the first act only while the day's snapshot is missing or incomplete (#277) |

## Context

The backend aggregates Bitcoin data from several sources (CoinGecko,
ECB, multilingual RSS feeds, BTC Nodes, mempool.space) and exposes them
to the Flutter app as static JSON files. Constraints: minimal cost
(~0 EUR/month), maintainable by a single developer, reliable.

**Trigger for v4:** GitHub Actions `schedule:` triggers proved
unreliable in production observation — measured hit rate of 2–4 % over
a 12.5 h window, a full daily slot missed at one point. Cloudflare
Workers cron triggers ship with a documented "executed within the
minute" guarantee and a 99.9 % SLA.

## Decision: Cloudflare Workers + R2 + CDN

Two data categories, two retrieval paths:

**Live data → Flutter fetches public APIs directly (no backend).** See
[ADR-0002](0002-data-sources-and-apis.md) for the endpoints.

**Batch data → Cloudflare Workers produce JSON on a schedule.**

### Cron plan

| Worker | Cron (UTC) | Output | Secret |
|---|---|---|---|
| `cron-history` | `*/15 * * * *` | `data/history-*.json`, `data/market.json`; `data/history-ALL.json` once a day | `COINGECKO_API_KEY` (optional) |
| `cron-news-en` | `*/15 * * * *` | `data/news-en.json` | — |
| `cron-news-de` | `*/15 * * * *` | `data/news-de.json` | — |
| `cron-fx-rates` | `15 16 * * *` | `data/fx-rates.json` | — |
| `cron-network-stats` | `0 1,4,7,10,13,16,19,22 * * *` | `data/network-health.json` | — |

The schedules above are the ones in each Worker's `wrangler.toml`. The v4
text planned off-beat minutes (7, 22, 37, 52); the deployed Workers use
the plain quarter-hour schedule. `cron-fx-rates` runs at 16:15 UTC, after
the ECB publication window in both summer and winter time.

A Worker that runs every 15 minutes absorbs a transient upstream failure
on its next run. A daily Worker does not: a source that fails on its only
attempt is missing from the payload for a whole day. `cron-network-stats`
therefore retries each of its two sources inside the run, three attempts
30 s and 120 s apart, through `withRetry` in `workers/_shared/lib.js`
(#106). The retry wraps one source, never the run, so one source's waits
cannot cost the other an attempt, though they can start it up to about
3 min later. A full run stays within about 6 min of the 15 min a cron
invocation may take. The single request stays unretried in `getJson`.

Retries inside a run cover minutes, not hours. On 2027-01-01 both sources
failed all three attempts (HTTP 525 from BTC Nodes, timeouts from
mempool.space), nothing was written, and the next attempt was a day away
(#277). `cron-network-stats` therefore fires every three hours from 01:00 to
22:00 UTC. It reads the stored file first and asks no upstream when that file
is from the current UTC day and holds both the node count and the pools, so a
healthy day still has one snapshot, taken at 01:00. A catch-up run uploads
only what is more complete than the copy of the same day. All runs share one
cron expression, because the free tier limits the number of triggers, not how
often one fires.

### Architecture

```
Flutter App
   │                              │
   │ Live data (direct)           │ Batch data (static)
   ▼                              ▼
Binance                  Cloudflare CDN
mempool.space                 │ cache miss (rare)
alternative.me                ▼
                          Cloudflare R2 (object storage)
                              ▲
                          Cloudflare Workers (cron, JS)
                          ├─ cron-history        every 15 min
                          ├─ cron-news-en        every 15 min
                          ├─ cron-news-de        every 15 min
                          ├─ cron-fx-rates       daily
                          └─ cron-network-stats  daily, with catch-up runs
                              │
                          Public APIs (CoinGecko, ECB, RSS, BTC Nodes, mempool)
```

### Technology choices

- **Language:** JavaScript (ES modules). The Python reference scripts
  that preceded the Workers were deleted on 2026-05-15; the Git history
  keeps them.
- **Shared code:** everything used by more than one Worker lives in
  `workers/_shared/` (R2 writes, fetch with retry, logging, the RSS/news
  pipeline) with its tests next to it. Each Worker is `src/index.js` plus
  `wrangler.toml`; dependencies resolve through the root
  `workers/package.json` (Node ≥ 24).
- **R2 access:** native R2 binding (`env.BUCKET.put(...)`). No boto3,
  no S3 credentials, no signing keys.
- **XML parsing:** RSS feeds go through `fast-xml-parser` (v5 line), the
  only direct dependency. The ECB feed is parsed with regular
  expressions — its structure is fixed and DOMParser is not available in
  the workerd runtime.
- **Deduplication (news):** Web Crypto API (`crypto.subtle.digest`).
- **Secrets:** only `COINGECKO_API_KEY` for `cron-history` (optional),
  managed via `wrangler secret put`.
- **Exposure:** every Worker sets `workers_dev = false` and
  `preview_urls = false`. They expose only a `scheduled` handler, so a
  public URL would serve nothing and only leak the cron topology.
- **Observability:** Workers Observability is on with 100 % sampling.
  The volume is tiny (about 96 invocations a day per 15-minute Worker),
  and the per-source isolation logs are only useful if they can be read.

### Deploy and monitoring

- **Deploy:** the manual workflow `.github/workflows/deploy_workers.yml`
  (`workflow_dispatch`) deploys one Worker or all five through
  `wrangler-action` (Wrangler 4 on Node 24). Its credentials,
  `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`, are secrets of the
  GitHub environment `production`, which requires the maintainer's
  approval and admits only `main` and `v*` tags (#199);
  Worker-side secrets are set once with `wrangler secret put` and survive
  later deploys.
- **Monitoring:** `tools/cdn-watchdog/` runs hourly on GitHub Actions
  and opens one issue when a published payload goes stale or empty. It
  deliberately does not run on Cloudflare — a watchdog that lives in the
  infrastructure it watches goes quiet exactly when that infrastructure
  fails. See [CLAUDE.md §6](../../CLAUDE.md).

### R2 file layout

```
bitcoin-dashboard-data/data/
├── market.json
├── history-{1D,1W,1M,3M,1Y}.json
├── history-ALL.json              (seeded by hand, appended by cron-history)
├── fx-rates.json
├── news-{en,de,...}.json
├── network-health.json
└── prognosis-{model}.json        (Phase 4, planned)
```

### Cache-Control policy

The Workers write these values as the object's `Cache-Control` header:

| File | `Cache-Control` |
|---|---|
| `market.json`, `history-{1D,1W,1M,3M,1Y}.json` | `public, max-age=900` (15 min) |
| `history-ALL.json` | `public, max-age=3600` (1 h) |
| `news-*.json` | `public, max-age=900` (15 min) |
| `fx-rates.json` | `public, max-age=86400` (1 d) |
| `network-health.json` | `public, max-age=86400` (1 d) |

**The edge does not cache these files.** Checked on 2026-11-22 against
every payload the CDN watchdog lists (`tools/cdn-watchdog/payloads.js`):
each response carries `cf-cache-status: DYNAMIC`, so the zone has no
cache rule for JSON and each request is served from R2 as it stands. The
`max-age` values above therefore only reach caches outside Cloudflare.
The app's HTTP client keeps no HTTP cache; its own payload caches in the
local Hive boxes add at most their TTL (three hours for `fx-rates.json`,
one hour for `network-health.json`). The CDN watchdog reads exactly the
URL the app reads, so without an edge cache it sees the object as it
stands.

The one-day value on the two daily files is only safe under that
condition. A cache rule that caches JSON on `data.bitcoin-dashboard.app`
would let a copy taken just before a run be served for another day — up
to about 48 h old data for the app and the watchdog. Before such a rule
is added, `fx-rates.json` and `network-health.json` drop to a `max-age`
of one to three hours in the same change.

## Cost

| Service | Free tier | Expected use | Cost |
|---|---|---|---|
| Cloudflare Workers | 100 000 requests/day | ~290/day across 5 Workers | 0 EUR |
| Cloudflare R2 storage | 10 GB | <5 MB | 0 EUR |
| Cloudflare R2 writes | 1 M ops/month | ~23 000/month | 0 EUR |
| Cloudflare CDN | unlimited | global | 0 EUR |
| Domain (`bitcoin-dashboard.app`) | n/a | 1 | ~0.80 EUR/month |
| **Total** | | | **~0–1 EUR/month** |

## Scaling path

```
Now:          CF Workers + R2 — enough for thousands of users
Optional 1:   Workers Paid ($5/month) if CPU per invocation exceeds 10 ms
Optional 2:   Add new news Workers per language (linear scale)
```

The R2 file layout and the app's consumer code are stable across all
options — no client change is forced by a scale-up.

## Consequences

**Positive**

- Cost: ~0–1 EUR/month, all on Cloudflare's free tier
- Reliability: documented 99.9 % SLA, "executed within the minute"
  cron guarantee, vs. GitHub Actions' best-effort
- No boto3, no R2 credentials in app or Worker code — the binding
  handles authentication natively
- Fully versioned in Git under `workers/`, MIT-licensed
- Auto-scales from 100 to 100 000 users with no configuration change

**Negative / risks**

- Free-tier CPU limit per invocation is 10 ms (async `fetch()` does not
  count, post-processing does). Exceeding it terminates the worker
  (Cloudflare error 1102), but does not auto-bill.
- `COINGECKO_API_KEY` rotation is a Cloudflare-side concern, not a
  GitHub Actions one.
- The watchdog depends on GitHub's `schedule:` trigger, which is
  best-effort. That costs detection latency, not detections: the check is
  stateless and judges each payload's own timestamp.
