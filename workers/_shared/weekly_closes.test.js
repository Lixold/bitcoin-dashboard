// MIT License — Copyright (c) 2026 Lixold
//
// Unit tests for the weekly-close bucketing of the long-range history (#44).

import { describe, it } from "node:test";
import { strict as assert } from "node:assert";

import {
  isoWeekStart,
  mempoolPoints,
  WEEK_MS,
  weeklyCloses,
} from "./weekly_closes.js";

const HOUR = 3_600_000;
const DAY = 24 * HOUR;
const at = (iso) => Date.parse(iso);
const iso = (ms) => new Date(ms).toISOString();

describe("isoWeekStart", () => {
  it("puts Sunday 23:59 UTC in the week that started the Monday before", () => {
    // 2026-11-29 is a Sunday.
    assert.equal(
      iso(isoWeekStart(at("2026-11-29T23:59:59.999Z"))),
      "2026-11-23T00:00:00.000Z",
    );
  });

  it("starts a new week at Monday 00:00 UTC", () => {
    assert.equal(
      iso(isoWeekStart(at("2026-11-30T00:00:00.000Z"))),
      "2026-11-30T00:00:00.000Z",
    );
  });

  it("is a Monday for every day of a week", () => {
    for (let d = 0; d < 7; d++) {
      const ms = at("2026-11-30T12:00:00Z") + d * DAY;
      assert.equal(iso(isoWeekStart(ms)), "2026-11-30T00:00:00.000Z");
    }
  });

  it("holds for 2010, where the series begins", () => {
    // The series starts on Monday 2010-07-19; the Sunday before it closes
    // the week of 2010-07-12.
    assert.equal(
      iso(isoWeekStart(at("2010-07-19T00:00:00Z"))),
      "2010-07-19T00:00:00.000Z",
    );
    assert.equal(
      iso(isoWeekStart(at("2010-07-18T23:59:59Z"))),
      "2010-07-12T00:00:00.000Z",
    );
  });

  it("holds before the epoch", () => {
    // 1969-12-31 was a Wednesday; its week began Monday 1969-12-29.
    assert.equal(
      iso(isoWeekStart(at("1969-12-31T12:00:00Z"))),
      "1969-12-29T00:00:00.000Z",
    );
  });
});

describe("weeklyCloses — ISO-week boundaries", () => {
  it("splits Sunday 23:59 and Monday 00:00 UTC into two weeks", () => {
    const sunday = at("2026-11-29T23:59:00Z");
    const monday = at("2026-11-30T00:00:00Z");
    const result = weeklyCloses([
      { time: sunday, price: 1 },
      { time: monday, price: 2 },
    ]);
    assert.deepEqual(result, { timestamps: [sunday, monday], prices: [1, 2] });
  });

  it("keeps the Sunday point as the close of its week", () => {
    const thursday = at("2026-11-26T00:00:00Z");
    const sunday = at("2026-11-29T23:00:00Z");
    const monday = at("2026-11-30T00:00:00Z");
    const result = weeklyCloses([
      { time: thursday, price: 1 },
      { time: sunday, price: 2 },
      { time: monday, price: 3 },
    ]);
    assert.deepEqual(result.timestamps, [sunday, monday]);
    assert.deepEqual(result.prices, [2, 3]);
  });
});

describe("weeklyCloses — several points in one week", () => {
  it("keeps the last point with its own timestamp", () => {
    const base = at("2026-11-23T00:00:00Z");
    const points = Array.from({ length: 168 }, (_, i) => ({
      time: base + i * HOUR,
      price: 100 + i,
    }));
    const result = weeklyCloses(points);
    assert.deepEqual(result.timestamps, [base + 167 * HOUR]);
    assert.deepEqual(result.prices, [267]);
    assert.equal(iso(result.timestamps[0]), "2026-11-29T23:00:00.000Z");
  });

  it("does not rely on the order of the input", () => {
    const base = at("2026-11-23T00:00:00Z");
    const points = [
      { time: base + 3 * DAY, price: 4 },
      { time: base + 8 * DAY, price: 9 },
      { time: base, price: 1 },
      { time: base + 7 * DAY, price: 8 },
    ];
    assert.deepEqual(weeklyCloses(points), {
      timestamps: [base + 3 * DAY, base + 8 * DAY],
      prices: [4, 9],
    });
  });

  it("keeps the later of two points at the same instant", () => {
    const t = at("2026-11-25T00:00:00Z");
    assert.deepEqual(
      weeklyCloses([
        { time: t, price: 1 },
        { time: t, price: 2 },
      ]),
      { timestamps: [t], prices: [2] },
    );
  });
});

describe("weeklyCloses — an empty week", () => {
  it("skips it rather than inventing a close", () => {
    const first = at("2015-06-04T00:00:00Z"); // Thursday
    const third = at("2015-06-18T00:00:00Z"); // Thursday two weeks on
    const result = weeklyCloses([
      { time: first, price: 225 },
      { time: third, price: 249 },
    ]);
    assert.deepEqual(result, { timestamps: [first, third], prices: [225, 249] });
    assert.equal(result.timestamps[1] - result.timestamps[0], 2 * WEEK_MS);
  });
});

describe("weeklyCloses — mixed weekly and hourly input", () => {
  it("gives one point per week across the change of granularity", () => {
    // Weekly Thursday points, then a week of hourly points, the way the
    // source changes over between 2021 and 2023.
    const weekly = [
      at("2022-05-05T00:00:00Z"),
      at("2022-05-12T00:00:00Z"),
      at("2022-05-19T00:00:00Z"),
    ].map((time, i) => ({ time, price: 10 + i }));
    const mondayHourly = at("2022-05-23T00:00:00Z");
    const hourly = Array.from({ length: 24 * 9 }, (_, i) => ({
      time: mondayHourly + i * HOUR,
      price: 100 + i,
    }));

    const result = weeklyCloses([...hourly, ...weekly].reverse());

    assert.deepEqual(result.timestamps.map(iso), [
      "2022-05-05T00:00:00.000Z",
      "2022-05-12T00:00:00.000Z",
      "2022-05-19T00:00:00.000Z",
      "2022-05-29T23:00:00.000Z",
      "2022-05-31T23:00:00.000Z",
    ]);
    assert.deepEqual(result.prices, [10, 11, 12, 100 + 167, 100 + 24 * 9 - 1]);
  });

  it("returns a strictly increasing series", () => {
    const base = at("2021-01-01T00:00:00Z");
    const points = Array.from({ length: 2000 }, (_, i) => ({
      time: base + i * 7 * HOUR,
      price: i + 1,
    }));
    const { timestamps } = weeklyCloses(points);
    for (let i = 1; i < timestamps.length; i++) {
      assert.ok(timestamps[i] > timestamps[i - 1]);
      assert.notEqual(isoWeekStart(timestamps[i]), isoWeekStart(timestamps[i - 1]));
    }
  });
});

describe("weeklyCloses — unusable input", () => {
  it("ignores points that are not a finite time and price", () => {
    const t = at("2026-11-25T00:00:00Z");
    const result = weeklyCloses([
      { time: t, price: 5 },
      { time: t + HOUR, price: Number.NaN },
      { time: "x", price: 6 },
      null,
      { time: t + 2 * HOUR },
    ]);
    assert.deepEqual(result, { timestamps: [t], prices: [5] });
  });

  it("returns empty arrays for no input", () => {
    for (const input of [undefined, null, [], "prices"]) {
      assert.deepEqual(weeklyCloses(input), { timestamps: [], prices: [] });
    }
  });
});

describe("mempoolPoints", () => {
  it("converts seconds to milliseconds and USD to price", () => {
    assert.deepEqual(
      mempoolPoints([
        { time: 1796763600, USD: 47461 },
        { time: 1279497600, USD: 0.08584 },
      ]),
      [
        { time: 1796763600000, price: 47461 },
        { time: 1279497600000, price: 0.08584 },
      ],
    );
  });

  it("drops entries without a positive, finite USD price or a numeric time", () => {
    assert.deepEqual(
      mempoolPoints([
        { time: 1, USD: 0 },
        { time: 2, USD: -1 },
        { time: 3, USD: null },
        { time: 4, USD: "5" },
        { time: "6", USD: 6 },
        { time: 7 },
        null,
        { time: 8, USD: 8 },
      ]),
      [{ time: 8000, price: 8 }],
    );
  });

  it("returns an empty list for a body without prices", () => {
    for (const input of [undefined, null, {}, "prices"]) {
      assert.deepEqual(mempoolPoints(input), []);
    }
  });
});
