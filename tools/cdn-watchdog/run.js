// MIT License — Copyright (c) 2026 Lixold
//
// The watchdog's entry point: fetch what is published, run the table over
// it, and report. Everything that touches the network, the clock, the
// filesystem or `gh` lives here; the judgement lives in checks.js and the
// wording in report.js.
//
// Usage:
//   node tools/cdn-watchdog/run.js [--source=live|fixture-broken] [--dry-run]
//
//   --source=live            read the CDN. The default and the only mode
//                            the schedule uses.
//   --source=fixture-broken  read the committed capture and break it on
//                            purpose — one payload aged past its
//                            threshold, one emptied. This is how the
//                            issue path is proven to fire without waiting
//                            for a real outage.
//   --dry-run                print what would be posted; touch nothing.
//
// Exit code: 0 whenever the watchdog did its job, *including* when it
// found violations and reported them. A red scheduled run means the
// watchdog itself is broken — that distinction is worth more than a
// second, noisier signal for something the issue already says.
//
// What a run posts is decided by `decide()` in report.js: a report when
// what fails changes, nothing when it was said recently, and a short
// heartbeat once a day while an unchanged failure lasts — so a long
// outage leaves a dated trail on the issue instead of a row of green
// runs that look like nothing happened. The quiet runs in between carry
// a warning annotation on the run itself.

import { readFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

import { evaluateAll } from "./checks.js";
import { PAYLOADS } from "./payloads.js";
import {
  ISSUE_LABEL,
  ISSUE_TITLE,
  decide,
  fingerprint,
  readHistory,
  renderHeartbeat,
  renderLogLine,
  renderRecovery,
  renderReport,
  violations,
} from "./report.js";

const HERE = dirname(fileURLToPath(import.meta.url));
const FIXTURE_DIR = join(HERE, "fixtures", "cdn-2026-09-13");

/**
 * Payloads the 2026-09-13 capture predates, and where their stand-in is.
 * `history-ALL.json` was not on the CDN until #44 was seeded; its fixture
 * is the seed built from the captured mempool.space body (fixtures/README).
 */
const FIXTURE_DIRS = {
  "history-ALL": join(HERE, "fixtures", "seed-2026-12-08"),
};

/**
 * The app's own origin, from `CdnClient.host`. The watchdog reads exactly
 * the URL the app reads — no cache-busting query, no `no-cache` header.
 * If the edge ever serves the app a stale copy, the watchdog should see
 * that same stale copy and say so; a watchdog that reaches past the cache
 * would call a payload healthy that no user can get.
 */
const CDN = "https://data.bitcoin-dashboard.app";

const USER_AGENT =
  "BitcoinDashboardWatchdog/1.0 (+https://github.com/Lixold/bitcoin-dashboard)";

const FETCH_ATTEMPTS = 3;
const FETCH_BACKOFF_MS = 2_000;

// === Fetching ==============================================================

/**
 * GET one payload, retrying a couple of times before calling it
 * unreachable.
 *
 * The shared Worker helper deliberately does not retry; a watchdog is the
 * opposite case. One transient 5xx must not open an issue, because an
 * alarm that is wrong once is an alarm that gets muted.
 *
 * A failed result carries `status`, the HTTP status of the last answer,
 * so `evaluatePayload` can tell a refusal from an absence (#104). It is
 * absent when the last attempt got no answer at all. `fetchImpl` and
 * `sleepImpl` exist for the tests, which must not touch the network.
 */
export async function fetchPayload(
  path,
  { fetchImpl = fetch, sleepImpl = sleep } = {},
) {
  let lastReason = "no attempt made";
  let lastStatus;
  for (let attempt = 1; attempt <= FETCH_ATTEMPTS; attempt += 1) {
    try {
      const res = await fetchImpl(`${CDN}/${path}`, {
        headers: { Accept: "application/json", "User-Agent": USER_AGENT },
      });
      lastStatus = res.status;
      if (!res.ok) {
        lastReason = `HTTP ${res.status} from ${CDN}/${path}`;
      } else {
        const text = await res.text();
        try {
          return { ok: true, json: JSON.parse(text) };
        } catch (exc) {
          // Not retried: a body that is not JSON is an answer, not a
          // hiccup, and asking twice will not change it.
          return {
            ok: false,
            status: res.status,
            reason: `body is not JSON (${exc.message}); ${text.length} bytes`,
          };
        }
      }
    } catch (exc) {
      lastStatus = undefined;
      lastReason = `${exc.name}: ${exc.message}`;
    }
    if (attempt < FETCH_ATTEMPTS) {
      await sleepImpl(FETCH_BACKOFF_MS * attempt);
    }
  }
  const failed = {
    ok: false,
    reason: `${lastReason} (${FETCH_ATTEMPTS} attempts)`,
  };
  if (lastStatus !== undefined) failed.status = lastStatus;
  return failed;
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function fetchAllLive(configs) {
  const entries = await Promise.all(
    configs.map(async (c) => [c.key, await fetchPayload(c.path)]),
  );
  return Object.fromEntries(entries);
}

// === The deliberately broken source ========================================

/**
 * The committed capture, with two documented injuries.
 *
 * `market.json` gets a timestamp from long ago — failure mode 1.
 * `news-en.json` gets an empty list — failure mode 2. Everything else is
 * served untouched, so a proof run also demonstrates that the healthy
 * files stay quiet.
 */
export function brokenFixtures(configs, now) {
  const out = {};
  for (const config of configs) {
    const json = JSON.parse(
      readFileSync(
        join(FIXTURE_DIRS[config.key] ?? FIXTURE_DIR, `${config.key}.json`),
        "utf8",
      ),
    );
    if (config.key === "market") {
      json.fetchedAt = new Date(now.getTime() - 72 * 3_600_000).toISOString();
    }
    if (config.key === "news-en") {
      json.news = [];
      json._meta.itemCount = 0;
    }
    out[config.key] = { ok: true, json };
  }
  return out;
}

// === GitHub ================================================================

function gh(args, input) {
  return execFileSync("gh", args, {
    encoding: "utf8",
    input,
    stdio: ["pipe", "pipe", "inherit"],
  });
}

function repoArgs() {
  return process.env.GITHUB_REPOSITORY
    ? ["--repo", process.env.GITHUB_REPOSITORY]
    : [];
}

/**
 * The open issue this watchdog owns, recognised by its exact title.
 *
 * Matched locally against the label's open issues rather than through
 * `--search`: the search index is eventually consistent, and an issue
 * this job opened minutes ago may not be findable yet — which is exactly
 * when a second one would be opened by mistake.
 */
function findOpenIssue() {
  const raw = gh([
    "issue",
    "list",
    ...repoArgs(),
    "--state",
    "open",
    "--label",
    ISSUE_LABEL,
    "--limit",
    "100",
    "--json",
    "number,title",
  ]);
  const found = JSON.parse(raw).find((i) => i.title === ISSUE_TITLE);
  return found ? found.number : null;
}

/**
 * What the issue already says: the fingerprint earlier runs left behind,
 * since when it has stood, and when it was last posted. See
 * `readHistory` in report.js.
 */
function issueHistory(number) {
  const raw = gh([
    "issue",
    "view",
    String(number),
    ...repoArgs(),
    "--json",
    "body,createdAt,comments",
  ]);
  const issue = JSON.parse(raw);
  return readHistory([
    { body: issue.body, createdAt: issue.createdAt },
    ...(issue.comments ?? []).map((c) => ({
      body: c.body,
      createdAt: c.createdAt,
    })),
  ]);
}

function comment(number, body) {
  gh(
    ["issue", "comment", String(number), ...repoArgs(), "--body-file", "-"],
    body,
  );
}

// === Orchestration =========================================================

function parseArgs(argv) {
  const args = { source: "live", dryRun: false };
  for (const arg of argv) {
    if (arg.startsWith("--source=")) args.source = arg.slice("--source=".length);
    else if (arg === "--dry-run") args.dryRun = true;
    else throw new Error(`unknown argument: ${arg}`);
  }
  if (!["live", "fixture-broken"].includes(args.source)) {
    throw new Error(`unknown source: ${args.source}`);
  }
  return args;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const now = new Date();

  const fetched =
    args.source === "live"
      ? await fetchAllLive(PAYLOADS)
      : brokenFixtures(PAYLOADS, now);

  const results = evaluateAll(PAYLOADS, fetched, now);
  const line = renderLogLine(results, now);
  console.log(line);
  if (process.env.GITHUB_STEP_SUMMARY) {
    const { appendFileSync } = await import("node:fs");
    appendFileSync(process.env.GITHUB_STEP_SUMMARY, `${line}\n`);
  }

  const failing = violations(results);
  const current = fingerprint(results);

  if (args.dryRun) {
    console.log("--- dry run, nothing posted ---");
    console.log(
      failing.length > 0
        ? renderReport(results, now, { source: args.source })
        : renderRecovery(results, now),
    );
    return;
  }

  const number = findOpenIssue();
  const history = number === null ? null : issueHistory(number);
  const action = decide({
    failing: failing.length > 0,
    current,
    issueOpen: number !== null,
    history,
    now,
  });

  switch (action) {
    case "none":
      return;
    case "open": {
      const url = gh(
        [
          "issue",
          "create",
          ...repoArgs(),
          "--title",
          ISSUE_TITLE,
          "--label",
          ISSUE_LABEL,
          "--body-file",
          "-",
        ],
        renderReport(results, now, { source: args.source }),
      );
      console.log(`Opened ${url.trim()}`);
      return;
    }
    case "report":
      comment(number, renderReport(results, now, { source: args.source }));
      console.log(`Commented the change on #${number}.`);
      return;
    case "heartbeat":
      comment(number, renderHeartbeat(results, now, history));
      console.log(`Commented a heartbeat on #${number}.`);
      return;
    case "quiet": {
      const said = `#${number} already says this, last at ${history.lastAt.toISOString()}`;
      console.log(`${said} — the next heartbeat is due a day after that.`);
      // The run itself carries the sign of life between heartbeats: a
      // warning annotation shows on the run in the Actions list without
      // opening its summary, and leaves the issue and the exit code alone.
      if (process.env.GITHUB_ACTIONS === "true") {
        console.log(
          `::warning title=CDN watchdog: still failing::${failing.length} of ` +
            `${results.length} payloads still failing, unchanged; ${said}.`,
        );
      }
      return;
    }
    case "recovery":
      comment(number, renderRecovery(results, now));
      console.log(`Commented recovery on #${number}.`);
      return;
    default:
      throw new Error(`unknown action: ${action}`);
  }
}

// Only when run as the entry point — `brokenFixtures` is imported by the
// tests, and importing a module must not set off a live run.
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((exc) => {
    console.error(`Watchdog failed: ${exc.message}`);
    process.exitCode = 1;
  });
}
