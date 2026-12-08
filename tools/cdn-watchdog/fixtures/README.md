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
