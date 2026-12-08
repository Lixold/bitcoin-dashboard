# ADR-0009 — Long-range price history: weekly closes, seeded once, appended daily

- **Date:** 2026-12-08
- **Status:** Accepted
- **Decider:** Lixold
- **Related:** [ADR-0002](0002-data-sources-and-apis.md) (source),
  [ADR-0003](0003-backend-cloudflare-workers-r2.md) (Workers, free tier),
  [ADR-0005](0005-static-json-api-via-cdn.md) (`history-ALL.json`)

## Context

`cron-history` reads its price history from CoinGecko's Demo tier, which
stops at 365 days. Two things need more: an `ALL` range in the price chart
and the 200-week moving average (#35), which needs almost four years of
weekly closes before its first value (#44).

mempool.space serves the whole USD history in one key-less request
(`GET /api/v1/historical-price?currency=USD`), verified on 2026-12-08:

- 1.1 MB, 35 606 points from 2010-07-19 to the hour of the request, newest
  first, no zero or missing price;
- one point a week from 2010 to 2021 (mostly Thursday 00:00 UTC, some
  Monday 00:00), mixed in 2022, hourly from 2023;
- with `&timestamp=<unix s>` the same endpoint answers with the newest
  single point **not after** that moment (about 150 B) — on the hourly part
  and on the weekly part alike.

Bucketed into ISO weeks that is 856 weekly closes, about 18 KB.

The constraint is CPU. Parsing the full response and bucketing it takes
about 15 ms of CPU, measured warm in Node 24 — over the 10 ms a free-tier
Workers invocation may spend (ADR-0003, risks). Exceeding it kills the
invocation. A second constraint is the number of cron triggers a free-tier
account may hold, which is why nothing here adds one.

## Options considered

### A — The Worker fetches the full history every day

Simplest, and self-healing after any outage. Ruled out by the 15 ms: it
would fail on every run, or need the paid plan for this one file.

### B — Seed once from outside, append single points daily

A script on the maintainer's machine builds the file from the full history
once; the Worker only ever reads the stored file and asks for single
points. The heavy step runs where CPU is free, the daily step is a few
hundred microseconds. An outage longer than the Worker fills is repaired by
running the seed again.

### C — Other sources

Exchange candles (a new host, many paged requests to reach 2010) and a
third-party dataset imported into R2 once (a licence to check, an import
from a source nothing else here reads) — both rejected in ADR-0002.

## Decision

Option B.

**The payload.** `data/history-ALL.json`, shaped like the other history
files with `range: "ALL"` (ADR-0005). One point per ISO week — Monday
00:00 UTC to the next Monday — holding the last mempool.space point inside
that week with that point's own timestamp. The current week carries its
latest point, so the series ends at the most recent price. A week without
an upstream point has no point. The 200-week average is computed in the
app from this file (#35); the payload carries no derived field.

**One definition of a week.** `weeklyCloses` in
`workers/_shared/weekly_closes.js` is the only code that buckets: the seed
script and the Worker both call it, so a reseeded file and an appended one
agree point for point.

**The seed.** `node tools/history-seed/seed.js --out=<file>` fetches the full
history, buckets it, checks it with the Worker's own write guard and writes
a local file. It uploads nothing; the maintainer puts the file on R2
(`docs/runbook.md`, section 8). Running it again rebuilds the file from
scratch, which is how the series is repaired.

**The daily append**, inside `cron-history`'s existing 15-minute trigger,
as a task of its own so its failure costs no other file:

1. Read `data/history-ALL.json` through the R2 binding. Missing or not JSON:
   log the error and write nothing.
2. If its `fetchedAt` is less than 24 h old, stop — no request. A failed
   day leaves `fetchedAt` as it was, so the next tick tries again.
3. Ask for the newest point (`timestamp=` now). If it lies in the file's
   last week, it replaces that week's point; if it lies in a later week, the
   file's last week is closed and the point appended.
4. Closing a week is one request for its last second, which returns the
   week's last point. The same request fills every empty week between the
   file and the newest point — at most **8** of them. With more missing,
   nothing is written and the error says to reseed.
5. The new series goes through the write guard — that of the other history
   files plus a first point no later than 2010-08-01 — and is written with a
   fresh `fetchedAt` and `Cache-Control: public, max-age=3600`.

Step 4 goes one request beyond the wording of #44, which appends the
newest point when a new week begins. Without it a finished week would keep
the price of whichever tick last ran inside it — up to a day before the
week ended — and the appended series would differ from what the seed
gives the same week. With it, every finished week carries its true close.

**Monitoring.** The CDN watchdog has a row for the file: `fetchedAt` at most
48 h old, at least 800 points, the field types of the other history rows,
the first timestamp no later than 2010-08-01, timestamps ascending, and the
newest point at most 3 h behind `fetchedAt`.

## Consequences

**Positive**

- The Worker stays on the free tier: the append measured 0.34 ms of CPU
  warm (20 KB parse, 860-point bucketing), against the 15 ms a full fetch
  takes. Its requests are one a day, two when a week has ended, at most ten
  after an outage.
- No new host (mempool.space is already contacted), no new cron trigger, no
  new secret.
- Seed and append share one bucketing function, so the series has one
  definition whoever wrote it last.

**Negative / risks**

- R2 holds one object no Worker can recreate. If it is lost, or an outage
  outlasts eight weeks, the file stays as it was (or absent) until the
  maintainer reseeds; the watchdog reports its age or its absence.
- The file is updated once a day; the long-range chart's last point can be
  a day behind the live price.
- mempool.space does not document the provenance of its pre-2015 prices
  (ADR-0002).
- The append trusts the stored file's earlier weeks. A wrong point written
  once stays until a reseed.
