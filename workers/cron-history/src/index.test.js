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
  EXPECTED_POINTS,
  mapPriceSeries,
  minPoints,
  runAll,
  validateHistory,
  validateMarket,
} from "./index.js";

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
    assert.match(validateHistory("ALL", series(400)), /unknown range/);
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
