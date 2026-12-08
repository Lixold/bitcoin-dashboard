// MIT License — Copyright (c) 2026 Lixold
//
// Weekly closes for the long-range price history (`data/history-ALL.json`,
// #44, ADR-0009).
//
// One pure function turns any price series — mempool.space's weekly points
// before 2022, its hourly points since 2023, or a mix of both — into one
// point per ISO week: the last point inside that week, with that point's own
// timestamp. The seed script (`tools/history-seed/`) and the daily append of
// `cron-history` both call it, so the file they write is the same definition
// of a week whichever of the two wrote it.
//
// An ISO week runs from Monday 00:00:00.000 UTC up to, and not including,
// the next Monday 00:00 UTC. A week that holds no point has no close and is
// skipped — the series does not invent a price for it.

const DAY_MS = 86_400_000;

/** The length of an ISO week, in milliseconds. */
export const WEEK_MS = 7 * DAY_MS;

// 1970-01-01 was a Thursday; the first Monday of the epoch is 1970-01-05.
const EPOCH_MONDAY_MS = 4 * DAY_MS;

/**
 * Monday 00:00 UTC of the ISO week that holds `ms` (milliseconds since the
 * Unix epoch), in milliseconds. Correct on both sides of the epoch.
 */
export function isoWeekStart(ms) {
  const into = (((ms - EPOCH_MONDAY_MS) % WEEK_MS) + WEEK_MS) % WEEK_MS;
  return ms - into;
}

function isFiniteNumber(value) {
  return typeof value === "number" && Number.isFinite(value);
}

/**
 * Map mempool.space's `prices` array (`[{ time: <unix s>, USD: <number> }]`,
 * newest first as the endpoint serves it) to `{ time, price }` points with
 * `time` in milliseconds, the unit of every history payload (ADR-0005).
 *
 * An entry whose time is not a finite number, or whose USD price is not a
 * finite number above zero, is dropped: a zero or missing price would read
 * as a real close in a weekly chart. Order is left as it came; the bucketing
 * sorts.
 */
export function mempoolPoints(rawPrices) {
  const points = [];
  for (const entry of Array.isArray(rawPrices) ? rawPrices : []) {
    const time = entry?.time;
    const price = entry?.USD;
    if (!isFiniteNumber(time) || !isFiniteNumber(price) || price <= 0) continue;
    points.push({ time: time * 1000, price });
  }
  return points;
}

/**
 * Reduce `points` (`{ time: <ms>, price }`, in any order) to one point per
 * ISO week: the last point inside the week, with its own timestamp.
 *
 * Returns `{ timestamps, prices }`, index-aligned and strictly increasing,
 * as every `history-*.json` carries them. A week with no point is absent. A
 * point whose time or price is not a finite number is ignored; two points
 * at the same instant keep the one listed later. Pure: no I/O, no clock.
 */
export function weeklyCloses(points) {
  const valid = (Array.isArray(points) ? points : []).filter(
    (p) => isFiniteNumber(p?.time) && isFiniteNumber(p?.price),
  );
  // Stable sort: two points at the same instant keep their input order,
  // so the later one in the input wins below.
  const sorted = valid
    .map((p, i) => ({ ...p, i }))
    .sort((a, b) => a.time - b.time || a.i - b.i);

  const timestamps = [];
  const prices = [];
  let week = null;
  for (const { time, price } of sorted) {
    const start = isoWeekStart(time);
    if (start === week) {
      // A later point inside the same week replaces the close.
      timestamps[timestamps.length - 1] = time;
      prices[prices.length - 1] = price;
    } else {
      week = start;
      timestamps.push(time);
      prices.push(price);
    }
  }
  return { timestamps, prices };
}
