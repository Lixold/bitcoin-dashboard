// MIT License — Copyright (c) 2026 Lixold
//
// Tests for the history-ALL seed (#44), against the full mempool.space
// history captured 2026-12-08.

import { describe, it } from "node:test";
import { strict as assert } from "node:assert";
import { readFileSync } from "node:fs";
import { gunzipSync } from "node:zlib";

import { isoWeekStart } from "../../workers/_shared/weekly_closes.js";
import {
  ALL_STARTS_BY,
  validateHistory,
} from "../../workers/cron-history/src/index.js";
import { buildHistoryAll, MEMPOOL_HISTORY_URL, seed } from "./seed.js";

// `GET https://mempool.space/api/v1/historical-price?currency=USD`, fetched
// 2026-12-08 at 21:03 UTC, values untouched. Kept gzipped: the body is
// 1.1 MB, the archive 0.2 MB.
const capture = () =>
  JSON.parse(
    gunzipSync(
      readFileSync(
        new URL("./fixtures/mempool-historical-price-usd.json.gz", import.meta.url),
      ),
    ).toString("utf8"),
  );

const NOW = new Date("2026-12-08T21:05:00Z");
const iso = (ms) => new Date(ms).toISOString();

describe("buildHistoryAll — the captured history", () => {
  const body = capture();
  const payload = buildHistoryAll(body, NOW);

  it("is the capture as measured in the issue", () => {
    assert.equal(body.prices.length, 35606);
    assert.equal(iso(body.prices.at(-1).time * 1000), "2010-07-19T00:00:00.000Z");
  });

  it("has the shape of the other history files", () => {
    assert.deepEqual(Object.keys(payload), [
      "range",
      "currency",
      "fetchedAt",
      "timestamps",
      "prices",
    ]);
    assert.equal(payload.range, "ALL");
    assert.equal(payload.currency, "usd");
    assert.equal(payload.fetchedAt, "2026-12-08T21:05:00+00:00");
  });

  it("passes the Worker's write guard", () => {
    assert.equal(validateHistory("ALL", payload), null);
  });

  it("carries one close per ISO week, 856 of them", () => {
    assert.equal(payload.timestamps.length, 856);
    assert.equal(payload.prices.length, 856);
    const weeks = payload.timestamps.map(isoWeekStart);
    assert.equal(new Set(weeks).size, weeks.length);
  });

  it("starts in July 2010 and ends at the newest point", () => {
    assert.equal(iso(payload.timestamps[0]), "2010-07-19T00:00:00.000Z");
    assert.ok(payload.timestamps[0] <= ALL_STARTS_BY);
    assert.equal(payload.timestamps.at(-1), body.prices[0].time * 1000);
    assert.equal(payload.prices.at(-1), body.prices[0].USD);
  });

  it("takes each week's last point, with that point's own timestamp and price", () => {
    const lastInWeek = new Map();
    for (const { time, USD } of body.prices) {
      const ms = time * 1000;
      const week = isoWeekStart(ms);
      const held = lastInWeek.get(week);
      if (!held || held.time < ms) lastInWeek.set(week, { time: ms, price: USD });
    }
    assert.equal(lastInWeek.size, payload.timestamps.length);
    payload.timestamps.forEach((ts, i) => {
      const expected = lastInWeek.get(isoWeekStart(ts));
      assert.deepEqual({ time: ts, price: payload.prices[i] }, expected);
    });
  });

  it("is about 20 KB", () => {
    const bytes = Buffer.byteLength(JSON.stringify(payload));
    assert.ok(bytes > 15_000 && bytes < 25_000, `${bytes} bytes`);
  });
});

describe("buildHistoryAll — a body that must not become a seed", () => {
  it("refuses a body cut short at its old end", () => {
    const body = capture();
    // Newest first: a truncated body loses the oldest points.
    body.prices = body.prices.slice(0, body.prices.length - 200);
    assert.throws(() => buildHistoryAll(body, NOW), /series starts .* after 2010-08-01/);
  });

  it("refuses a body with only the hourly years", () => {
    const body = capture();
    body.prices = body.prices.slice(0, 20_000);
    assert.throws(() => buildHistoryAll(body, NOW), /history-ALL not built/);
  });

  for (const body of [{}, { prices: [] }, null, { prices: "x" }]) {
    it(`refuses ${JSON.stringify(body)}`, () => {
      assert.throws(() => buildHistoryAll(body, NOW), /history-ALL not built: 0 points/);
    });
  }
});

describe("seed", () => {
  it("fetches the full history once and writes the payload as JSON", async () => {
    const fetched = [];
    const written = [];
    const payload = await seed({
      out: "/tmp/history-ALL.json",
      now: NOW,
      fetchJson: async (url) => {
        fetched.push(url);
        return capture();
      },
      write: (path, text) => written.push({ path, text }),
    });

    assert.deepEqual(fetched, [MEMPOOL_HISTORY_URL]);
    assert.equal(
      MEMPOOL_HISTORY_URL,
      "https://mempool.space/api/v1/historical-price?currency=USD",
    );
    assert.equal(written.length, 1);
    assert.equal(written[0].path, "/tmp/history-ALL.json");
    assert.deepEqual(JSON.parse(written[0].text), payload);
  });

  it("writes nothing when the body is refused", async () => {
    const written = [];
    await assert.rejects(
      seed({
        out: "/tmp/history-ALL.json",
        now: NOW,
        fetchJson: async () => ({ prices: [] }),
        write: (path, text) => written.push({ path, text }),
      }),
      /history-ALL not built/,
    );
    assert.deepEqual(written, []);
  });

  it("writes nothing when the request fails", async () => {
    const written = [];
    await assert.rejects(
      seed({
        out: "/tmp/history-ALL.json",
        now: NOW,
        fetchJson: async () => {
          throw new Error("GET … timed out after 60000 ms");
        },
        write: (path, text) => written.push({ path, text }),
      }),
      /timed out/,
    );
    assert.deepEqual(written, []);
  });
});
