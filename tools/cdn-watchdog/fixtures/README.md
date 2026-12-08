# Captured payloads

What the CDN actually served, values untouched — a capture, not an
invention. Re-capture into a new dated directory rather than editing
these; a test that asserts on an age pins `now` to the capture instead.

`cdn-2026-09-13/` — fetched 2026-09-13 at 20:23 UTC:

```bash
for f in market history-1D history-1W history-1M history-3M history-1Y \
         fx-rates news-en news-de network-health; do
  curl -sS -o "$f.json" "https://data.bitcoin-dashboard.app/data/$f.json"
done
```

Eight of the ten pass every check in `../payloads.js` — freshness, volume,
field types and the history time axis. `news-en.json` does not since #175
raised the news floor to five: it carries the three items a Sunday left in
the fixed 24-hour window, which the fill rule now tops up, so a list that
short is reported. `network-health.json` does not either, and that is why
it was kept: it carries a `_meta.fetchedAt` well inside its 26-hour
window and a `fullNodes.count` of `null` — #29's breakage, fixed in #101
but not yet deployed when the capture was taken.
It is the only real specimen of #43's second failure mode in the set.
The type and time-axis checks (#42) leave its report unchanged: its fields
carry the types the app reads, and a `null` count is a type the model
allows — that half the screen has nothing to render stays the volume
check's finding.

`cdn-2026-11-23/` — `market.json` alone, fetched 2026-11-23 at 20:15 UTC
with the same `curl`, after #93 was deployed. It is the first capture that
carries `volume30d`, and the field list of `market` resolves against it
since #182 added the two volume fields. Its freshness is not asserted on.

`seed-2026-12-08/` — `history-ALL.json` alone, and **not a CDN capture**:
the file was not published when #44 added its row. It is what
`tools/history-seed/` builds from the mempool.space body captured on
2026-12-08 at 21:03 UTC (`tools/history-seed/fixtures/`, values untouched),
stamped `fetchedAt` 2026-12-08T21:05:00+00:00 — the same build the seed
script runs before an upload, made with this command:

```bash
node --input-type=module -e '
import { readFileSync, writeFileSync } from "node:fs";
import { gunzipSync } from "node:zlib";
import { buildHistoryAll } from "./tools/history-seed/seed.js";
const body = JSON.parse(gunzipSync(readFileSync("tools/history-seed/fixtures/mempool-historical-price-usd.json.gz")));
writeFileSync("tools/cdn-watchdog/fixtures/seed-2026-12-08/history-ALL.json",
  JSON.stringify(buildHistoryAll(body, new Date("2026-12-08T21:05:00Z"))));'
```

It passes every check of its row. Replace it with a CDN capture in a new
dated directory once the file is served.
