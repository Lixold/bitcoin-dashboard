// MIT License — Copyright (c) 2026 Lixold
//
// Seed `data/history-ALL.json`, the weekly closes since 2010 (#44,
// ADR-0009).
//
// The full mempool.space price history is 1.1 MB, and parsing and
// bucketing it takes more CPU than a free-tier Worker invocation may spend,
// so `cron-history` only ever appends to the file. This script builds it
// from scratch, once, on the maintainer's machine:
//
//   node tools/history-seed/seed.js [--out=<path>]
//
// It fetches the full history, reduces it to one close per ISO week with
// the same `weeklyCloses` the Worker uses, checks the result with the same
// write guard the Worker applies before it stores the file, and writes it
// to a local file (default `history-ALL.json` in the current directory).
// It uploads nothing: putting the file on R2 is the maintainer's step, in
// docs/runbook.md. Running it again rebuilds the file from scratch, which
// is also how the series is repaired after an outage longer than the
// Worker fills.
//
// The bucketing and the write guard are imported from `workers/`, so the
// seed and the Worker cannot drift apart. Neither pulls in a dependency;
// the script runs on a bare Node 24.

import { writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";

import { getJson, isoUtcSeconds } from "../../workers/_shared/lib.js";
import {
  mempoolPoints,
  weeklyCloses,
} from "../../workers/_shared/weekly_closes.js";
import { validateHistory } from "../../workers/cron-history/src/index.js";

/** The full price history, newest first, about 1.1 MB. */
export const MEMPOOL_HISTORY_URL =
  "https://mempool.space/api/v1/historical-price?currency=USD";

/**
 * How long the one request may take. The shared default of 10 s is sized
 * for the Workers' small bodies; this one is a megabyte.
 */
export const SEED_TIMEOUT_MS = 60_000;

/**
 * Build the `history-ALL.json` payload from mempool.space's full history
 * body, stamped `fetchedAt` = `now`.
 *
 * Throws when the result fails the Worker's write guard — a body that was
 * truncated, emptied or reshaped never becomes a seed. Pure: no I/O.
 */
export function buildHistoryAll(body, now) {
  const { timestamps, prices } = weeklyCloses(mempoolPoints(body?.prices));
  const payload = {
    range: "ALL",
    currency: "usd",
    fetchedAt: isoUtcSeconds(now),
    timestamps,
    prices,
  };
  const rejected = validateHistory("ALL", payload);
  if (rejected) {
    throw new Error(`history-ALL not built: ${rejected}`);
  }
  return payload;
}

/**
 * Fetch, build and write the seed. `fetchJson`, `now` and `write` are
 * injectable for tests. Returns the payload written.
 */
export async function seed({
  out,
  now = new Date(),
  fetchJson = (url) => getJson(url, {}, { timeoutMs: SEED_TIMEOUT_MS }),
  write = (path, text) => writeFileSync(path, text),
}) {
  const body = await fetchJson(MEMPOOL_HISTORY_URL);
  const payload = buildHistoryAll(body, now);
  write(out, JSON.stringify(payload));
  return payload;
}

function main() {
  const outArg = process.argv.find((a) => a.startsWith("--out="));
  const out = resolve(outArg ? outArg.slice(6) : "history-ALL.json");
  return seed({ out }).then((payload) => {
    const first = new Date(payload.timestamps[0]).toISOString();
    const last = new Date(payload.timestamps.at(-1)).toISOString();
    console.log(
      `Wrote ${out}: ${payload.timestamps.length} weekly closes, ` +
        `${first} to ${last}, fetchedAt ${payload.fetchedAt}.`,
    );
  });
}

// Only when run as the entry point — the tests import this module, and
// importing it must not fetch anything.
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((exc) => {
    console.error(`Seed failed: ${exc.message}`);
    process.exitCode = 1;
  });
}
