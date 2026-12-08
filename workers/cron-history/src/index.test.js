// MIT License — Copyright (c) 2026 Lixold
//
// Unit tests for the CoinGecko price-series mapper.
//
// These exist because of a shipped data corruption: `Number(p[0]) | 0`
// coerced millisecond epochs to signed 32-bit integers, so every published
// history-*.json carried timestamps that decoded to 2006-2009, and the two
// longest ranges (3M, 1Y) wrapped inside the array and stopped being
// monotonic. The regression guards below assert the emitted unit
// (milliseconds, verbatim from CoinGecko) and monotonicity across a span
// wider than 2^32 ms.

import { afterEach, beforeEach, describe, it, mock } from "node:test";
import { strict as assert } from "node:assert";
import { readFileSync } from "node:fs";

import {
  ALL_STARTS_BY,
  APPEND_INTERVAL_MS,
  appendWeeklyClose,
  EXPECTED_POINTS,
  HISTORY_ALL_KEY,
  mapPriceSeries,
  MAX_MISSING_WEEKS,
  minPoints,
  runAll,
  validateHistory,
  validateMarket,
  VOLUME_MEAN_DAYS,
  volumeMean30d,
  weeksToClose,
} from "./index.js";
import { isoWeekStart, WEEK_MS } from "../../_shared/weekly_closes.js";

// Real-shaped CoinGecko `market_chart` excerpt: `[ts_ms, price]` pairs at the
// 5-minute cadence the 1D range returns, anchored on 2026-08-28 17:14:20 UTC.
const COINGECKO_1D_EXCERPT = [
  [1787937260000, 80871.4207164174],
  [1787937560000, 80912.03186513288],
  [1787937860000, 80798.55219871149],
  [1787938160000, 81147.90144270253],
];

// Anything above 2^31-1 ms wraps under `| 0`. Every value we emit is far
// beyond it, so this is the cheapest possible assertion of the unit.
const INT32_MAX = 2 ** 31 - 1;

function isMonotonic(values) {
  for (let i = 1; i < values.length; i++) {
    if (values[i] <= values[i - 1]) return false;
  }
  return true;
}

describe("mapPriceSeries — unit contract", () => {
  it("emits CoinGecko millisecond epochs verbatim", () => {
    const { timestamps, prices } = mapPriceSeries(COINGECKO_1D_EXCERPT);

    assert.deepEqual(timestamps, [
      1787937260000, 1787937560000, 1787937860000, 1787938160000,
    ]);
    assert.deepEqual(prices, [
      80871.4207164174, 80912.03186513288, 80798.55219871149,
      81147.90144270253,
    ]);
  });

  it("keeps every timestamp above the signed 32-bit ceiling", () => {
    const { timestamps } = mapPriceSeries(COINGECKO_1D_EXCERPT);
    for (const ts of timestamps) {
      assert.ok(ts > INT32_MAX, `${ts} wrapped to 32 bits`);
    }
  });

  it("decodes to the calendar date CoinGecko meant", () => {
    const { timestamps } = mapPriceSeries(COINGECKO_1D_EXCERPT);
    assert.equal(
      new Date(timestamps[0]).toISOString(),
      "2026-08-28T17:14:20.000Z",
    );
  });

  it("preserves the 5-minute spacing of the 1D range", () => {
    const { timestamps } = mapPriceSeries(COINGECKO_1D_EXCERPT);
    for (let i = 1; i < timestamps.length; i++) {
      assert.equal(timestamps[i] - timestamps[i - 1], 300000);
    }
  });
});

describe("mapPriceSeries — monotonicity", () => {
  it("stays monotonic across a span wider than 2^32 ms", () => {
    // 2161 hourly points = the real 3M payload size, spanning ~7.8e9 ms.
    // Under `| 0` the wraparound landed inside this array and the series
    // went backwards by ~4.29e9 ms — a 3M chart that computed to a span of
    // minus 9.4 days.
    const start = 1780158860000; // 2026-05-30T17:14:20Z
    const hourly = Array.from({ length: 2161 }, (_, i) => [
      start + i * 3600000,
      70000 + i,
    ]);

    const { timestamps, prices } = mapPriceSeries(hourly);

    assert.equal(timestamps.length, 2161);
    assert.ok(isMonotonic(timestamps));
    assert.ok(
      timestamps[timestamps.length - 1] - timestamps[0] > 2 ** 32,
      "test fixture must span more than 2^32 ms to be a regression guard",
    );
    assert.equal(prices.length, timestamps.length);
  });

  it("never emits a negative timestamp", () => {
    // 1M and 1Y shipped first timestamps of -1358395136 and -216024064.
    const { timestamps } = mapPriceSeries(COINGECKO_1D_EXCERPT);
    for (const ts of timestamps) assert.ok(ts > 0);
  });
});

describe("mapPriceSeries — malformed input", () => {
  it("drops pairs with a non-finite value and keeps the arrays aligned", () => {
    const { timestamps, prices } = mapPriceSeries([
      [1787937260000, 80871.42],
      [1787937560000, null],
      ["not-a-number", 80912.03],
      [1787938160000, 81147.9],
    ]);

    assert.deepEqual(timestamps, [1787937260000, 1787938160000]);
    assert.deepEqual(prices, [80871.42, 81147.9]);
    assert.equal(timestamps.length, prices.length);
  });

  it("skips entries that are not pairs", () => {
    const { timestamps, prices } = mapPriceSeries([
      [1787937260000, 80871.42],
      null,
      "garbage",
      [1787937560000, 80912.03],
    ]);

    assert.deepEqual(timestamps, [1787937260000, 1787937560000]);
    assert.equal(prices.length, 2);
  });

  it("returns empty arrays when prices is missing or not an array", () => {
    for (const input of [undefined, null, {}, "prices"]) {
      const { timestamps, prices } = mapPriceSeries(input);
      assert.deepEqual(timestamps, []);
      assert.deepEqual(prices, []);
    }
  });
});

// === Write guard (#129) =====================================================

const RANGES = ["1D", "1W", "1M", "3M", "1Y"];

// Captured CDN payloads, values untouched — shared with the app's tests.
function fixture(name) {
  const url = new URL(`../../../test/support/fixtures/${name}`, import.meta.url);
  return JSON.parse(readFileSync(url, "utf8"));
}

// A healthy-shaped series of `count` points, one hour apart.
function series(count) {
  const start = 1787937260000;
  return {
    timestamps: Array.from({ length: count }, (_, i) => start + i * 3600000),
    prices: Array.from({ length: count }, (_, i) => 80000 + i),
  };
}

describe("validateHistory — expected counts", () => {
  for (const range of RANGES) {
    it(`accepts the captured ${range} payload, which has the expected count`, () => {
      const payload = fixture(`history-${range}.json`);
      assert.equal(payload.timestamps.length, EXPECTED_POINTS[range]);
      assert.equal(validateHistory(range, payload), null);
    });
  }

  it("requires half of the expected count, rounded up", () => {
    assert.deepEqual(
      RANGES.map((range) => minPoints(range)),
      [144, 85, 361, 1081, 183],
    );
  });
});

describe("validateHistory — point-count threshold", () => {
  for (const range of RANGES) {
    const min = minPoints(range);
    it(`${range}: accepts ${min} points, rejects ${min - 1}`, () => {
      assert.equal(validateHistory(range, series(min)), null);
      assert.match(
        validateHistory(range, series(min - 1)),
        new RegExp(`^${min - 1} points, at least ${min} required`),
      );
    });
  }

  it("rejects an empty series", () => {
    assert.match(
      validateHistory("1D", { timestamps: [], prices: [] }),
      /^0 points/,
    );
  });

  it("rejects what mapPriceSeries makes of an empty prices array", () => {
    assert.notEqual(validateHistory("1M", mapPriceSeries([])), null);
  });
});

describe("validateHistory — shape and order", () => {
  it("rejects a series that is not strictly increasing", () => {
    const equal = series(200);
    equal.timestamps[100] = equal.timestamps[99];
    assert.match(
      validateHistory("1D", equal),
      /not strictly increasing at index 100/,
    );

    const backwards = series(200);
    backwards.timestamps[100] = backwards.timestamps[99] - 1;
    assert.match(validateHistory("1D", backwards), /index 100/);
  });

  it("accepts a series that rises by a single millisecond", () => {
    const payload = series(200);
    payload.timestamps[100] = payload.timestamps[99] + 1;
    assert.equal(validateHistory("1D", payload), null);
  });

  it("rejects arrays of different lengths", () => {
    const payload = series(200);
    payload.prices.pop();
    assert.match(validateHistory("1D", payload), /differ in length/);
  });

  it("rejects a non-finite value", () => {
    const payload = series(200);
    payload.prices[5] = null;
    assert.match(validateHistory("1D", payload), /point 5/);
  });

  it("rejects missing arrays and an unknown range", () => {
    assert.match(validateHistory("1D", {}), /not an array/);
    assert.match(validateHistory("1D", null), /not an array/);
    assert.match(validateHistory("5Y", series(400)), /unknown range/);
  });
});

describe("validateMarket", () => {
  it("accepts the captured market payload", () => {
    assert.equal(validateMarket(fixture("market.json")), null);
  });

  for (const field of ["ath", "marketCap"]) {
    it(`rejects a payload whose ${field} is missing or not a number`, () => {
      for (const value of [null, undefined, "126080", Number.NaN]) {
        const payload = { ...fixture("market.json"), [field]: value };
        assert.equal(
          validateMarket(payload),
          `missing or not a number: ${field}`,
        );
      }
    });
  }

  it("names both fields when both are missing", () => {
    assert.equal(
      validateMarket({ ath: null, marketCap: null }),
      "missing or not a number: ath, marketCap",
    );
  });

  it("does not require the fields the app can render without", () => {
    const payload = { ...fixture("market.json"), volume24h: null, atl: null };
    assert.equal(validateMarket(payload), null);
  });
});

describe("runAll — a rejected payload is not written", () => {
  const COIN = {
    market_data: {
      market_cap: { usd: 1578083556466 },
      ath: { usd: 126080 },
    },
  };
  const GLOBAL = { data: { market_cap_percentage: { btc: 58.4 } } };

  let written;
  let env;
  let respond;

  beforeEach(() => {
    written = [];
    env = { BUCKET: { put: async (key) => written.push(key) } };
    mock.method(console, "log", () => {});
    mock.method(console, "warn", () => {});
    mock.method(console, "error", () => {});
    mock.method(globalThis, "fetch", async (url) => ({
      ok: true,
      status: 200,
      json: async () => respond(String(url)),
    }));
  });

  afterEach(() => mock.restoreAll());

  // CoinGecko's `[[ts, price], …]` shape for `count` hourly points.
  function chart(count) {
    const { timestamps, prices } = series(count);
    return { prices: timestamps.map((ts, i) => [ts, prices[i]]) };
  }

  function daysOf(url) {
    return new URL(url).searchParams.get("days");
  }

  it("keeps an emptied range off R2 and writes the others", async () => {
    respond = (url) => {
      if (url.includes("/global")) return GLOBAL;
      if (url.includes("/market_chart")) {
        return daysOf(url) === "1" ? { prices: [] } : chart(2161);
      }
      return COIN;
    };

    await runAll(env);

    assert.deepEqual(written.sort(), [
      "data/history-1M.json",
      "data/history-1W.json",
      "data/history-1Y.json",
      "data/history-3M.json",
      "data/market.json",
    ]);
    const logged = console.error.mock.calls.map((c) => String(c.arguments[1]));
    assert.ok(
      logged.some((m) => m.includes("history-1D not written: 0 points")),
      `reason not logged: ${logged.join(" | ")}`,
    );
  });

  it("keeps market.json off R2 when ath is missing", async () => {
    respond = (url) => {
      if (url.includes("/global")) return GLOBAL;
      if (url.includes("/market_chart")) return chart(2161);
      return { market_data: { market_cap: { usd: 1 } } };
    };

    await runAll(env);

    assert.ok(!written.includes("data/market.json"));
    assert.equal(written.length, 5);
    const logged = console.error.mock.calls.map((c) => String(c.arguments[1]));
    assert.ok(
      logged.some((m) => m.includes("market not written: missing or not a number: ath")),
      `reason not logged: ${logged.join(" | ")}`,
    );
  });

  it("throws when every payload is rejected", async () => {
    respond = (url) => {
      if (url.includes("/global")) return GLOBAL;
      if (url.includes("/market_chart")) return { prices: [] };
      return {};
    };

    await assert.rejects(runAll(env), /All history\/market tasks failed/);
    assert.deepEqual(written, []);
  });
});

// === 30-day volume mean (#93) ==============================================

// CoinGecko `market_chart?vs_currency=usd&days=365`, captured 2026-11-23
// 09:36 UTC, values untouched: one point per day at 00:00 UTC plus the live
// point at the time of the request.
function upstreamCapture(name) {
  const url = new URL(`../fixtures/${name}`, import.meta.url);
  return JSON.parse(readFileSync(url, "utf8"));
}

const DAY = 86_400_000;
// 2026-11-23T00:00:00Z — a midnight, as CoinGecko's daily points are.
const MIDNIGHT = Date.UTC(2026, 10, 23);

// `count` daily points ending at MIDNIGHT, then one live point 9 h later.
function dailyVolumes(count, volumeOf = (i) => 1_000 + i) {
  const daily = Array.from({ length: count }, (_, i) => [
    MIDNIGHT - (count - 1 - i) * DAY,
    volumeOf(i),
  ]);
  return [...daily, [MIDNIGHT + 9 * 3_600_000, 999_999]];
}

describe("volumeMean30d — full series", () => {
  const volumes = upstreamCapture("coingecko-market-chart-365.json").total_volumes;

  it("takes the 30 daily points before the live one from the capture", () => {
    const result = volumeMean30d(volumes);
    // The 30 points before the live one: 2026-10-25 … 2026-11-23, 00:00 UTC.
    const expected = volumes.slice(-31, -1);
    assert.equal(
      new Date(expected[0][0]).toISOString(),
      "2026-10-25T00:00:00.000Z",
    );
    const mean = expected.reduce((a, [, v]) => a + v, 0) / expected.length;
    assert.deepEqual(result, { mean: Math.round(mean), days: VOLUME_MEAN_DAYS });
  });

  it("never includes the live point it is compared with", () => {
    const withSpike = volumes.map((p, i) =>
      i === volumes.length - 1 ? [p[0], 1e15] : p,
    );
    assert.deepEqual(volumeMean30d(withSpike), volumeMean30d(volumes));
  });

  it("reads 30 days of a longer series, not all of it", () => {
    const result = volumeMean30d(dailyVolumes(365, (i) => (i < 335 ? 0 : 60)));
    assert.deepEqual(result, { mean: 60, days: 30 });
  });

  it("returns a whole amount", () => {
    const result = volumeMean30d(dailyVolumes(30, (i) => (i === 0 ? 1 : 0)));
    assert.equal(result.mean, 0);
    assert.ok(Number.isInteger(volumeMean30d(volumes).mean));
  });

  it("keeps 30 samples when the newest point is a midnight", () => {
    const series = dailyVolumes(40).slice(0, -1); // no live point after it
    assert.equal(volumeMean30d(series).days, 30);
  });

  it("counts a timestamp seen twice as one day", () => {
    const series = dailyVolumes(30, () => 300);
    series.splice(5, 0, [series[5][0], 300]);
    series.reverse(); // and does not rely on the order CoinGecko sends
    assert.deepEqual(volumeMean30d(series), { mean: 300, days: 30 });
  });
});

describe("volumeMean30d — short series", () => {
  it("says how many days a short series covers", () => {
    assert.deepEqual(volumeMean30d(dailyVolumes(6, () => 600)), {
      mean: 600,
      days: 6,
    });
  });

  it("counts a gap as a missing day rather than widening the window", () => {
    const gapped = dailyVolumes(30).filter((_, i) => i !== 10 && i !== 11);
    assert.equal(volumeMean30d(gapped).days, 28);
  });

  it("drops samples that are not finite, non-negative numbers", () => {
    const series = dailyVolumes(5, () => 500);
    series[0] = [series[0][0], null];
    series[1] = [series[1][0], -1];
    series[2] = "not a pair";
    assert.deepEqual(volumeMean30d(series), { mean: 500, days: 2 });
  });

  it("returns null when nothing is left to average", () => {
    for (const input of [undefined, null, [], [[MIDNIGHT, 1]], [["x", "y"]]]) {
      assert.equal(volumeMean30d(input), null);
    }
  });

  it("returns null when every daily point is older than 30 days", () => {
    const stale = [[MIDNIGHT - 40 * DAY, 1], [MIDNIGHT, 2]];
    assert.equal(volumeMean30d(stale), null);
  });
});

describe("runAll — market.json carries the volume mean", () => {
  const COIN = {
    market_data: {
      market_cap: { usd: 1578083556466 },
      total_volume: { usd: 27529010209 },
      ath: { usd: 126080 },
    },
  };
  const GLOBAL = { data: { market_cap_percentage: { btc: 58.4 } } };

  let stored;
  let env;
  let respond;

  beforeEach(() => {
    stored = {};
    env = {
      BUCKET: {
        put: async (key, body) => {
          stored[key] = JSON.parse(body);
        },
      },
    };
    mock.method(console, "log", () => {});
    mock.method(console, "warn", () => {});
    mock.method(console, "error", () => {});
    mock.method(globalThis, "fetch", async (url) => {
      const body = respond(String(url));
      if (body instanceof Error) throw body;
      return { ok: true, status: 200, json: async () => body };
    });
  });

  afterEach(() => mock.restoreAll());

  function hourly(count) {
    const { timestamps, prices } = series(count);
    return { prices: timestamps.map((ts, i) => [ts, prices[i]]) };
  }

  it("publishes the mean of the 1Y volumes and fetches 1Y once", async () => {
    const capture = upstreamCapture("coingecko-market-chart-365.json");
    respond = (url) => {
      if (url.includes("/global")) return GLOBAL;
      if (url.includes("/market_chart")) {
        return new URL(url).searchParams.get("days") === "365"
          ? capture
          : hourly(2161);
      }
      return COIN;
    };

    await runAll(env);

    assert.deepEqual(
      stored["data/market.json"].volume30d,
      volumeMean30d(capture.total_volumes),
    );
    assert.equal(stored["data/market.json"].volume30d.days, 30);
    assert.equal(stored["data/history-1Y.json"].prices.length, 366);
    const yearCalls = globalThis.fetch.mock.calls.filter((c) =>
      String(c.arguments[0]).includes("days=365"),
    );
    assert.equal(yearCalls.length, 1);
  });

  it("writes market.json with a null mean when the 1Y request fails", async () => {
    respond = (url) => {
      if (url.includes("/global")) return GLOBAL;
      if (url.includes("days=365")) return new Error("connection reset");
      if (url.includes("/market_chart")) return hourly(2161);
      return COIN;
    };

    await runAll(env);

    assert.equal(stored["data/market.json"].volume30d, null);
    assert.equal(stored["data/market.json"].volume24h, 27529010209);
    assert.ok(!("data/history-1Y.json" in stored));
  });

  for (const body of [null, "not json", { total_volumes: "x" }]) {
    it(`writes market.json with a null mean for a 1Y body of ${JSON.stringify(body)}`, async () => {
      respond = (url) => {
        if (url.includes("/global")) return GLOBAL;
        if (url.includes("days=365")) return body;
        if (url.includes("/market_chart")) return hourly(2161);
        return COIN;
      };

      await runAll(env);

      assert.equal(stored["data/market.json"].volume30d, null);
    });
  }
});

// === Long-range history: the daily append (#44) ============================

const HOUR_MS = 3_600_000;
// Tuesday 2026-12-08 21:00 UTC; its ISO week began Monday 2026-12-07.
const NOW = new Date("2026-12-08T21:00:00Z");
const NOW_WEEK = isoWeekStart(NOW.getTime());
const SERIES_WEEK0 = isoWeekStart(Date.UTC(2010, 6, 19));

/**
 * A stored `history-ALL.json`: one Thursday point per week from the week
 * of 2010-07-19, ending with `last` (ms) in its own week, written at
 * `fetchedAt`.
 */
function storedAll({ last, fetchedAt }) {
  const timestamps = [];
  for (let week = SERIES_WEEK0; week < isoWeekStart(last); week += WEEK_MS) {
    timestamps.push(week + 3 * DAY);
  }
  timestamps.push(last);
  return {
    range: "ALL",
    currency: "usd",
    fetchedAt: new Date(fetchedAt).toISOString().replace(/\.\d{3}Z$/, "+00:00"),
    timestamps,
    prices: timestamps.map((_, i) => 1 + i),
  };
}

// mempool.space as measured: the newest hourly point not after the
// timestamp asked for, priced so a test can tell the points apart.
function hourlyUpstream() {
  const calls = [];
  const fetchPoint = async (sec) => {
    calls.push(sec);
    const time = Math.floor((sec * 1000) / HOUR_MS) * HOUR_MS;
    return { time, price: time / HOUR_MS };
  };
  return { calls, fetchPoint };
}

function fakeBucket(initial) {
  const objects = { ...initial };
  const puts = [];
  return {
    objects,
    puts,
    BUCKET: {
      get: async (key) =>
        key in objects ? { text: async () => objects[key] } : null,
      put: async (key, body, options) => {
        puts.push({ key, body: JSON.parse(body), options });
        objects[key] = body;
      },
    },
  };
}

const due = NOW.getTime() - APPEND_INTERVAL_MS - 15 * 60_000;

describe("weeksToClose", () => {
  it("asks for nothing while the latest point is in the stored last week", () => {
    assert.deepEqual(weeksToClose(NOW_WEEK + HOUR_MS, NOW.getTime()), {
      closeWeeks: [],
      missing: 0,
    });
  });

  it("closes the stored last week when a new week has begun", () => {
    const last = NOW_WEEK - DAY;
    assert.deepEqual(weeksToClose(last, NOW.getTime()), {
      closeWeeks: [NOW_WEEK - WEEK_MS],
      missing: 0,
    });
  });

  it("counts the empty weeks between the stored series and the latest point", () => {
    const { closeWeeks, missing } = weeksToClose(
      NOW_WEEK - 4 * WEEK_MS + DAY,
      NOW.getTime(),
    );
    assert.equal(missing, 3);
    assert.deepEqual(closeWeeks, [4, 3, 2, 1].map((k) => NOW_WEEK - k * WEEK_MS));
  });

  it("refuses a latest point older than the stored last week", () => {
    assert.throws(
      () => weeksToClose(NOW.getTime(), NOW_WEEK - DAY),
      /older than the stored series' last week/,
    );
  });
});

describe("appendWeeklyClose", () => {
  beforeEach(() => {
    mock.method(console, "log", () => {});
  });
  afterEach(() => mock.restoreAll());

  it("makes no call while the stored file is less than 24 h old", async () => {
    const file = storedAll({
      last: NOW_WEEK + HOUR_MS,
      fetchedAt: NOW.getTime() - APPEND_INTERVAL_MS + 60_000,
    });
    const r2 = fakeBucket({ [HISTORY_ALL_KEY]: JSON.stringify(file) });
    const upstream = hourlyUpstream();

    const label = await appendWeeklyClose(r2, {
      now: NOW,
      fetchPoint: upstream.fetchPoint,
    });

    assert.equal(label, null);
    assert.deepEqual(upstream.calls, []);
    assert.deepEqual(r2.puts, []);
  });

  it("replaces the last point when the latest one is in the same week", async () => {
    const file = storedAll({ last: NOW_WEEK + 20 * HOUR_MS, fetchedAt: due });
    const r2 = fakeBucket({ [HISTORY_ALL_KEY]: JSON.stringify(file) });
    const upstream = hourlyUpstream();

    await appendWeeklyClose(r2, { now: NOW, fetchPoint: upstream.fetchPoint });

    assert.deepEqual(upstream.calls, [NOW.getTime() / 1000]);
    assert.equal(r2.puts.length, 1);
    const { key, body, options } = r2.puts[0];
    assert.equal(key, "data/history-ALL.json");
    assert.equal(options.httpMetadata.contentType, "application/json");
    assert.equal(body.timestamps.length, file.timestamps.length);
    assert.deepEqual(body.timestamps.slice(0, -1), file.timestamps.slice(0, -1));
    assert.equal(body.timestamps.at(-1), NOW.getTime());
    assert.equal(body.prices.at(-1), NOW.getTime() / HOUR_MS);
    assert.equal(body.fetchedAt, "2026-12-08T21:00:00+00:00");
    assert.equal(body.range, "ALL");
    assert.equal(body.currency, "usd");
    assert.equal(validateHistory("ALL", body), null);
  });

  it("appends a point when the latest one is in a new week", async () => {
    // Stored on Saturday; the week has ended since.
    const saturday = NOW_WEEK - 2 * DAY + 20 * HOUR_MS;
    const file = storedAll({ last: saturday, fetchedAt: due });
    const r2 = fakeBucket({ [HISTORY_ALL_KEY]: JSON.stringify(file) });
    const upstream = hourlyUpstream();

    const label = await appendWeeklyClose(r2, {
      now: NOW,
      fetchPoint: upstream.fetchPoint,
    });

    // The latest point, then the last second of the week the file ended in.
    assert.deepEqual(upstream.calls, [
      NOW.getTime() / 1000,
      NOW_WEEK / 1000 - 1,
    ]);
    const { body } = r2.puts[0];
    assert.equal(body.timestamps.length, file.timestamps.length + 1);
    // The ended week now carries its own close: Sunday 23:00 UTC.
    assert.equal(
      new Date(body.timestamps.at(-2)).toISOString(),
      "2026-12-06T23:00:00.000Z",
    );
    assert.equal(body.timestamps.at(-1), NOW.getTime());
    assert.match(label, /1 added/);
  });

  it("fills three missing weeks", async () => {
    const file = storedAll({ last: NOW_WEEK - 4 * WEEK_MS + DAY, fetchedAt: due });
    const r2 = fakeBucket({ [HISTORY_ALL_KEY]: JSON.stringify(file) });
    const upstream = hourlyUpstream();

    await appendWeeklyClose(r2, { now: NOW, fetchPoint: upstream.fetchPoint });

    assert.equal(upstream.calls.length, 1 + 1 + 3);
    const { body } = r2.puts[0];
    assert.equal(body.timestamps.length, file.timestamps.length + 4);
    const weeks = body.timestamps.slice(-5).map(isoWeekStart);
    assert.deepEqual(weeks, [4, 3, 2, 1, 0].map((k) => NOW_WEEK - k * WEEK_MS));
    // Each filled week closes on its own Sunday 23:00.
    for (const ts of body.timestamps.slice(-5, -1)) {
      assert.equal(isoWeekStart(ts) + WEEK_MS - ts, HOUR_MS);
    }
    assert.equal(validateHistory("ALL", body), null);
  });

  it(`accepts ${MAX_MISSING_WEEKS} missing weeks`, async () => {
    const file = storedAll({
      last: NOW_WEEK - (MAX_MISSING_WEEKS + 1) * WEEK_MS + DAY,
      fetchedAt: due,
    });
    const r2 = fakeBucket({ [HISTORY_ALL_KEY]: JSON.stringify(file) });
    const upstream = hourlyUpstream();

    await appendWeeklyClose(r2, { now: NOW, fetchPoint: upstream.fetchPoint });

    assert.equal(r2.puts[0].body.timestamps.length, file.timestamps.length + 9);
  });

  it("writes nothing when nine weeks are missing", async () => {
    const file = storedAll({ last: NOW_WEEK - 10 * WEEK_MS + DAY, fetchedAt: due });
    const r2 = fakeBucket({ [HISTORY_ALL_KEY]: JSON.stringify(file) });
    const upstream = hourlyUpstream();

    await assert.rejects(
      appendWeeklyClose(r2, { now: NOW, fetchPoint: upstream.fetchPoint }),
      /9 weeks missing, at most 8 are filled; reseed/,
    );
    assert.deepEqual(upstream.calls, [NOW.getTime() / 1000]);
    assert.deepEqual(r2.puts, []);
  });

  it("writes nothing when the file is missing", async () => {
    const r2 = fakeBucket({});
    const upstream = hourlyUpstream();

    await assert.rejects(
      appendWeeklyClose(r2, { now: NOW, fetchPoint: upstream.fetchPoint }),
      /data\/history-ALL\.json is missing; reseed/,
    );
    assert.deepEqual(upstream.calls, []);
    assert.deepEqual(r2.puts, []);
  });

  for (const [name, text] of [
    ["is not JSON", "{\"range\":"],
    ["has no fetchedAt", JSON.stringify({ range: "ALL" })],
    [
      "is cut short at its old end",
      JSON.stringify(
        (() => {
          const f = storedAll({ last: NOW_WEEK - DAY, fetchedAt: due });
          f.timestamps = f.timestamps.slice(10);
          f.prices = f.prices.slice(10);
          return f;
        })(),
      ),
    ],
  ]) {
    it(`writes nothing when the stored file ${name}`, async () => {
      const r2 = fakeBucket({ [HISTORY_ALL_KEY]: text });
      const upstream = hourlyUpstream();

      await assert.rejects(
        appendWeeklyClose(r2, { now: NOW, fetchPoint: upstream.fetchPoint }),
        /history-ALL not written: .*reseed/,
      );
      assert.deepEqual(upstream.calls, []);
      assert.deepEqual(r2.puts, []);
    });
  }

  it("skips a week that is empty upstream", async () => {
    const file = storedAll({ last: NOW_WEEK - 3 * WEEK_MS + DAY, fetchedAt: due });
    const r2 = fakeBucket({ [HISTORY_ALL_KEY]: JSON.stringify(file) });
    const emptyWeek = NOW_WEEK - WEEK_MS;
    const upstream = hourlyUpstream();
    const fetchPoint = async (sec) => {
      // Asked for the last second of the empty week, the source answers
      // with the newest point before it — the week before's close.
      if (sec === (emptyWeek + WEEK_MS) / 1000 - 1) {
        return upstream.fetchPoint(emptyWeek / 1000 - 1);
      }
      return upstream.fetchPoint(sec);
    };

    await appendWeeklyClose(r2, { now: NOW, fetchPoint });

    const weeks = r2.puts[0].body.timestamps.slice(-3).map(isoWeekStart);
    assert.deepEqual(weeks, [
      NOW_WEEK - 3 * WEEK_MS,
      NOW_WEEK - 2 * WEEK_MS,
      NOW_WEEK,
    ]);
  });

  it("writes nothing when a close arrives from a later week", async () => {
    // The append rests on the endpoint answering with the newest point not
    // after the timestamp. A nearest-point answer would land in the next
    // week and leave the finished week with a stale close.
    const file = storedAll({ last: NOW_WEEK - 2 * DAY, fetchedAt: due });
    const r2 = fakeBucket({ [HISTORY_ALL_KEY]: JSON.stringify(file) });
    const upstream = hourlyUpstream();
    const fetchPoint = async (sec) =>
      upstream.fetchPoint(sec === NOW_WEEK / 1000 - 1 ? NOW_WEEK / 1000 : sec);

    await assert.rejects(
      appendWeeklyClose(r2, { now: NOW, fetchPoint }),
      /answered with 2026-12-07T00:00:00\.000Z, after it/,
    );
    assert.deepEqual(r2.puts, []);
  });

  it("writes nothing when an upstream request fails", async () => {
    const file = storedAll({ last: NOW_WEEK - 2 * WEEK_MS + DAY, fetchedAt: due });
    const r2 = fakeBucket({ [HISTORY_ALL_KEY]: JSON.stringify(file) });
    let calls = 0;
    const fetchPoint = async (sec) => {
      calls += 1;
      if (calls === 2) throw new Error("GET … failed: HTTP 503");
      return hourlyUpstream().fetchPoint(sec);
    };

    await assert.rejects(
      appendWeeklyClose(r2, { now: NOW, fetchPoint }),
      /HTTP 503/,
    );
    assert.deepEqual(r2.puts, []);
  });
});

describe("validateHistory — ALL", () => {
  it("accepts a weekly series that starts by 2010-08-01", () => {
    const file = storedAll({ last: NOW_WEEK, fetchedAt: due });
    assert.equal(file.timestamps.length, EXPECTED_POINTS.ALL);
    assert.equal(validateHistory("ALL", file), null);
  });

  it("requires half of the expected weeks", () => {
    assert.equal(minPoints("ALL"), 428);
  });

  it("accepts a first point on 2010-08-01 00:00 UTC and rejects one a millisecond later", () => {
    const file = storedAll({ last: NOW_WEEK, fetchedAt: due });
    // Drop the week of 2010-07-26, so the first point may move to the
    // Sunday that ends it.
    file.timestamps.splice(1, 1);
    file.prices.splice(1, 1);
    file.timestamps[0] = ALL_STARTS_BY;
    assert.equal(validateHistory("ALL", file), null);
    file.timestamps[0] = ALL_STARTS_BY + 1;
    assert.match(
      validateHistory("ALL", file),
      /^series starts 2010-08-01T00:00:00\.001Z, after 2010-08-01T00:00:00\.000Z$/,
    );
  });
});

describe("runAll — history-ALL", () => {
  afterEach(() => {
    mock.timers.reset();
    mock.restoreAll();
  });

  it("still throws when every CoinGecko task fails and history-ALL is not due", async () => {
    mock.timers.enable({ apis: ["Date"], now: NOW });
    mock.method(console, "log", () => {});
    mock.method(console, "warn", () => {});
    mock.method(console, "error", () => {});
    const file = storedAll({
      last: NOW_WEEK + HOUR_MS,
      fetchedAt: NOW.getTime() - HOUR_MS,
    });
    const r2 = fakeBucket({ [HISTORY_ALL_KEY]: JSON.stringify(file) });
    mock.method(globalThis, "fetch", async () => ({
      ok: false,
      status: 503,
      json: async () => ({}),
    }));

    await assert.rejects(runAll(r2), /All history\/market tasks failed/);
    assert.deepEqual(r2.puts, []);
    assert.ok(
      console.log.mock.calls.some((c) =>
        /successes=0 failures=6 skipped=1/.test(String(c.arguments[0])),
      ),
    );
  });

  // mempool.space's answer for the last second of 2026-12-06, captured
  // 2026-12-08, values untouched: the Sunday 23:00 UTC hourly point.
  const point = upstreamCapture("mempool-historical-price-point.json");
  // Monday 2026-12-07 00:30 UTC: the newest point is still last week's.
  const monday = new Date("2026-12-07T00:30:00Z");

  it("asks mempool.space for the latest point and stores it", async () => {
    mock.timers.enable({ apis: ["Date"], now: monday });
    mock.method(console, "log", () => {});
    mock.method(console, "warn", () => {});
    mock.method(console, "error", () => {});
    const saturday = Date.parse("2026-12-05T12:00:00Z");
    const file = storedAll({
      last: saturday,
      fetchedAt: saturday,
    });
    const r2 = fakeBucket({ [HISTORY_ALL_KEY]: JSON.stringify(file) });
    const urls = [];
    mock.method(globalThis, "fetch", async (url) => {
      urls.push(String(url));
      const body = String(url).includes("mempool.space") ? point : {};
      return { ok: true, status: 200, json: async () => body };
    });

    await runAll(r2);

    assert.deepEqual(
      urls.filter((u) => u.includes("mempool.space")),
      [
        "https://mempool.space/api/v1/historical-price?currency=USD" +
          `&timestamp=${monday.getTime() / 1000}`,
      ],
    );
    const written = r2.puts.find((p) => p.key === HISTORY_ALL_KEY).body;
    assert.equal(written.timestamps.length, file.timestamps.length);
    assert.equal(written.timestamps.at(-1), 1796598000000);
    assert.equal(written.prices.at(-1), 45771);
    assert.equal(written.fetchedAt, "2026-12-07T00:30:00+00:00");
    assert.equal(r2.puts.find((p) => p.key === HISTORY_ALL_KEY).options.httpMetadata.cacheControl,
      "public, max-age=3600");
  });
});
