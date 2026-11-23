// MIT License — Copyright (c) 2026 Lixold
//
// Cloudflare Worker: Bitcoin price history + market snapshot from CoinGecko.
//
// Replaces scripts/fetch_history.py. The data shapes, range mapping, and R2
// output keys are kept identical so the Flutter app does not need any change.
//
// Outputs (R2 bucket bitcoin-dashboard-data, keys match what the app reads):
//   data/history-1D.json, data/history-1W.json, data/history-1M.json,
//   data/history-3M.json, data/history-1Y.json
//   data/market.json
//
// `market.json` also carries `volume30d`, the mean daily volume of the 30
// days before the current figure, derived from the `total_volumes` of the
// 1Y request this Worker already makes — no extra upstream call. See
// volumeMean30d below and ADR-0005.
//
// History timestamps are milliseconds since the Unix epoch (UTC), passed
// through from CoinGecko unmodified. See ADR-0005 and mapPriceSeries below.
//
// CoinGecko Demo tier — 30 req/min, no key required, but COINGECKO_API_KEY
// (if set as a Worker secret) raises the limit and is sent as the
// `x-cg-demo-api-key` header.

import { getJson, isoUtcSeconds, putJson } from "../../_shared/lib.js";

const COINGECKO_BASE = "https://api.coingecko.com/api/v3";

// Range -> CoinGecko `days` parameter. The Demo tier rejects anything beyond
// 365 days, so no "ALL" entry here (matches the Python script).
const RANGE_TO_DAYS = {
  "1D": "1",
  "1W": "7",
  "1M": "30",
  "3M": "90",
  "1Y": "365",
};

// CDN cache for the 15-min files. Matches the cron cadence so a CDN miss is
// at most one cron tick stale.
const HISTORY_CACHE_CONTROL = "public, max-age=900";

function authHeaders(env) {
  // Demo tier uses `x-cg-demo-api-key`. Omit entirely when no key is set so
  // CoinGecko falls back to the public Demo rate limit instead of 401'ing
  // on an empty string.
  return env.COINGECKO_API_KEY
    ? { "x-cg-demo-api-key": env.COINGECKO_API_KEY }
    : {};
}

/**
 * Coerce a CoinGecko field to a finite number, or `null` if it is not one.
 *
 * Deliberately narrower than bare `Number()`: that maps `null`, `""` and `[]`
 * to `0`, which would turn a missing price into a real-looking 0 USD point in
 * the chart. Only actual numbers and numeric strings are accepted.
 */
function toFiniteNumber(value) {
  if (typeof value === "number") return Number.isFinite(value) ? value : null;
  if (typeof value === "string" && value.trim() !== "") {
    const n = Number(value);
    return Number.isFinite(n) ? n : null;
  }
  return null;
}

/**
 * Flatten CoinGecko's `[[ts_ms, price], ...]` pairs into the two parallel
 * arrays the client contract specifies (see ADR-0005).
 *
 * **Timestamps are emitted verbatim as milliseconds since the Unix epoch,
 * UTC** — the unit CoinGecko itself returns. Do not coerce them with `| 0`,
 * `>>> 0`, or any other bitwise operator: JavaScript converts to a signed
 * 32-bit integer first, and a millisecond epoch (~1.79e12) wraps. That bug
 * shipped corrupted history for every range — timestamps decoded to 2006-2009
 * and the 3M and 1Y series were no longer monotonic because the wraparound
 * fell inside the array.
 *
 * Pairs whose timestamp or price is not a finite number are dropped, so the
 * two arrays stay index-aligned and no `null` ever reaches the payload.
 */
export function mapPriceSeries(rawPrices) {
  const pairs = Array.isArray(rawPrices) ? rawPrices : [];
  const timestamps = [];
  const prices = [];

  for (const pair of pairs) {
    if (!Array.isArray(pair)) continue;
    const ts = toFiniteNumber(pair[0]);
    const price = toFiniteNumber(pair[1]);
    if (ts === null || price === null) continue;
    timestamps.push(ts);
    prices.push(price);
  }

  return { timestamps, prices };
}

// === Write guard ============================================================
//
// A `200` from CoinGecko is not proof of a usable payload: `{"prices": []}`
// or a body whose every pair `mapPriceSeries` drops would otherwise be
// uploaded over the last good file. The CDN watchdog notices afterwards, but
// by then the good copy is gone. These checks run before `putJson`; a
// payload that fails one is not written and its task counts as failed.

/**
 * Points a healthy range returns, measured on the CDN capture of
 * 2026-09-13 (`tools/cdn-watchdog/fixtures/cdn-2026-09-13/`) and on
 * `test/support/fixtures/history-*.json` (1W and 1M of 2026-09-10, 1D, 3M
 * and 1Y of 2026-11-21) — the same count for each range on every capture:
 * 1D every 5 min, 1W/1M/3M hourly, 1Y daily, each including both ends.
 */
export const EXPECTED_POINTS = {
  "1D": 288,
  "1W": 169,
  "1M": 721,
  "3M": 2161,
  "1Y": 366,
};

/**
 * Share of `EXPECTED_POINTS` a payload must reach to be written. Half is
 * generous slack for a source that thins a series now and then, and still
 * refuses a truncated or emptied body.
 */
export const MIN_POINT_SHARE = 0.5;

/** The smallest point count accepted for `range`, inclusive. */
export function minPoints(range) {
  return Math.ceil(EXPECTED_POINTS[range] * MIN_POINT_SHARE);
}

function isFiniteNumber(value) {
  return typeof value === "number" && Number.isFinite(value);
}

/**
 * Judge a `history-{range}.json` payload before it is written.
 *
 * Returns `null` when it may be written, otherwise the reason it may not.
 * Pure: no I/O, no clock.
 */
export function validateHistory(range, payload) {
  if (!Object.hasOwn(EXPECTED_POINTS, range)) {
    return `unknown range ${String(range)}`;
  }
  const { timestamps, prices } = payload ?? {};
  if (!Array.isArray(timestamps) || !Array.isArray(prices)) {
    return "timestamps or prices is not an array";
  }
  if (timestamps.length !== prices.length) {
    return `timestamps (${timestamps.length}) and prices ` +
      `(${prices.length}) differ in length`;
  }
  const min = minPoints(range);
  if (timestamps.length < min) {
    return `${timestamps.length} points, at least ${min} required ` +
      `(${EXPECTED_POINTS[range]} expected)`;
  }
  for (let i = 0; i < timestamps.length; i++) {
    if (!isFiniteNumber(timestamps[i]) || !isFiniteNumber(prices[i])) {
      return `point ${i} is not a pair of finite numbers`;
    }
    if (i > 0 && timestamps[i] <= timestamps[i - 1]) {
      return `timestamps not strictly increasing at index ${i}`;
    }
  }
  return null;
}

/**
 * Judge a `market.json` payload before it is written: `ath` and
 * `marketCap` must be finite numbers. Returns `null` or the reason.
 */
export function validateMarket(payload) {
  const missing = ["ath", "marketCap"].filter(
    (field) => !isFiniteNumber(payload?.[field]),
  );
  return missing.length
    ? `missing or not a number: ${missing.join(", ")}`
    : null;
}

// === 30-day volume mean (#93) ==============================================
//
// `volume24h` alone cannot say whether today's trading is high or low. The
// 1Y `market_chart` response carries `total_volumes` as one point per
// calendar day at 00:00 UTC — each the 24 h volume of the day that ended
// there — followed by one live point at the time of the request: the same
// rolling 24 h figure `volume24h` carries, read in a separate request. The
// mean is taken over the daily points of the 30 days before that live
// point, so it never includes the figure it is compared with.

/** The window the mean covers, in days. */
export const VOLUME_MEAN_DAYS = 30;

const DAY_MS = 86_400_000;

/**
 * Mean daily volume over the `VOLUME_MEAN_DAYS` days before the newest
 * point of CoinGecko's `total_volumes` (`[[ts_ms, volume], …]`).
 *
 * Returns `{ mean, days }`: `days` is the number of daily samples the mean
 * was taken over — 30 for a full window, fewer when the series is short or
 * has gaps, so a mean over six days never reads as a 30-day mean. `mean`
 * is rounded to a whole amount (`volume24h` is an integer too). A
 * timestamp seen twice counts once. Returns `null` when no
 * sample is left. Pure: no I/O, no clock — the window is anchored on the
 * series' own newest point.
 */
export function volumeMean30d(rawVolumes) {
  const points = [];
  for (const pair of Array.isArray(rawVolumes) ? rawVolumes : []) {
    if (!Array.isArray(pair)) continue;
    const ts = toFiniteNumber(pair[0]);
    const volume = toFiniteNumber(pair[1]);
    if (ts === null || volume === null || volume < 0) continue;
    points.push([ts, volume]);
  }
  points.sort((a, b) => a[0] - b[0]);
  // One sample per timestamp, so `days` never counts a day twice.
  const unique = points.filter((p, i) => i === 0 || p[0] !== points[i - 1][0]);
  if (unique.length < 2) return null;

  // The newest point is the live figure; the window is the 30 days before.
  const anchor = unique[unique.length - 1][0];
  const from = anchor - VOLUME_MEAN_DAYS * DAY_MS;
  const samples = unique
    .slice(0, -1)
    .filter(([ts]) => ts >= from && ts < anchor)
    .slice(-VOLUME_MEAN_DAYS);
  if (samples.length === 0) return null;

  const sum = samples.reduce((acc, [, volume]) => acc + volume, 0);
  return { mean: Math.round(sum / samples.length), days: samples.length };
}

function fetchMarketChart(rangeKey, env) {
  const days = RANGE_TO_DAYS[rangeKey];
  const url =
    `${COINGECKO_BASE}/coins/bitcoin/market_chart` +
    `?vs_currency=usd&days=${days}`;
  return getJson(url, authHeaders(env));
}

function toHistory(rangeKey, raw) {
  const { timestamps, prices } = mapPriceSeries(raw.prices);

  return {
    range: rangeKey,
    currency: "usd",
    fetchedAt: isoUtcSeconds(new Date()),
    timestamps,
    prices,
  };
}

async function fetchMarket(env, volume30d) {
  // /coins/bitcoin doesn't expose BTC dominance, so we make one extra /global
  // call. Both run in parallel — total of two requests for the market block.
  const coinUrl =
    `${COINGECKO_BASE}/coins/bitcoin` +
    "?localization=false&tickers=false&community_data=false" +
    "&developer_data=false&sparkline=false";
  const globalUrl = `${COINGECKO_BASE}/global`;

  const [coin, glob] = await Promise.all([
    getJson(coinUrl, authHeaders(env)),
    getJson(globalUrl, authHeaders(env)),
  ]);

  const md = coin.market_data || {};
  const marketCapPct =
    (glob.data && glob.data.market_cap_percentage) || {};

  return {
    fetchedAt: isoUtcSeconds(new Date()),
    currency: "usd",
    marketCap: md.market_cap ? md.market_cap.usd : null,
    volume24h: md.total_volume ? md.total_volume.usd : null,
    volume30d,
    ath: md.ath ? md.ath.usd : null,
    athDate: md.ath_date ? md.ath_date.usd : null,
    atl: md.atl ? md.atl.usd : null,
    atlDate: md.atl_date ? md.atl_date.usd : null,
    circulatingSupply: md.circulating_supply ?? null,
    totalSupply: md.total_supply ?? null,
    maxSupply: md.max_supply ?? null,
    btcDominance: marketCapPct.btc ?? null,
  };
}

export async function runAll(env) {
  // Per-task isolation — a transient CoinGecko hiccup on one range must not
  // erase the data we already have for the others. Each task is settled
  // independently; the Worker only throws when literally nothing succeeded.
  // A payload the write guard rejects fails its task the same way, so the
  // last good file stays on R2.
  const tasks = [];

  // One request per range. The 1Y response also feeds the volume mean of
  // market.json, so it is shared rather than fetched twice.
  const charts = Object.fromEntries(
    Object.keys(RANGE_TO_DAYS).map((rangeKey) => [
      rangeKey,
      fetchMarketChart(rangeKey, env),
    ]),
  );

  for (const rangeKey of Object.keys(RANGE_TO_DAYS)) {
    tasks.push(
      (async () => {
        const history = toHistory(rangeKey, await charts[rangeKey]);
        const rejected = validateHistory(rangeKey, history);
        if (rejected) {
          throw new Error(`history-${rangeKey} not written: ${rejected}`);
        }
        await putJson(
          env,
          `data/history-${rangeKey}.json`,
          history,
          HISTORY_CACHE_CONTROL,
        );
        return `history-${rangeKey}`;
      })(),
    );
  }

  tasks.push(
    (async () => {
      // A failed or unusable 1Y response costs the mean, not market.json:
      // the snapshot is written with `volume30d: null` and the history task
      // reports the failure.
      const volume30d = await charts["1Y"]
        .then((raw) => volumeMean30d(raw?.total_volumes))
        .catch(() => null);
      const market = await fetchMarket(env, volume30d);
      const rejected = validateMarket(market);
      if (rejected) {
        throw new Error(`market not written: ${rejected}`);
      }
      await putJson(env, "data/market.json", market, HISTORY_CACHE_CONTROL);
      return "market";
    })(),
  );

  const results = await Promise.allSettled(tasks);

  let successes = 0;
  const failures = [];
  results.forEach((r, i) => {
    if (r.status === "fulfilled") {
      successes += 1;
    } else {
      failures.push(r.reason && r.reason.message ? r.reason.message : String(r.reason));
      console.error(`Task ${i} failed:`, r.reason);
    }
  });

  console.log(
    `history Worker done. successes=${successes} failures=${failures.length}`,
  );
  if (failures.length) {
    console.warn(`Failed tasks: ${failures.join("; ")}`);
  }

  if (successes === 0) {
    throw new Error("All history/market tasks failed");
  }
}

export default {
  // The `scheduled` handler is invoked by the cron trigger declared in
  // wrangler.toml. waitUntil keeps the Worker alive past the synchronous
  // return so all R2 writes settle even on slow upstreams.
  async scheduled(event, env, ctx) {
    ctx.waitUntil(runAll(env));
  },
};
