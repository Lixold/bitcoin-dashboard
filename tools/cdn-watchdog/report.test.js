// MIT License — Copyright (c) 2026 Lixold
//
// Unit tests for what the watchdog says and when it says it again.
//
// The load-bearing test in here is the first one: an hourly job that
// re-comments every run is worse than no job, because the reader learns
// to scroll past it. The fingerprint is what stops that, so it is tested
// against exactly the thing that changes every run — the measured age.

import { describe, it } from "node:test";
import { strict as assert } from "node:assert";

import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import { evaluateAll } from "./checks.js";
import { DAY, HOUR, PAYLOADS } from "./payloads.js";
import {
  CLEAR_FINGERPRINT,
  HEARTBEAT_INTERVAL,
  ISSUE_TITLE,
  MODES,
  decide,
  everyPayloadFailed,
  fingerprint,
  readFingerprint,
  readHistory,
  renderHeartbeat,
  renderLogLine,
  renderRecovery,
  renderReport,
  violations,
} from "./report.js";

const FIXTURES = join(
  dirname(fileURLToPath(import.meta.url)),
  "fixtures",
  "cdn-2026-09-13",
);

const capture = (key) =>
  JSON.parse(readFileSync(join(FIXTURES, `${key}.json`), "utf8"));

const NOW = new Date("2026-09-13T20:25:00Z");

const clean = (key) => ({ key, path: `data/${key}.json`, findings: [] });

const failing = (key, findings) => ({
  key,
  path: `data/${key}.json`,
  findings,
});

const stale = (detail) => ({
  mode: "stale",
  checkId: "freshness:fetchedAt",
  detail,
});

const thin = (detail) => ({ mode: "thin", checkId: "volume:news", detail });

const blocked = (detail) => ({ mode: "blocked", checkId: "fetch", detail });

const unreachable = (detail) => ({
  mode: "unreachable",
  checkId: "fetch",
  detail,
});

describe("fingerprint", () => {
  it("is the same when only the measured age has moved on", () => {
    const first = [failing("market", [stale("fetchedAt is 61 min old")])];
    const second = [failing("market", [stale("fetchedAt is 121 min old")])];
    assert.equal(fingerprint(first), fingerprint(second));
  });

  it("changes when another payload starts failing too", () => {
    const before = [failing("market", [stale("x")]), clean("news-en")];
    const after = [
      failing("market", [stale("x")]),
      failing("news-en", [thin("y")]),
    ];
    assert.notEqual(fingerprint(before), fingerprint(after));
  });

  it("changes when the same payload fails in a different mode", () => {
    assert.notEqual(
      fingerprint([failing("market", [stale("x")])]),
      fingerprint([failing("market", [thin("x")])]),
    );
  });

  it("does not depend on the order findings arrive in", () => {
    const a = [failing("market", [stale("x")]), failing("news-en", [thin("y")])];
    const b = [failing("news-en", [thin("y")]), failing("market", [stale("x")])];
    assert.equal(fingerprint(a), fingerprint(b));
  });

  it("is the clear marker when nothing fails", () => {
    assert.equal(fingerprint([clean("market"), clean("news-en")]), CLEAR_FINGERPRINT);
  });
});

describe("readFingerprint", () => {
  it("recovers what renderReport wrote", () => {
    const results = [failing("market", [stale("x")]), clean("news-en")];
    const body = renderReport(results, NOW);
    assert.equal(readFingerprint(body), fingerprint(results));
  });

  it("recovers the clear marker from a recovery comment", () => {
    const body = renderRecovery([clean("market")], NOW);
    assert.equal(readFingerprint(body), CLEAR_FINGERPRINT);
  });

  it("returns null for text that carries no marker", () => {
    assert.equal(readFingerprint("just a human comment"), null);
    assert.equal(readFingerprint(undefined), null);
  });
});

describe("renderReport", () => {
  const results = [
    failing("market", [stale("fetchedAt is 3.0 d old, over the 45 min allowed")]),
    failing("news-en", [thin("news carries 0, floor is 5")]),
    failing("fx-rates", [
      { mode: "unreachable", checkId: "fetch", detail: "HTTP 502" },
    ]),
    failing("history-3M", [
      {
        mode: "malformed",
        checkId: "order:timestamps:ascending",
        detail: "timestamps is not strictly ascending",
      },
    ]),
    clean("history-1D"),
  ];
  const body = renderReport(results, NOW);

  it("counts the failures against the whole table", () => {
    assert.match(body, /4 of 5 published payloads failed/);
  });

  it("names both failure modes the issue asks about, and keeps them apart", () => {
    assert.match(body, /Failure mode 1 — stale timestamp/);
    assert.match(body, /Failure mode 2 — fresh timestamp, collapsed content/);
    assert.match(body, /Unreachable — the file did not arrive/);
  });

  it("gives a malformed payload its own section and note", () => {
    assert.match(body, /Malformed — content the app cannot read as published/);
    assert.match(body, /Affects `history-3M`\./);
    assert.match(body, /\| `data\/history-3M\.json` \| malformed \|/);
  });

  it("says where to look for each mode", () => {
    assert.match(body, /Look at the Worker's cron/);
    assert.match(body, /Look at the source, not at the Worker/);
  });

  it("lists what passed, so the scope of the outage is visible", () => {
    assert.match(body, /Passing: `history-1D`/);
  });

  it("points at the one file the thresholds live in", () => {
    assert.match(body, /tools\/cdn-watchdog\/payloads\.js/);
  });

  it("marks a run that did not read the CDN as not a real alarm", () => {
    const proof = renderReport(results, NOW, { source: "fixture-broken" });
    assert.match(proof, /This is not a real alarm/);
    assert.doesNotMatch(body, /This is not a real alarm/);
  });
});

describe("renderRecovery", () => {
  const body = renderRecovery([clean("market"), clean("news-en")], NOW);

  it("says everything passes again", () => {
    assert.match(body, /All 2 published payloads passed/);
  });

  it("says why the issue stays open", () => {
    assert.match(body, /for a person to confirm/);
  });
});

describe("renderLogLine", () => {
  it("is one quiet line when everything passes", () => {
    assert.match(renderLogLine([clean("market")], NOW), /all 1 payloads pass/);
  });

  it("names a malformed payload in the log line", () => {
    const line = renderLogLine(
      [failing("history-1D", [{ mode: "malformed", checkId: "types", detail: "x" }])],
      NOW,
    );
    assert.match(line, /history-1D\(malformed\)/);
  });

  it("names the failing payloads and their modes", () => {
    const line = renderLogLine(
      [
        failing("market", [stale("x")]),
        failing("news-en", [thin("y")]),
        clean("fx-rates"),
      ],
      NOW,
    );
    assert.match(line, /2\/3 failing: market\(stale\) news-en\(empty\)/);
  });
});

describe("violations", () => {
  it("keeps table order so two runs read the same way", () => {
    const results = [
      clean("market"),
      failing("news-en", [thin("x")]),
      failing("news-de", [thin("y")]),
    ];
    assert.deepEqual(
      violations(results).map((r) => r.key),
      ["news-en", "news-de"],
    );
  });
});

describe("the issue title", () => {
  it("carries no timestamp or count, because it is the deduplication key", () => {
    assert.doesNotMatch(ISSUE_TITLE, /\d/);
  });
});

describe("the blocked mode", () => {
  const body = renderReport(
    [failing("market", [blocked("HTTP 403 from data/market.json")]), clean("fx-rates")],
    NOW,
  );

  it("has its own section and its own short name", () => {
    assert.match(body, /### Blocked — the edge refused this caller/);
    assert.match(body, /\| `data\/market\.json` \| blocked \|/);
    assert.doesNotMatch(body, /Unreachable — the file did not arrive/);
  });

  it("points at who may ask, not at what is stored", () => {
    const section = body.split("### Blocked")[1].split("Passing:")[0];
    assert.match(section, /who is allowed to ask/);
    assert.match(section, /bot protection, WAF and rate-limiting rules/);
    assert.match(section, /before\s+looking at R2/);
    assert.doesNotMatch(section, /Look at R2/);
  });

  it("keeps the unreachable note pointing at R2 and the route", () => {
    const other = renderReport([failing("market", [unreachable("HTTP 404")])], NOW);
    assert.match(other, /Look at R2 and at the route/);
    assert.doesNotMatch(other, /### Blocked/);
  });

  it("is fingerprinted apart from unreachable", () => {
    assert.notEqual(
      fingerprint([failing("market", [blocked("x")])]),
      fingerprint([failing("market", [unreachable("x")])]),
    );
  });

  it("names it in the log line", () => {
    assert.match(
      renderLogLine([failing("market", [blocked("x")]), clean("fx-rates")], NOW),
      /market\(blocked\)/,
    );
  });

  it("is one of the modes every section is rendered from", () => {
    assert.deepEqual([...MODES], ["stale", "thin", "malformed", "blocked", "unreachable"]);
    for (const mode of MODES) {
      const report = renderReport(
        [failing("market", [{ mode, checkId: "x", detail: "d" }])],
        NOW,
      );
      assert.match(report, /\n### /, mode);
      assert.doesNotMatch(report, /undefined/, mode);
    }
  });
});

describe("every payload failing at once", () => {
  // #103 replayed against the committed capture: the edge refused all ten
  // files while R2 held them, current.
  const allBlocked = evaluateAll(
    PAYLOADS,
    Object.fromEntries(
      PAYLOADS.map((p) => [p.key, { ok: false, status: 403, reason: "HTTP 403" }]),
    ),
    NOW,
  );
  const body = renderReport(allBlocked, NOW);

  it("is stated once, above the table", () => {
    const heading = "### Every payload failed at once";
    assert.equal(body.split(heading).length - 1, 1);
    assert.ok(body.indexOf(heading) < body.indexOf("| Payload |"));
    assert.match(body, /look at the path between the\s+CDN and this job/);
  });

  it("sends the reader to the path when nothing arrived", () => {
    assert.match(body, /None of the files arrived, so look at the path/);
  });

  it("is stated whatever the modes are, and then not blamed on the path", () => {
    const mixed = [failing("market", [stale("x")]), failing("news-en", [thin("y")])];
    assert.equal(everyPayloadFailed(mixed), true);
    const report = renderReport(mixed, NOW);
    assert.match(report, /Every payload failed at once/);
    assert.match(report, /the path works: look at\s+code every Worker shares/);
    assert.doesNotMatch(report, /None of the files arrived/);
  });

  it("is not stated while one payload still passes", () => {
    const fetched = Object.fromEntries(
      PAYLOADS.map((p) => [p.key, { ok: false, status: 403, reason: "HTTP 403" }]),
    );
    fetched["fx-rates"] = { ok: true, json: capture("fx-rates") };
    const results = evaluateAll(PAYLOADS, fetched, NOW);
    assert.equal(everyPayloadFailed(results), false);
    assert.doesNotMatch(renderReport(results, NOW), /Every payload failed at once/);
  });

  it("does not read a table of one as every payload", () => {
    assert.equal(everyPayloadFailed([failing("market", [stale("x")])]), false);
  });

  it("is said in the log line too", () => {
    assert.match(renderLogLine(allBlocked, NOW), /failing — every payload at once:/);
  });
});

describe("readHistory", () => {
  const at = (iso) => iso;
  const report = renderReport([failing("market", [stale("x")])], NOW);
  const fp = readFingerprint(report);

  it("is null when nothing carries a fingerprint", () => {
    assert.equal(readHistory([{ body: "edited away", createdAt: at(NOW.toISOString()) }]), null);
  });

  it("counts the unbroken run of the newest fingerprint and dates it", () => {
    const history = readHistory([
      { body: renderRecovery([clean("market")], NOW), createdAt: "2026-09-10T00:00:00Z" },
      { body: report, createdAt: "2026-09-11T05:18:00Z" },
      { body: "a person looking into it", createdAt: "2026-09-11T09:00:00Z" },
      { body: report, createdAt: "2026-09-12T05:18:00Z" },
    ]);
    assert.equal(history.fingerprint, fp);
    assert.equal(history.posts, 2);
    assert.equal(history.since.toISOString(), "2026-09-11T05:18:00.000Z");
    assert.equal(history.lastAt.toISOString(), "2026-09-12T05:18:00.000Z");
  });

  it("starts a new run when the fingerprint changed in between", () => {
    const other = renderReport([failing("news-en", [thin("y")])], NOW);
    const history = readHistory([
      { body: report, createdAt: "2026-09-11T00:00:00Z" },
      { body: other, createdAt: "2026-09-11T06:00:00Z" },
      { body: report, createdAt: "2026-09-11T12:00:00Z" },
    ]);
    assert.equal(history.posts, 1);
    assert.equal(history.since.toISOString(), "2026-09-11T12:00:00.000Z");
  });
});

describe("decide", () => {
  const current = "abc";
  const history = (fingerprintValue, lastAt) => ({
    fingerprint: fingerprintValue,
    since: new Date(NOW.getTime() - 3 * DAY),
    lastAt,
    posts: 1,
  });

  it("opens an issue for a failure when none is open, and stays quiet otherwise", () => {
    assert.equal(decide({ failing: true, current, issueOpen: false, history: null, now: NOW }), "open");
    assert.equal(decide({ failing: false, current: CLEAR_FINGERPRINT, issueOpen: false, history: null, now: NOW }), "none");
  });

  it("reports in full when what fails changed", () => {
    const h = history("other", new Date(NOW.getTime() - HOUR));
    assert.equal(decide({ failing: true, current, issueOpen: true, history: h, now: NOW }), "report");
  });

  it("reports in full on an open issue that carries no fingerprint", () => {
    assert.equal(decide({ failing: true, current, issueOpen: true, history: null, now: NOW }), "report");
  });

  it("stays quiet on the issue for an unchanged failure said within the day", () => {
    // #103: the 12:53Z run against the 05:18Z report.
    const h = history(current, new Date("2026-09-13T05:18:00Z"));
    const now = new Date("2026-09-13T12:53:00Z");
    assert.equal(decide({ failing: true, current, issueOpen: true, history: h, now }), "quiet");
  });

  it("posts a heartbeat once an unchanged failure has gone a day without a word", () => {
    const lastAt = new Date(NOW.getTime() - HEARTBEAT_INTERVAL);
    assert.equal(
      decide({ failing: true, current, issueOpen: true, history: history(current, lastAt), now: NOW }),
      "heartbeat",
    );
    const justShort = new Date(lastAt.getTime() + 60_000);
    assert.equal(
      decide({ failing: true, current, issueOpen: true, history: history(current, justShort), now: NOW }),
      "quiet",
    );
  });

  it("says recovery once, and only once", () => {
    const failingBefore = history(current, new Date(NOW.getTime() - HOUR));
    assert.equal(
      decide({ failing: false, current: CLEAR_FINGERPRINT, issueOpen: true, history: failingBefore, now: NOW }),
      "recovery",
    );
    const cleared = history(CLEAR_FINGERPRINT, new Date(NOW.getTime() - HOUR));
    assert.equal(
      decide({ failing: false, current: CLEAR_FINGERPRINT, issueOpen: true, history: cleared, now: NOW }),
      "none",
    );
  });

  it("posts a heartbeat rather than going quiet for good on an unreadable date", () => {
    const h = history(current, new Date(Number.NaN));
    assert.equal(decide({ failing: true, current, issueOpen: true, history: h, now: NOW }), "heartbeat");
  });

  it("is a day, the interval the issue trail is read in", () => {
    assert.equal(HEARTBEAT_INTERVAL, DAY);
  });
});

describe("renderHeartbeat", () => {
  const results = [
    failing("market", [blocked("HTTP 403")]),
    failing("news-en", [thin("y")]),
    clean("fx-rates"),
  ];
  const report = renderReport(results, new Date("2026-09-11T05:18:00Z"));
  const history = readHistory([{ body: report, createdAt: "2026-09-11T05:18:00Z" }]);
  const body = renderHeartbeat(results, NOW, history);

  it("says it is still going, since when and for how long", () => {
    assert.match(body, /Still failing at 2026-09-13T20:25:00\.000Z/);
    assert.match(body, /the same 2 of 3 payloads/);
    assert.match(body, /unchanged since 2026-09-11T05:18:00\.000Z — 2\.6 d\./);
    assert.match(body, /`market` \(blocked\), `news-en` \(empty\)/);
  });

  it("carries the same fingerprint, so the next run still reads it as unchanged", () => {
    assert.equal(readFingerprint(body), fingerprint(results));
    const after = readHistory([
      { body: report, createdAt: "2026-09-11T05:18:00Z" },
      { body, createdAt: NOW.toISOString() },
    ]);
    assert.equal(after.posts, 2);
    assert.equal(after.since.toISOString(), "2026-09-11T05:18:00.000Z");
    assert.equal(
      decide({ failing: true, current: fingerprint(results), issueOpen: true, history: after, now: NOW }),
      "quiet",
    );
  });

  it("still renders when the start date is unreadable", () => {
    const odd = { ...history, since: new Date(Number.NaN) };
    assert.match(renderHeartbeat(results, NOW, odd), /unchanged since the last report\./);
  });

  it("is not the report again", () => {
    assert.notEqual(body, report);
    assert.doesNotMatch(body, /\| Payload \|/);
  });

  it("differs from the previous heartbeat, so no two posts are identical", () => {
    const later = renderHeartbeat(results, new Date(NOW.getTime() + DAY), history);
    assert.notEqual(later, body);
  });
});
