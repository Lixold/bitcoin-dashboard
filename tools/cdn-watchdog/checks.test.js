// MIT License — Copyright (c) 2026 Lixold
//
// Unit tests for the watchdog's judgement. Offline by construction: every
// case is either a hand-built payload or the committed capture from
// 2026-09-13, and `now` is always passed in rather than read, so nothing
// here drifts with the day the suite runs on.

import { describe, it } from "node:test";
import { strict as assert } from "node:assert";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import {
  BLOCKED_STATUSES,
  ageMs,
  allPresent,
  at,
  checkFreshness,
  currencyMatrix,
  evaluateAll,
  evaluatePayload,
  fieldTypes,
  humanAge,
  jsonType,
  minItems,
  sameLength,
  selfCount,
  timeAxis,
} from "./checks.js";
import {
  DAILY_MAX_AGE,
  DAY,
  FAST_MAX_AGE,
  FX_FIELDS,
  FX_SOURCE_MAX_AGE,
  HISTORY_FIELDS,
  HOUR,
  MARKET_FIELDS,
  MINUTE,
  NETWORK_HEALTH_FIELDS,
  NEWS_FIELDS,
  PAYLOADS,
  ALL_MAX_AGE,
  ALL_MIN_POINTS,
  ALL_NEWEST_MAX_AGE,
  ALL_STARTS_BY,
  SERIES_FUTURE_SLACK,
  SERIES_NEWEST_MAX_AGE,
  SERIES_OLDEST_SLACK,
} from "./payloads.js";

const FIXTURES = join(
  dirname(fileURLToPath(import.meta.url)),
  "fixtures",
  "cdn-2026-09-13",
);

const capture = (key) =>
  JSON.parse(readFileSync(join(FIXTURES, `${key}.json`), "utf8"));

/**
 * `market.json` as served after #93 deployed: the first capture with
 * `volume30d`, which the 2026-09-13 set predates.
 */
const marketAfterVolumeMean = () =>
  JSON.parse(
    readFileSync(
      join(dirname(FIXTURES), "cdn-2026-11-23", "market.json"),
      "utf8",
    ),
  );

/** Ten minutes after the capture's own `fetchedAt`. */
const CAPTURE_NOW = new Date("2026-09-13T20:25:00Z");

describe("at", () => {
  it("walks a nested path", () => {
    assert.equal(at({ _meta: { fetchedAt: "x" } }, ["_meta", "fetchedAt"]), "x");
  });

  it("returns undefined rather than throwing when a hop is missing", () => {
    assert.equal(at({}, ["_meta", "fetchedAt"]), undefined);
    assert.equal(at({ _meta: null }, ["_meta", "fetchedAt"]), undefined);
    assert.equal(at({ _meta: 7 }, ["_meta", "fetchedAt"]), undefined);
  });
});

describe("ageMs", () => {
  const now = new Date("2026-09-13T12:00:00Z");

  it("measures an ISO timestamp", () => {
    assert.equal(ageMs("2026-09-13T11:00:00+00:00", now), HOUR);
  });

  it("reads a date-only value as midnight UTC of that day", () => {
    // The anchor FX_SOURCE_MAX_AGE is calibrated against.
    assert.equal(ageMs("2026-09-13", now), 12 * HOUR);
  });

  it("returns null, never NaN, for a value that is not a timestamp", () => {
    // The whole point: NaN > threshold is false, so a NaN age would wave
    // a broken payload through as healthy.
    for (const bad of [undefined, null, 17, {}, "", "not a date"]) {
      assert.equal(ageMs(bad, now), null, `for ${JSON.stringify(bad)}`);
    }
  });
});

describe("checkFreshness", () => {
  const now = new Date("2026-09-13T20:25:00Z");

  it("reads a top-level fetchedAt", () => {
    const rule = [{ at: ["fetchedAt"], maxAge: FAST_MAX_AGE, watches: "producer" }];
    assert.deepEqual(
      checkFreshness({ fetchedAt: "2026-09-13T20:15:00+00:00" }, rule, now),
      [],
    );
  });

  it("reads a _meta.fetchedAt", () => {
    const rule = [
      { at: ["_meta", "fetchedAt"], maxAge: FAST_MAX_AGE, watches: "producer" },
    ];
    assert.deepEqual(
      checkFreshness(
        { _meta: { fetchedAt: "2026-09-13T20:15:00+00:00" } },
        rule,
        now,
      ),
      [],
    );
  });

  it("does not look for the other shape's timestamp", () => {
    // A payload carrying only _meta.fetchedAt, checked with a rule that
    // points at the top level, must be reported — not silently accepted
    // because some heuristic found the other one.
    const rule = [{ at: ["fetchedAt"], maxAge: FAST_MAX_AGE, watches: "producer" }];
    const findings = checkFreshness(
      { _meta: { fetchedAt: "2026-09-13T20:15:00+00:00" } },
      rule,
      now,
    );
    assert.equal(findings.length, 1);
    assert.equal(findings[0].mode, "stale");
    assert.match(findings[0].detail, /fetchedAt is missing/);
  });

  it("is quiet exactly at the threshold and speaks one millisecond past it", () => {
    const rule = [{ at: ["fetchedAt"], maxAge: FAST_MAX_AGE, watches: "producer" }];
    const exactly = new Date(now.getTime() - FAST_MAX_AGE).toISOString();
    const justOver = new Date(now.getTime() - FAST_MAX_AGE - 1).toISOString();
    assert.deepEqual(checkFreshness({ fetchedAt: exactly }, rule, now), []);
    assert.equal(checkFreshness({ fetchedAt: justOver }, rule, now).length, 1);
  });

  it("names which of the two questions a rule answers", () => {
    const rules = [
      { at: ["_meta", "fetchedAt"], maxAge: DAILY_MAX_AGE, watches: "producer" },
      { at: ["_meta", "date"], maxAge: FX_SOURCE_MAX_AGE, watches: "source" },
    ];
    const findings = checkFreshness(
      { _meta: { fetchedAt: "2026-09-01T16:15:00+00:00", date: "2026-09-01" } },
      rules,
      now,
    );
    assert.equal(findings.length, 2);
    assert.match(findings[0].detail, /for the producer/);
    assert.match(findings[1].detail, /for the source/);
  });
});

describe("the fx source threshold", () => {
  const rule = [
    { at: ["_meta", "date"], maxAge: FX_SOURCE_MAX_AGE, watches: "source" },
  ];
  const check = (date, nowIso) =>
    checkFreshness({ _meta: { date } }, rule, new Date(nowIso));

  // Every row is a gap the ECB takes on purpose. A watchdog that fires on
  // any of them gets muted, and then it protects nothing.
  it("survives an ordinary weekend", () => {
    // Published Fri 11.09., still the newest value at Mon 16:14 UTC.
    assert.deepEqual(check("2026-09-11", "2026-09-14T16:14:00Z"), []);
  });

  it("survives a weekend followed by a TARGET holiday", () => {
    // Same Friday, next publication only on Tuesday — 112 h.
    assert.deepEqual(check("2026-09-11", "2026-09-15T16:14:00Z"), []);
  });

  it("survives Easter, the longest closure in the calendar", () => {
    // Good Friday 26.03.2027, Easter Monday 29.03.2027: published Thu
    // 25.03., next value Tue 30.03. — 136 h, the worst legitimate gap.
    assert.deepEqual(check("2027-03-25", "2027-03-30T16:14:00Z"), []);
  });

  it("reports a source that has genuinely stopped", () => {
    const findings = check("2026-09-11", "2026-09-18T00:00:00Z");
    assert.equal(findings.length, 1);
    assert.equal(findings[0].mode, "stale");
  });

  it("holds the boundary at six days", () => {
    const base = new Date("2026-09-11T00:00:00Z").getTime();
    assert.deepEqual(
      check("2026-09-11", new Date(base + FX_SOURCE_MAX_AGE).toISOString()),
      [],
    );
    assert.equal(
      check("2026-09-11", new Date(base + FX_SOURCE_MAX_AGE + 1).toISOString())
        .length,
      1,
    );
  });
});

describe("minItems", () => {
  const check = minItems(["news"], 2);

  it("passes on the floor and above it", () => {
    assert.equal(check({ news: [1, 2] }), null);
    assert.equal(check({ news: [1, 2, 3] }), null);
  });

  it("reports below the floor, and says both numbers", () => {
    const finding = check({ news: [1] });
    assert.equal(finding.mode, "thin");
    assert.match(finding.detail, /carries 1, floor is 2/);
  });

  it("reports an empty list", () => {
    assert.equal(check({ news: [] }).mode, "thin");
  });

  it("reports a value that is not a list at all", () => {
    assert.match(check({ news: null }).detail, /not an array/);
    assert.match(check({}).detail, /not an array/);
  });
});

describe("sameLength", () => {
  const check = sameLength(["timestamps"], ["prices"]);

  it("passes when both arrays match", () => {
    assert.equal(check({ timestamps: [1, 2], prices: [3, 4] }), null);
  });

  it("catches the off-by-one a floor would wave through", () => {
    const finding = check({ timestamps: [1, 2, 3], prices: [1, 2] });
    assert.equal(finding.mode, "thin");
    assert.match(finding.detail, /has 3 entries.*has 2/);
  });
});

describe("allPresent", () => {
  const check = allPresent([["marketCap"], ["ath"], ["fullNodes", "count"]]);

  it("passes when every path holds a value", () => {
    assert.equal(check({ marketCap: 1, ath: 2, fullNodes: { count: 3 } }), null);
  });

  it("passes on zero, which is a value", () => {
    assert.equal(check({ marketCap: 0, ath: 0, fullNodes: { count: 0 } }), null);
  });

  it("names every null and missing path at once", () => {
    const finding = check({ marketCap: null, ath: 2, fullNodes: {} });
    assert.equal(finding.mode, "thin");
    assert.match(finding.detail, /marketCap/);
    assert.match(finding.detail, /fullNodes\.count/);
    assert.doesNotMatch(finding.detail, /ath/);
  });
});

describe("selfCount", () => {
  const check = selfCount(["news"], ["_meta", "itemCount"]);

  it("passes when head and body agree", () => {
    assert.equal(check({ news: [1, 2], _meta: { itemCount: 2 } }), null);
  });

  it("reports a producer that wrote two different answers", () => {
    const finding = check({ news: [1, 2], _meta: { itemCount: 7 } });
    assert.equal(finding.mode, "thin");
    assert.match(finding.detail, /says 7.*carries 2/);
  });

  it("stays quiet when the payload makes no claim to check", () => {
    // An absent self-report is not a disagreement between header and
    // body; whether the header must be there is a contract question.
    assert.equal(check({ news: [1, 2], _meta: {} }), null);
  });
});

describe("currencyMatrix", () => {
  const check = currencyMatrix(2);
  const square = {
    _meta: { currencies: ["EUR", "USD"] },
    EUR: { EUR: 1, USD: 1.1 },
    USD: { EUR: 0.9, USD: 1 },
  };

  it("passes a complete square matrix", () => {
    assert.equal(check(square), null);
  });

  it("reports too few currencies", () => {
    const finding = check({ _meta: { currencies: ["EUR"] }, EUR: { EUR: 1 } });
    assert.match(finding.detail, /lists 1, floor is 2/);
  });

  it("reports a row the header announced but the body does not carry", () => {
    const { USD, ...missingRow } = square;
    assert.match(check(missingRow).detail, /announced but absent: \[USD\]/);
  });

  it("reports a short row", () => {
    const finding = check({ ...square, USD: { USD: 1 } });
    assert.match(finding.detail, /row USD has 1 rates, expected 2/);
  });

  it("reports a self-rate that is not 1", () => {
    const finding = check({ ...square, USD: { EUR: 0.9, USD: 1.02 } });
    assert.match(finding.detail, /USD\/USD is 1.02/);
  });
});

describe("jsonType", () => {
  it("names the six JSON types and a missing value", () => {
    assert.equal(jsonType(1.5), "number");
    assert.equal(jsonType("x"), "string");
    assert.equal(jsonType(false), "boolean");
    assert.equal(jsonType([]), "array");
    assert.equal(jsonType({}), "object");
    assert.equal(jsonType(null), "null");
    assert.equal(jsonType(undefined), "missing");
  });
});

describe("fieldTypes", () => {
  const check = fieldTypes([
    { at: ["ath"], type: "number", nullable: true },
    { at: ["name"], type: "string" },
    { at: ["prices"], type: "array", items: { type: "number" } },
    { at: ["row"], type: "object", values: { type: "number" } },
    {
      at: ["pools"],
      type: "array",
      items: { type: "object", fields: [{ at: ["share"], type: "number" }] },
    },
  ]);
  const good = {
    ath: 126080,
    name: "x",
    prices: [1, 2.5],
    row: { USD: 1, EUR: 0.86 },
    pools: [{ share: 5 }, { share: 2.5 }],
  };

  it("passes a payload of the expected types", () => {
    assert.equal(check(good), null);
  });

  it("allows null and missing only where the spec says nullable", () => {
    assert.equal(check({ ...good, ath: null }), null);
    const { ath, ...withoutAth } = good;
    assert.equal(check(withoutAth), null);

    const finding = check({ ...good, name: null });
    assert.equal(finding.mode, "malformed");
    assert.match(finding.detail, /name: expected string, got null/);
    const { name, ...withoutName } = good;
    assert.match(check(withoutName).detail, /name: expected string, got missing/);
  });

  it("reports a string where a number belongs", () => {
    const finding = check({ ...good, ath: "126080" });
    assert.equal(finding.mode, "malformed");
    assert.equal(finding.checkId, "types");
    assert.match(finding.detail, /ath: expected number, got string/);
  });

  it("reports an object where a list belongs", () => {
    const finding = check({ ...good, prices: { 0: 1 } });
    assert.match(finding.detail, /prices: expected array, got object/);
  });

  it("folds every bad element of one array into one error with a count", () => {
    const finding = check({ ...good, prices: [1, "2", "3", 4] });
    assert.match(finding.detail, /prices\[1\]: expected number, got string \(2 of 4 in prices\)/);
    assert.doesNotMatch(finding.detail, /prices\[2\]/);
  });

  it("checks every value of an object and named fields of each element", () => {
    assert.match(
      check({ ...good, row: { USD: 1, EUR: null } }).detail,
      /row\.EUR: expected number, got null/,
    );
    assert.match(
      check({ ...good, pools: [{ share: 5 }, { share: "2.5" }] }).detail,
      /pools\[1\]\.share: expected number, got string/,
    );
  });

  it("names every broken field in one finding", () => {
    const finding = check({ ...good, ath: "1", name: 2 });
    assert.match(finding.detail, /ath: .*; name: /);
  });
});

describe("timeAxis", () => {
  const now = new Date("2026-09-13T20:25:00Z");
  const t = now.getTime();
  const fetchedAt = new Date(t - 10 * MINUTE).toISOString();
  const f = Date.parse(fetchedAt);
  const check = timeAxis(["timestamps"], {
    range: DAY,
    anchor: ["fetchedAt"],
    newestMaxAge: SERIES_NEWEST_MAX_AGE,
    oldestSlack: SERIES_OLDEST_SLACK,
    futureSlack: SERIES_FUTURE_SLACK,
  });
  const series = (...points) => ({ fetchedAt, timestamps: points });

  it("passes a strictly ascending series inside the window", () => {
    assert.equal(check(series(f - DAY, f - HOUR, f - 2 * MINUTE), now), null);
  });

  it("reports a repeated timestamp, not only a step backwards", () => {
    const repeated = check(series(f - 2 * HOUR, f - MINUTE, f - MINUTE), now);
    assert.equal(repeated.mode, "malformed");
    assert.equal(repeated.checkId, "order:timestamps:ascending");
    assert.match(repeated.detail, /not strictly ascending: \[1\].*\[2\]/);

    const backwards = check(series(f - HOUR, f - 2 * HOUR, f - MINUTE), now);
    assert.equal(backwards.checkId, "order:timestamps:ascending");
  });

  it("reports a series that ends in the future, past the clock skew", () => {
    assert.equal(check(series(f - HOUR, t + SERIES_FUTURE_SLACK), now), null);
    const finding = check(series(f - HOUR, t + SERIES_FUTURE_SLACK + 1), now);
    assert.equal(finding.checkId, "order:timestamps:future");
    assert.match(finding.detail, /in the future/);
  });

  it("reports a series whose newest point has stopped moving", () => {
    assert.equal(check(series(f - DAY, f - SERIES_NEWEST_MAX_AGE), now), null);
    const finding = check(series(f - DAY, f - SERIES_NEWEST_MAX_AGE - 1), now);
    assert.equal(finding.checkId, "order:timestamps:newest");
    assert.match(finding.detail, /before fetchedAt.*over the 15 min/);
  });

  it("reports a series that reaches further back than its range", () => {
    const floor = f - DAY - SERIES_OLDEST_SLACK;
    assert.equal(check(series(floor, f - MINUTE), now), null);
    const finding = check(series(floor - 1, f - MINUTE), now);
    assert.equal(finding.checkId, "order:timestamps:oldest");
    assert.match(finding.detail, /further back than the 24\.0 h the file claims/);
  });

  it("measures the two age bounds against fetchedAt, not against now", () => {
    // A Worker that stopped two days ago: its series is old against
    // `now`, and consistent with its own fetchedAt. Freshness reports
    // that; this check must not report it a second time as malformed.
    const old = new Date(t - 2 * DAY).toISOString();
    const o = Date.parse(old);
    assert.equal(
      check({ fetchedAt: old, timestamps: [o - DAY, o - 2 * MINUTE] }, now),
      null,
    );
  });

  it("skips the age bounds when fetchedAt is unusable, but not the order", () => {
    assert.equal(check({ timestamps: [t - 30 * DAY, t - 20 * DAY] }, now), null);
    assert.equal(
      check({ fetchedAt: "nope", timestamps: [t - HOUR, t - 2 * HOUR] }, now)
        .checkId,
      "order:timestamps:ascending",
    );
  });

  it("leaves non-numbers and absent arrays to the other checks", () => {
    assert.equal(check(series(f - HOUR, "later"), now), null);
    assert.equal(check(series(), now), null);
    assert.equal(check({ fetchedAt }, now), null);
  });
});

describe("evaluatePayload", () => {
  const config = PAYLOADS.find((p) => p.key === "market");

  it("reports a file that did not arrive, and checks nothing else", () => {
    const findings = evaluatePayload(
      config,
      { ok: false, reason: "HTTP 404" },
      CAPTURE_NOW,
    );
    assert.equal(findings.length, 1);
    assert.equal(findings[0].mode, "unreachable");
    assert.equal(findings[0].detail, "HTTP 404");
  });

  for (const status of [401, 403, 429]) {
    it(`reports a ${status} as blocked, not as unreachable`, () => {
      const findings = evaluatePayload(
        config,
        { ok: false, status, reason: `HTTP ${status}` },
        CAPTURE_NOW,
      );
      assert.deepEqual(
        findings.map((f) => f.mode),
        ["blocked"],
      );
      assert.equal(findings[0].detail, `HTTP ${status}`);
    });
  }

  it("keeps a 404 and a 5xx as unreachable", () => {
    for (const status of [404, 500, 502]) {
      const [finding] = evaluatePayload(
        config,
        { ok: false, status, reason: `HTTP ${status}` },
        CAPTURE_NOW,
      );
      assert.equal(finding.mode, "unreachable", String(status));
    }
  });

  it("keeps a body that is not JSON as unreachable, though it came with a 200", () => {
    const [finding] = evaluatePayload(
      config,
      { ok: false, status: 200, reason: "body is not JSON" },
      CAPTURE_NOW,
    );
    assert.equal(finding.mode, "unreachable");
  });

  it("keeps a request that got no answer at all as unreachable", () => {
    const [finding] = evaluatePayload(
      config,
      { ok: false, reason: "TypeError: fetch failed" },
      CAPTURE_NOW,
    );
    assert.equal(finding.mode, "unreachable");
  });

  it("reports staleness and thinness together when both are true", () => {
    const findings = evaluatePayload(
      config,
      {
        ok: true,
        json: {
          fetchedAt: "2026-09-01T00:00:00+00:00",
          marketCap: null,
          volume24h: null,
          ath: null,
          athDate: null,
        },
      },
      CAPTURE_NOW,
    );
    assert.deepEqual(
      findings.map((f) => f.mode),
      ["stale", "thin"],
    );
  });
});

describe("the configuration table", () => {
  it("covers every payload the CDN publishes, once", () => {
    const keys = PAYLOADS.map((p) => p.key);
    assert.deepEqual(keys, [
      "market",
      "history-1D",
      "history-1W",
      "history-1M",
      "history-3M",
      "history-1Y",
      "history-ALL",
      "fx-rates",
      "news-en",
      "news-de",
      "network-health",
    ]);
    assert.equal(new Set(keys).size, keys.length);
  });

  it("gives every payload a timestamp location and at least one volume check", () => {
    for (const payload of PAYLOADS) {
      assert.ok(payload.freshness.length > 0, `${payload.key} freshness`);
      assert.ok(payload.volume.length > 0, `${payload.key} volume`);
      assert.equal(payload.path, `data/${payload.key}.json`);
    }
  });
});

describe("the captured payloads of 2026-09-13", () => {
  // `history-ALL` was first published after #44; the capture predates it.
  const captured = PAYLOADS.filter((p) => p.key !== "history-ALL");
  const fetched = Object.fromEntries(
    captured.map((p) => [p.key, { ok: true, json: capture(p.key) }]),
  );
  const results = evaluateAll(captured, fetched, CAPTURE_NOW);
  const byKey = Object.fromEntries(results.map((r) => [r.key, r.findings]));

  it("passes every threshold for the eight healthy files", () => {
    for (const key of Object.keys(byKey)) {
      if (key === "network-health" || key === "news-en") continue;
      assert.deepEqual(byKey[key], [], `${key} should be clean`);
    }
  });

  it("reports the three-item EN list of a Sunday under the fixed 24 h window", () => {
    // 2026-09-13 was a Sunday, and the EN list carried three items with
    // every feed answering. Under the fill rule of #175 a list that short
    // means the feeds failed or went stale, so the floor of five reports
    // it; the capture predates the rule and is kept untouched.
    const findings = byKey["news-en"];
    assert.deepEqual(findings.map((f) => f.mode), ["thin"]);
    assert.match(findings[0].detail, /carries 3, floor is 5/);
  });

  it("catches the null node count that was live at capture time", () => {
    // This is #29's breakage, fixed in #101 but not yet deployed when the
    // capture was taken: `fullNodes.count` is null while `_meta.fetchedAt`
    // is well inside 26 h. Failure mode 2 exactly — and the reason the
    // watchdog must not be armed before that Worker has run once.
    const findings = byKey["network-health"];
    assert.equal(findings.length, 1);
    assert.equal(findings[0].mode, "thin");
    assert.match(findings[0].detail, /fullNodes\.count/);
  });
});

describe("the two failure modes the Definition of Done names", () => {
  it("reports an artificially old timestamp", () => {
    const json = capture("market");
    json.fetchedAt = "2026-09-10T20:15:11+00:00";
    const [result] = evaluateAll(
      [PAYLOADS.find((p) => p.key === "market")],
      { market: { ok: true, json } },
      CAPTURE_NOW,
    );
    assert.equal(result.findings.length, 1);
    assert.equal(result.findings[0].mode, "stale");
    assert.match(result.findings[0].detail, /over the 45 min allowed/);
  });

  it("reports an artificially emptied payload whose timestamp is current", () => {
    const json = capture("news-en");
    json.news = [];
    json._meta.itemCount = 0;
    const [result] = evaluateAll(
      [PAYLOADS.find((p) => p.key === "news-en")],
      { "news-en": { ok: true, json } },
      CAPTURE_NOW,
    );
    // The timestamp is untouched and inside the window — only the volume
    // check can see this, which is the whole argument of #43.
    assert.deepEqual(
      result.findings.map((f) => f.mode),
      ["thin"],
    );
    assert.match(result.findings[0].detail, /carries 0, floor is 5/);
  });

  it("reports a history file whose two arrays drifted apart", () => {
    const json = capture("history-1D");
    json.prices = json.prices.slice(0, -1);
    const [result] = evaluateAll(
      [PAYLOADS.find((p) => p.key === "history-1D")],
      { "history-1D": { ok: true, json } },
      CAPTURE_NOW,
    );
    assert.equal(result.findings.length, 1);
    assert.match(result.findings[0].detail, /has 288 entries.*has 287/);
  });
});

describe("the field lists", () => {
  // A nullable field is waved through when it is missing, so a typo in
  // its path would turn the check off without failing anything. Every
  // path has to resolve in the capture.
  const lists = {
    market: MARKET_FIELDS,
    "history-1D": HISTORY_FIELDS,
    "fx-rates": FX_FIELDS,
    "network-health": NETWORK_HEALTH_FIELDS,
    "news-en": NEWS_FIELDS,
    "news-de": NEWS_FIELDS,
  };
  // `market` resolves against the newest capture: its field list grew
  // with #182, and the 2026-09-13 set predates the fields it added.
  const latest = { market: marketAfterVolumeMean };
  for (const [key, fields] of Object.entries(lists)) {
    it(`resolves every path of ${key} in the capture`, () => {
      const json = (latest[key] ?? (() => capture(key)))();
      for (const field of fields) {
        assert.notEqual(jsonType(at(json, field.at)), "missing", field.at.join("."));
      }
    });
  }
});

describe("the two checks #42 adds, against the capture", () => {
  const run = (key, injure) => {
    const json = capture(key);
    injure(json);
    const [result] = evaluateAll(
      [PAYLOADS.find((p) => p.key === key)],
      { [key]: { ok: true, json } },
      CAPTURE_NOW,
    );
    return result.findings;
  };

  it("reports a price that arrives as a string", () => {
    const findings = run("history-1D", (j) => {
      j.prices[10] = String(j.prices[10]);
    });
    assert.deepEqual(findings.map((f) => f.mode), ["malformed"]);
    assert.match(findings[0].detail, /prices\[10\]: expected number, got string/);
  });

  it("reports a headline whose sentiment arrives as a number", () => {
    const findings = run("news-de", (j) => {
      j.news[0].sentiment = 1;
    });
    assert.deepEqual(findings.map((f) => f.mode), ["malformed"]);
    assert.match(findings[0].detail, /news\[0\]\.sentiment: expected string, got number/);
  });

  it("reports a market figure that arrives as a string", () => {
    const findings = run("market", (j) => {
      j.marketCap = String(j.marketCap);
    });
    assert.deepEqual(findings.map((f) => f.mode), ["malformed"]);
    assert.match(findings[0].detail, /marketCap: expected number, got string/);
  });

  it("reports a volume mean that arrives as a string", () => {
    const json = marketAfterVolumeMean();
    json.volume30d.mean = String(json.volume30d.mean);
    const [result] = evaluateAll(
      [PAYLOADS.find((p) => p.key === "market")],
      { market: { ok: true, json } },
      new Date("2026-11-23T20:25:00Z"),
    );
    assert.deepEqual(result.findings.map((f) => f.mode), ["malformed"]);
    assert.match(result.findings[0].detail, /volume30d\.mean: expected number, got string/);
  });

  it("passes a market capture whose volume mean is null", () => {
    const json = marketAfterVolumeMean();
    json.volume30d = null;
    const [result] = evaluateAll(
      [PAYLOADS.find((p) => p.key === "market")],
      { market: { ok: true, json } },
      new Date("2026-11-23T20:25:00Z"),
    );
    assert.deepEqual(result.findings, []);
  });

  it("reports a pool list that arrives as an object", () => {
    const findings = run("network-health", (j) => {
      j.miningPools = Object.fromEntries(j.miningPools.map((p) => [p.name, p]));
    });
    // The capture's own null count is still there; the new finding joins it.
    assert.deepEqual(findings.map((f) => f.mode).sort(), ["malformed", "thin", "thin"]);
    assert.ok(
      findings.some((f) => /miningPools: expected array, got object/.test(f.detail)),
    );
  });

  it("reports an fx rate that arrives as a string", () => {
    const findings = run("fx-rates", (j) => {
      j.USD.EUR = String(j.USD.EUR);
    });
    assert.deepEqual(findings.map((f) => f.mode), ["malformed"]);
    assert.match(findings[0].detail, /USD\.EUR: expected number, got string/);
  });

  it("reports a 3M series with two points swapped", () => {
    // The wraparound defect cron-history fixed: a series that stopped
    // being monotonic renders as a chart that folds back on itself.
    const findings = run("history-3M", (j) => {
      [j.timestamps[100], j.timestamps[101]] = [j.timestamps[101], j.timestamps[100]];
    });
    assert.deepEqual(findings.map((f) => f.checkId), ["order:timestamps:ascending"]);
  });

  it("reports a 1W series that stopped a day ago under a current fetchedAt", () => {
    const findings = run("history-1W", (j) => {
      j.timestamps = j.timestamps.map((ts) => ts - DAY);
    });
    // fetchedAt is untouched and inside its window: only the time axis
    // can see that the source stopped extending the series.
    assert.deepEqual(findings.map((f) => f.checkId), ["order:timestamps:newest"]);
  });

  it("reports a 1Y series that reaches back further than a year", () => {
    const findings = run("history-1Y", (j) => {
      j.timestamps[0] -= 30 * DAY;
    });
    assert.deepEqual(findings.map((f) => f.checkId), ["order:timestamps:oldest"]);
  });

  it("reports a 1D series that lies in the future", () => {
    const findings = run("history-1D", (j) => {
      j.timestamps = j.timestamps.map((ts) => ts + 2 * HOUR);
    });
    assert.deepEqual(findings.map((f) => f.checkId), ["order:timestamps:future"]);
  });

  it("reports a history file that is only late as stale, and nothing else", () => {
    // The commonest outage — the Worker stopped — must read in one mode.
    const late = new Date(Date.parse("2026-09-13T20:15:11Z") + 6 * HOUR);
    for (const range of ["1D", "1W", "1M", "3M", "1Y"]) {
      const key = `history-${range}`;
      const [result] = evaluateAll(
        [PAYLOADS.find((p) => p.key === key)],
        { [key]: { ok: true, json: capture(key) } },
        late,
      );
      assert.deepEqual(result.findings.map((f) => f.mode), ["stale"], key);
    }
  });

  it("reports a missing currency list once, as thin", () => {
    const json = capture("fx-rates");
    delete json._meta.currencies;
    const [result] = evaluateAll(
      [PAYLOADS.find((p) => p.key === "fx-rates")],
      { "fx-rates": { ok: true, json } },
      CAPTURE_NOW,
    );
    assert.deepEqual(result.findings.map((f) => f.mode), ["thin"]);
  });
});

describe("history-ALL (#44)", () => {
  // The seed built from the captured mempool.space body of 2026-12-08: the
  // file as it is uploaded, before the CDN has served it (fixtures/README).
  const seeded = () =>
    JSON.parse(
      readFileSync(
        join(dirname(FIXTURES), "seed-2026-12-08", "history-ALL.json"),
        "utf8",
      ),
    );
  const SEED_NOW = new Date("2026-12-08T21:15:00Z");
  const config = PAYLOADS.find((p) => p.key === "history-ALL");
  const run = (json, now = SEED_NOW) =>
    evaluateAll([config], { "history-ALL": { ok: true, json } }, now)[0]
      .findings;

  it("declares the thresholds #44 fixes", () => {
    assert.equal(ALL_MAX_AGE, 48 * HOUR);
    assert.equal(ALL_MIN_POINTS, 800);
    assert.equal(new Date(ALL_STARTS_BY).toISOString(), "2010-08-01T00:00:00.000Z");
    assert.equal(ALL_NEWEST_MAX_AGE, 3 * HOUR);
  });

  it("passes the seed", () => {
    assert.deepEqual(run(seeded()), []);
  });

  it("checks the history field types", () => {
    const json = seeded();
    json.prices[3] = String(json.prices[3]);
    assert.deepEqual(run(json).map((f) => f.mode), ["malformed"]);
    assert.match(run(json)[0].detail, /prices\[3\]: expected number, got string/);
  });

  it("passes at 48 h and reports stale just after", () => {
    const fetchedAt = Date.parse(seeded().fetchedAt);
    // The series would read as stopped against `now` only through its
    // anchor, which is the file's own fetchedAt; only freshness speaks.
    assert.deepEqual(run(seeded(), new Date(fetchedAt + ALL_MAX_AGE)), []);
    assert.deepEqual(
      run(seeded(), new Date(fetchedAt + ALL_MAX_AGE + MINUTE)).map((f) => f.mode),
      ["stale"],
    );
  });

  it(`passes ${ALL_MIN_POINTS} weeks and reports ${ALL_MIN_POINTS - 1}`, () => {
    const cut = (n) => {
      const json = seeded();
      // Keep the first point, so only the count changes.
      const keep = (a) => [a[0], ...a.slice(a.length - (n - 1))];
      json.timestamps = keep(json.timestamps);
      json.prices = keep(json.prices);
      return json;
    };
    assert.deepEqual(run(cut(ALL_MIN_POINTS)), []);
    const findings = run(cut(ALL_MIN_POINTS - 1));
    assert.deepEqual(findings.map((f) => f.mode), ["thin"]);
    assert.match(findings[0].detail, /carries 799, floor is 800/);
  });

  it("passes a first point on 2010-08-01 00:00 UTC and reports one later", () => {
    const json = seeded();
    // The seed's second week begins 2010-07-26; its point may move to the
    // Sunday that ends it once the first week is gone.
    json.timestamps.shift();
    json.prices.shift();
    json.timestamps[0] = ALL_STARTS_BY;
    assert.deepEqual(run(json), []);
    json.timestamps[0] = ALL_STARTS_BY + 1;
    const findings = run(json);
    assert.deepEqual(findings.map((f) => f.checkId), ["order:timestamps:start"]);
    assert.match(findings[0].detail, /starts 2010-08-01T00:00:00\.001Z, after 2010-08-01/);
  });

  it("reports a series cut short at its old end", () => {
    const json = seeded();
    json.timestamps = json.timestamps.slice(20);
    json.prices = json.prices.slice(20);
    assert.deepEqual(run(json).map((f) => f.checkId), ["order:timestamps:start"]);
  });

  it("reports two weeks out of order", () => {
    const json = seeded();
    [json.timestamps[400], json.timestamps[401]] = [json.timestamps[401], json.timestamps[400]];
    assert.deepEqual(run(json).map((f) => f.checkId), ["order:timestamps:ascending"]);
  });

  it("reports a series that stopped moving under a current fetchedAt", () => {
    const json = seeded();
    json.timestamps[json.timestamps.length - 1] -= ALL_NEWEST_MAX_AGE + MINUTE;
    assert.deepEqual(run(json).map((f) => f.checkId), ["order:timestamps:newest"]);
  });

  it("does not hold the series against a span it does not claim", () => {
    // Sixteen years back is the point of the file, not a finding.
    const findings = run(seeded());
    assert.ok(!findings.some((f) => f.checkId === "order:timestamps:oldest"));
  });
});

describe("humanAge", () => {
  it("uses the largest unit that still reads precisely", () => {
    assert.equal(humanAge(45 * MINUTE), "45 min");
    assert.equal(humanAge(2 * HOUR), "2.0 h");
    assert.equal(humanAge(26 * HOUR), "26.0 h");
    assert.equal(humanAge(72 * HOUR), "3.0 d");
  });
});

describe("the deliberately broken source", () => {
  it("injures exactly one payload per failure mode and leaves the rest alone", async () => {
    // Importing run.js must not set a live run going — the guard at the
    // bottom of that file is what this exercises alongside the injuries.
    const { brokenFixtures } = await import("./run.js");
    const fetched = brokenFixtures(PAYLOADS, CAPTURE_NOW);
    const results = evaluateAll(PAYLOADS, fetched, CAPTURE_NOW);
    const modes = Object.fromEntries(
      results.map((r) => [r.key, r.findings.map((f) => f.mode)]),
    );

    assert.deepEqual(modes["market"], ["stale"]);
    assert.deepEqual(modes["news-en"], ["thin"]);
    // The capture's own three items already sit below the floor of five
    // (#175), so the mode alone would not show the injury: the count does.
    const newsEn = results.find((r) => r.key === "news-en");
    assert.match(newsEn.findings[0].detail, /carries 0, floor is 5/);
    // network-health carries the capture's own null node count; every
    // other file is served untouched, so a proof run also shows that the
    // healthy ones stay quiet.
    assert.deepEqual(modes["network-health"], ["thin"]);
    for (const key of ["history-1D", "history-3M", "fx-rates", "news-de"]) {
      assert.deepEqual(modes[key], [], key);
    }
  });
});

describe("the outage of #103, replayed against the capture", () => {
  // The capture is healthy; what failed was the edge refusing this job.
  // Every payload answered 403, and that is what the report must say.
  it("reports every payload as blocked when the edge refuses them all", () => {
    const fetched = Object.fromEntries(
      PAYLOADS.map((p) => [
        p.key,
        { ok: false, status: 403, reason: `HTTP 403 from ${p.path}` },
      ]),
    );
    const results = evaluateAll(PAYLOADS, fetched, CAPTURE_NOW);
    for (const result of results) {
      assert.deepEqual(
        result.findings.map((f) => f.mode),
        ["blocked"],
        result.key,
      );
    }
  });

  it("names exactly the statuses that mean refusal", () => {
    assert.deepEqual([...BLOCKED_STATUSES], [401, 403, 429]);
  });
});
