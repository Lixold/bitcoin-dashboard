# Operations runbook — data pipeline

What to do when operating the Cloudflare Workers that publish the batch
payloads to `data.bitcoin-dashboard.app`. The design behind it is in
[ADR-0003](adr/0003-backend-cloudflare-workers-r2.md) and the payload
contract in [ADR-0005](adr/0005-static-json-api-via-cdn.md); those stay
the source for the schedules, the layout and the cache policy. This file
says what to run and what to look for.

**Merging a Worker change does not deploy it.** The code on `main` and the
code running on Cloudflare are two different things until someone runs the
`Deploy Cloudflare Workers` workflow. A fix that is merged and not deployed
is not live, and a payload that still looks wrong after the merge is
expected, not a sign the fix failed.

Every command below has been run once against the live pipeline, with
the output it describes. A command that needs Cloudflare access, a
secret of the `production` environment or a deploy says so next to it.

---

## 1. Deploying a Worker

The workflow is [`.github/workflows/deploy_workers.yml`](../.github/workflows/deploy_workers.yml),
started by hand (`workflow_dispatch`). It deploys one Worker or all five
from `main`, with Wrangler 4 on Node 24. Its `deploy` job runs in the
GitHub environment `production`, which holds the Cloudflare secrets
(section 6): a run started on any other branch is refused, and a run from
`main` waits until the maintainer approves the pending deployment in the
run's page (*Review deployments* → *Approve and deploy*).

From the Actions tab: *Deploy Cloudflare Workers* → *Run workflow* → pick
the Worker (or `all`) → branch `main` → approve the deployment.

From a terminal (it deploys once approved):

```bash
gh api -X POST repos/Lixold/bitcoin-dashboard/actions/workflows/deploy_workers.yml/dispatches -f ref=main -f 'inputs[worker]=cron-history'
```

What the workflow does not do:

- It does not run on merge, on tag or on a schedule.
- It does not set or rotate Worker secrets (section 6).
- It does not trigger a run of the Worker. The new code first runs at the
  Worker's next cron tick (section 2).

To confirm which version is live (needs Cloudflare access):

```bash
npx wrangler@4 deployments list --name bitcoin-dashboard-cron-history
```

The Worker names on Cloudflare are the `name` in each `wrangler.toml`:
`bitcoin-dashboard-cron-history`, `bitcoin-dashboard-cron-news-en`,
`bitcoin-dashboard-cron-news-de`, `bitcoin-dashboard-cron-fx-rates`,
`bitcoin-dashboard-cron-network-stats`.

## 2. Cron cadence — when a deploy becomes visible

The schedules are the `crons` in each `wrangler.toml`, all in UTC (the
same table, with its reasoning, is in
[ADR-0003](adr/0003-backend-cloudflare-workers-r2.md#cron-plan)):

| Worker | Cron (UTC) | Writes | First run with new code |
|---|---|---|---|
| `cron-history` | `*/15 * * * *` | `history-{1D,1W,1M,3M,1Y}.json`, `market.json`; `history-ALL.json` once a day (section 8) | next quarter hour |
| `cron-news-en` | `*/15 * * * *` | `news-en.json` | next quarter hour |
| `cron-news-de` | `*/15 * * * *` | `news-de.json` | next quarter hour |
| `cron-fx-rates` | `15 16 * * *` | `fx-rates.json` | next 16:15 UTC |
| `cron-network-stats` | `0 1,4,7,10,13,16,19,22 * * *` | `network-health.json`, once a day; the runs after 01:00 act only while the day's file is missing or incomplete | next 01:00 UTC, or the next run if today's file is missing or incomplete |

A deploy finishing at 18:16 UTC is not visible on the CDN before the 18:30
run has finished writing — a few seconds to a minute after 18:30. For the
two daily Workers a deploy can take up to a day to show: a change to
`cron-network-stats` deployed at 01:05 UTC is first visible the next night,
unless that day's file is missing or incomplete.

The Workers expose only a `scheduled` handler and have no public URL
(`workers_dev = false`), so there is no request that runs one early. Plan a
daily-Worker deploy so the wait is acceptable, and verify it after the next
run that writes, not right after the workflow turns green.

## 3. Verifying a payload after a deploy

Wait for the first tick after the deploy (section 2), then check that the
timestamp moved and the shape is what the change intended.

**Timestamp and age of every payload**. `market.json` and the
`history-*.json` set carry `fetchedAt` at the top level; `fx-rates.json`,
`news-*.json` and `network-health.json` carry it as `_meta.fetchedAt`:

```bash
for f in market history-1D history-1W history-1M history-3M history-1Y history-ALL fx-rates news-en news-de network-health; do curl -fsS "https://data.bitcoin-dashboard.app/data/$f.json" | jq -r --arg f "$f" '(.fetchedAt // ._meta.fetchedAt) as $t | "\($f)\t\($t)\t\(((now - ($t | sub("\\+00:00$"; "Z") | fromdateiso8601)) / 60 | floor)) min"'; done
```

On a healthy pipeline the 15-minute files are under 15 minutes old (up to
about 16 right before a tick), `fx-rates.json` under 24 hours,
`network-health.json` under 24 hours and `history-ALL.json` under about
24 h 15 min (section 8). A `fetchedAt` from before your deploy
means the new code has not written yet — or has failed (section 5).

**Top-level shape of every payload** — the keys, to compare with
what the change was meant to add or remove:

```bash
for f in market history-1D history-1W history-1M history-3M history-1Y history-ALL fx-rates news-en news-de network-health; do curl -fsS "https://data.bitcoin-dashboard.app/data/$f.json" | jq -c --arg f "$f" '{file: $f, keys: keys}'; done
```

**Per-Worker spot checks**:

```bash
curl -fsS https://data.bitcoin-dashboard.app/data/market.json | jq '{fetchedAt, marketCap, volume24h, volume30d, ath, btcDominance}'
```

```bash
curl -fsS https://data.bitcoin-dashboard.app/data/history-1D.json | jq '{fetchedAt, points: (.prices | length), first: .timestamps[0], last: .timestamps[-1]}'
```

```bash
curl -fsS https://data.bitcoin-dashboard.app/data/history-ALL.json | jq '{fetchedAt, weeks: (.prices | length), first: (.timestamps[0] / 1000 | todate), last: (.timestamps[-1] / 1000 | todate), lastPrice: .prices[-1]}'
```

```bash
curl -fsS https://data.bitcoin-dashboard.app/data/news-en.json | jq '{fetchedAt: ._meta.fetchedAt, feeds: "\(._meta.validatedFeeds | length)/\(._meta.feedCount)", validatedFeeds: ._meta.validatedFeeds, items: (.news | length)}'
```

```bash
curl -fsS https://data.bitcoin-dashboard.app/data/fx-rates.json | jq '{fetchedAt: ._meta.fetchedAt, ecbDate: ._meta.date, currencies: (._meta.currencies | length), usdEur: .USD.EUR}'
```

```bash
curl -fsS https://data.bitcoin-dashboard.app/data/network-health.json | jq '{fetchedAt: ._meta.fetchedAt, nodes: .fullNodes.count, trend: .fullNodes.trend, pools: (.miningPools | length), aggregatedHealth}'
```

**The full check the watchdog runs**, without posting anything:

```bash
node tools/cdn-watchdog/run.js --dry-run
```

It reads every payload listed in `tools/cdn-watchdog/payloads.js` and
judges age, volume and the types of the fields the app reads. `all 11
payloads pass` is the verdict to expect after a healthy deploy.

## 4. A feed or an upstream returns 429

A 429 means the upstream refuses this Worker's rate of requests. What
happens next depends on the Worker; every Worker isolates its sources, so
one refusal never blanks the others.

| Worker | Unit of isolation | On 429 | Payload |
|---|---|---|---|
| `cron-news-en`, `cron-news-de` | one RSS feed | logged at **warn** (`[en] <feed> FAIL: … HTTP 429`), not error; no retry | written without that feed; the feed is missing from `_meta.validatedFeeds` |
| `cron-history` | one range, or the market snapshot | logged at **error** (`Task <i> failed`); no retry | the failed file is not written, the last good copy stays on R2 |
| `cron-network-stats` | one upstream (BTC Nodes, mempool.space) | retried twice, 30 s and 120 s later; then logged at error | written with that half empty (`fullNodes.count: null` or `miningPools: []`); both failing keeps the previous file. The next run, three hours later, tries again until the day's file is complete |
| `cron-fx-rates` | the whole run (one source) | the run fails | the previous file stays on R2 |

The news Workers downgrade 429 to a warning because a publisher limiting a
bot is a policy decision on their side, not a defect in the Worker — the
dashboard should not show it as an error.

**Acceptable:** a single feed refusing now and then; the next tick 15
minutes later fetches it again and its items return. The payload still
carries every other feed.

**Not acceptable — act on it:**

- **The same feed refuses for hours.** The payload is rebuilt on every
  tick, so that publisher's items are absent from every tick it fails and
  the publisher silently disappears from the app. Check
  `_meta.validatedFeeds` over several ticks; a feed that stays missing is
  blocking the Worker, and changing or dropping it is a source decision
  ([ADR-0002](adr/0002-data-sources-and-apis.md),
  [research note](research/news-feed-sources.md)).
- **Every feed of a language fails.** The run throws
  `[<lang>] All <n> feeds failed`, nothing is written and the file's
  `fetchedAt` stops moving. The watchdog reports it once the file is older
  than 45 minutes; it runs hourly on a best-effort schedule, so expect the
  issue within one to two hours.
- **CoinGecko refuses `cron-history`.** It makes seven requests per run
  (five ranges plus `/coins/bitcoin` and `/global`; the 1Y response also
  feeds the market snapshot) against the Demo tier's 30 per minute. At that
  rate a 429 points to keyless calls sharing the budget of Cloudflare's
  egress IP with other callers; storing a key (section 6) gives the Worker
  its own budget. A revoked key shows as refused requests (401), not as
  429. Look at `history Worker done. successes=… failures=…
  skipped=…` in the logs.

## 5. Stale data — Worker failure or upstream outage?

The watchdog opens an issue when a 15-minute payload is older than 45
minutes, a daily one older than 26 hours, or `history-ALL.json` older than
48 hours (`tools/cdn-watchdog/payloads.js`).
Its report names a mode per payload; start from it.

**Step 1 — is the CDN serving at all?**

```bash
curl -sS -o /dev/null -D - https://data.bitcoin-dashboard.app/data/market.json | grep -iE '^(HTTP|cache-control|cf-cache-status|last-modified)'
```

`HTTP/2 200`, `cf-cache-status: DYNAMIC` and a `last-modified` close to
`fetchedAt` is healthy. When **every** file fails at once, the status
decides where to look:

- **401, 403 or 429** — the edge may be refusing *this caller*, not
  serving nothing. In #103 the zone's Bot Fight Mode challenged the
  watchdog's datacenter runner while the payloads were served normally to
  every other caller. Repeat the request from a second network (a home
  connection, a phone) before suspecting R2; if that one gets 200, look at
  the zone's bot and WAF settings. A request from a CI runner or a cloud
  machine can hit the same refusal. The watchdog reports these statuses as
  `blocked`, separately from `unreachable`.
- **404 or 5xx** — the route or the R2 custom domain; not a producer,
  since a producer that fails leaves the previous object in place.

**Step 2 — which payloads are old?** Run the age loop from section 3.

- **All files of one Worker old, others fresh** → that Worker did not
  write. Go to the logs.
- **All files of every Worker old** → common cause: the Workers are not
  running (account, plan, a failed deploy of `all`), or R2 writes fail.
- **`news-*.json` fresh but with fewer feeds in `_meta.validatedFeeds`** →
  upstream, not Worker: the Worker ran and reports the feeds it could not
  read.
- **`network-health.json` fresh with `fullNodes.count: null` or empty
  `miningPools`** → one upstream failed all three attempts; the Worker
  worked.
- **`fx-rates.json` with a fresh `_meta.fetchedAt` but an old
  `_meta.date`** → the ECB has not published (weekend, TARGET holiday);
  the Worker is fine. The watchdog allows for this separately.

A `fetchedAt` that does not move is a Worker that did not write — either it
failed or every one of its sources failed. The exception is
`network-health.json`: it moves once a day, and a later run that leaves
today's file alone is healthy (the log table below names its lines). A `fetchedAt` that
moves with thin content is usually the Worker reporting an upstream
problem — though a Worker bug, such as a filter that drops too much, looks
the same; the logs tell them apart.

**Step 3 — the Cloudflare logs.** Dashboard → *Workers & Pages* → the
Worker → *Observability*. Every invocation is sampled (`head_sampling_rate
= 1`). Look for:

| Log line | Means |
|---|---|
| `history Worker done. successes=6 failures=0 skipped=1` | `cron-history` healthy — five ranges and `market.json` written; `history-ALL.json` not due (95 ticks of 96) |
| `history Worker done. successes=7 failures=0 skipped=0` | the same, on the one tick a day that appends to `history-ALL.json` |
| `history-ALL not written: … reseed it (docs/runbook.md)` | the long-range file is missing, unreadable, invalid or more than eight weeks behind; nothing was written — section 8 |
| `Task <i> failed:` / `Failed tasks: …` | one range or the snapshot not written; the reason follows (HTTP status, timeout, `not written: …` from the write guard) |
| `All history/market tasks failed` | nothing written this tick |
| `[<lang>] Uploaded <n> items from <x>/<y> feeds (failures=<k>)` | news run finished |
| `[<lang>] <feed> FAIL: …` | that feed failed (warn for 429, error otherwise) |
| `[<lang>] All <n> feeds failed` | nothing written this tick |
| `<source>: attempt <i>/3 failed (…) — retrying in <s> s` | `cron-network-stats` retrying |
| `Uploaded network-health.json: nodes=<ok\|missing> pools=<n> health=<label>` | `cron-network-stats` finished; `missing` or `pools=0` names the failed source |
| `network-health.json is complete for today — nothing to do` | `cron-network-stats` healthy — the normal line on the seven runs after 01:00 UTC |
| `network-health.json not uploaded: no more complete than today's stored copy` | a catch-up run found a source still down; today's file stays as it is |
| `Both upstreams failed — previous network-health.json on R2 remains` | nothing written by this run; the next one is three hours later, the last of the day at 22:00 UTC |
| `FX rates uploaded successfully (date=…)` | `cron-fx-rates` healthy |
| `GET <url> timed out after 10000 ms` | upstream accepted the connection and did not answer |
| Exceeded CPU / error 1102 | the free-tier CPU limit killed the invocation (ADR-0003, risks) |

No invocation at all at the scheduled minute means the trigger is not
firing: check the cron trigger in the Worker's settings against its
`wrangler.toml`, and the last deploy.

The same logs from a terminal, live (needs Cloudflare access):

```bash
npx wrangler@4 tail bitcoin-dashboard-cron-history --format pretty
```

```bash
npx wrangler@4 tail bitcoin-dashboard-cron-news-en --format pretty --status error
```

## 6. Secret rotation

Two credentials, in two different places, guarding two different things.
The Android upload key, which signs release builds rather than the data
pipeline, is described in
[distribution.md, "Android signing"](deployment/distribution.md#android-signing).

### `CLOUDFLARE_API_TOKEN` (with `CLOUDFLARE_ACCOUNT_ID`)

- **Lives in:** GitHub → repository *Settings → Environments →
  `production`* → *Environment secrets*. Used only by the deploy workflow,
  whose `deploy` job runs in that environment: each run waits for the
  maintainer's approval, and only `main` and `v*` tags may deploy to it.
- **Grants:** the *Edit Cloudflare Workers* template plus *Workers R2
  Storage: Edit*, scoped to the project's account (see the header of
  `deploy_workers.yml`).
- **What breaks while rotating:** deploys only. The running Workers use
  their R2 binding, not this token, so the cron runs and the CDN are
  untouched even if the token is revoked.

Steps:

1. Cloudflare dashboard → *My Profile → API Tokens* → create a token with
   the same template, permission and account scope.
2. Store it in the `production` environment secret (needs the token and
   repository admin):

   ```bash
   gh secret set CLOUDFLARE_API_TOKEN --env production --repo Lixold/bitcoin-dashboard
   ```

3. Run the deploy workflow for one Worker (section 1), approve the
   pending deployment, and confirm it is green.
4. Only then roll or delete the old token in Cloudflare. Revoking it
   first leaves the repository unable to deploy until step 2 is done.

### `COINGECKO_API_KEY`

- **Lives in:** the Worker secret of `bitcoin-dashboard-cron-history` on
  Cloudflare — not in GitHub. Optional: without it the Worker calls
  CoinGecko keyless on the public Demo limit.
- **Sent as:** `x-cg-demo-api-key`.
- **What breaks while rotating:** if the old key is revoked before the new
  one is stored, the requests carry a key CoinGecko no longer accepts
  and are refused rather than served on the keyless limit; every `cron-history` task fails and
  `history-*.json` and `market.json` stop updating (the last good copies
  stay on R2). The app then shows them ageing.

Steps:

1. CoinGecko developer dashboard → create a new Demo API key.
2. Store it on the Worker (needs Cloudflare access and the
   key; the command prompts for the value, so it does not land in shell
   history):

   ```bash
   npx wrangler@4 secret put COINGECKO_API_KEY --name bitcoin-dashboard-cron-history
   ```

   This publishes a new version of the Worker from the code currently
   deployed (not from `main`) with the new secret; later deploys keep
   it.
3. Wait for the next quarter hour and check that `market.json` and the
   history files moved (section 3).
4. Only then revoke the old key at CoinGecko.

To see which secrets the Worker holds, names only (needs Cloudflare access):

```bash
npx wrangler@4 secret list --name bitcoin-dashboard-cron-history
```

## 7. R2 and the CDN

- **Bucket:** `bitcoin-dashboard-data`, bound as `BUCKET` in every
  Worker. Every object lives under `data/`; the layout is in
  [ADR-0003](adr/0003-backend-cloudflare-workers-r2.md#r2-file-layout).
- **Public URL:** the bucket is served on the custom domain
  `data.bitcoin-dashboard.app`; object key `data/market.json` is
  `https://data.bitcoin-dashboard.app/data/market.json`. A missing key
  answers `404`.
- **Writes:** only the Workers write, through the binding — with one
  exception: `history-ALL.json` is first put there by hand (section 8) and
  appended by `cron-history` after that. Each write replaces the object
  whole; a run that fails before its write leaves the
  previous object in place, so a failure shows as age, never as a
  half-written file.
- **Cache behaviour:** the Workers set `Cache-Control` per file
  (`max-age=900` for the 15-minute files, `86400` for the daily ones, as
  in ADR-0003), but
  the edge does not cache them — every response is `cf-cache-status:
  DYNAMIC` (section 5 step 1). A new object is therefore visible
  on the next request. **Do not add a cache rule for JSON on this zone**
  without first lowering the `max-age` of the daily files; the reason is in
  [ADR-0003, Cache-Control policy](adr/0003-backend-cloudflare-workers-r2.md#cache-control-policy).

Reading an object straight from R2, bypassing the domain — useful when the
CDN answers wrong and the question is whether the object itself is fine
(needs Cloudflare access):

```bash
npx wrangler@4 r2 object get bitcoin-dashboard-data/data/market.json --remote --pipe | jq '.fetchedAt'
```

If R2 holds a fresh object and the domain does not serve it, the problem is
the custom domain or a zone rule, not the Worker.

## 8. The long-range history: seed, upload, reseed

`data/history-ALL.json` holds one close per ISO week since 2010 (#44,
[ADR-0009](adr/0009-long-range-price-history.md)). The full history behind
it is too heavy for a free-tier Worker to read, so the file is built once
on a machine with Node 24 and put on R2 by hand; `cron-history` then keeps
it current. The same steps reseed it.

**When.** Once, before or right after the merge of #44 and the deploy of
`cron-history` — until the object exists the watchdog reports
`history-ALL` as unreachable and the Worker logs `… is missing`. After
that, only when the Worker says `reseed it`: the object was lost, a stored
file failed its check, or an outage left more than eight weeks to fill.

**1 — Build the file** (no Cloudflare access needed; one request to
mempool.space):

```bash
node tools/history-seed/seed.js --out=history-ALL.json
```

It prints the number of weeks, the first and last point and the
`fetchedAt`. Expect a first point of 2010-07-19, a last point within the
hour, and about 860 weeks, one more for every week after 2026-12-08. A body
that would fail the Worker's own write guard is refused and nothing is
written.

**2 — Upload it** (needs Cloudflare access):

```bash
npx wrangler@4 r2 object put bitcoin-dashboard-data/data/history-ALL.json --remote --file history-ALL.json --content-type application/json --cache-control "public, max-age=3600"
```

`--remote` is not optional: without it Wrangler 4 writes to a local
simulation of the bucket and reports success. This step and the next have
not been run against the live bucket yet: the first upload is the one #44
leaves to the maintainer. Step 1 was run on 2026-12-08 and wrote 856 weeks.

**3 — Check it on the CDN** with the `history-ALL` spot check of section 3,
and with the watchdog:

```bash
node tools/cdn-watchdog/run.js --dry-run
```

**4 — The next day.** The first append runs at the first quarter hour after
the uploaded `fetchedAt` is a day old. The file then carries a fresh
`fetchedAt` and either the same number of weeks with a newer last point
or one week more. A reseed resets that clock: the Worker leaves a freshly
uploaded file alone for 24 hours.
