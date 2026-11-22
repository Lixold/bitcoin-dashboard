// MIT License — Copyright (c) 2026 Lixold
//
// Unit tests for the fetch layer of run.js. Offline: `fetch` and the
// backoff are injected, so no request leaves the machine and no test
// waits out a real delay.

import { describe, it } from "node:test";
import { strict as assert } from "node:assert";

import { evaluatePayload } from "./checks.js";
import { PAYLOADS } from "./payloads.js";
import { fetchPayload } from "./run.js";

const NOW = new Date("2026-09-13T20:25:00Z");
const config = PAYLOADS.find((p) => p.key === "market");
const noSleep = async () => {};

function answering(...responses) {
  const calls = [];
  const fetchImpl = async (url) => {
    calls.push(url);
    const next = responses[Math.min(calls.length - 1, responses.length - 1)];
    if (next instanceof Error) throw next;
    return {
      ok: next.status >= 200 && next.status < 300,
      status: next.status,
      text: async () => next.body ?? "",
    };
  };
  return { fetchImpl, calls };
}

describe("fetchPayload", () => {
  it("carries the status of a refusal, and the judgement reads it as blocked", async () => {
    const { fetchImpl, calls } = answering({ status: 403, body: "<html>challenge</html>" });
    const fetched = await fetchPayload("data/market.json", { fetchImpl, sleepImpl: noSleep });
    assert.equal(fetched.ok, false);
    assert.equal(fetched.status, 403);
    assert.match(fetched.reason, /HTTP 403 from .*data\/market\.json \(3 attempts\)/);
    assert.equal(calls.length, 3);
    assert.equal(evaluatePayload(config, fetched, NOW)[0].mode, "blocked");
  });

  it("carries a 404, and the judgement keeps it unreachable", async () => {
    const { fetchImpl } = answering({ status: 404 });
    const fetched = await fetchPayload("data/market.json", { fetchImpl, sleepImpl: noSleep });
    assert.equal(fetched.status, 404);
    assert.equal(evaluatePayload(config, fetched, NOW)[0].mode, "unreachable");
  });

  it("keeps an unparseable 200 unreachable and does not ask twice", async () => {
    const { fetchImpl, calls } = answering({ status: 200, body: "not json" });
    const fetched = await fetchPayload("data/market.json", { fetchImpl, sleepImpl: noSleep });
    assert.equal(fetched.ok, false);
    assert.match(fetched.reason, /body is not JSON/);
    assert.equal(calls.length, 1);
    assert.equal(evaluatePayload(config, fetched, NOW)[0].mode, "unreachable");
  });

  it("reports the last answer, not an earlier one", async () => {
    // A refusal followed by two network errors got no answer in the end;
    // calling that blocked would blame the wrong thing.
    const { fetchImpl } = answering(
      { status: 403 },
      new TypeError("fetch failed"),
    );
    const fetched = await fetchPayload("data/market.json", { fetchImpl, sleepImpl: noSleep });
    assert.equal(fetched.status, undefined);
    assert.equal(evaluatePayload(config, fetched, NOW)[0].mode, "unreachable");
  });

  it("returns the parsed body once the CDN answers", async () => {
    const { fetchImpl } = answering({ status: 502 }, { status: 200, body: '{"a":1}' });
    const fetched = await fetchPayload("data/market.json", { fetchImpl, sleepImpl: noSleep });
    assert.deepEqual(fetched, { ok: true, json: { a: 1 } });
  });
});
