// MIT License — Copyright (c) 2026 Lixold
//
// Turning findings into the one thing the watchdog is allowed to emit: a
// GitHub issue. Pure — composing the text is separate from posting it, so
// the wording is testable and the posting is a thin shell around `gh`.
//
// The whole file exists to answer one question well: **what does an
// hourly job say when the same thing is still broken?** Opening an issue
// per run turns a one-day outage into twenty-four issues and the reader
// into someone who filters them out. So:
//
//   - one issue, one stable title, found by that title;
//   - a fingerprint over *which checks fail*, never over what they
//     measured — ages tick upward every run, and fingerprinting those
//     would comment hourly while saying nothing new;
//   - recovery is a comment, not a close. That the data is flowing again
//     is for a person to confirm;
//   - an unchanged failure is not re-reported, but it is not left silent
//     either: once a day it gets a short heartbeat comment that says it
//     is still going and for how long (#104). Without it, the second run
//     of an outage looks exactly like a run that found nothing.

import { createHash } from "node:crypto";

import { DAY } from "./payloads.js";
import { humanAge } from "./checks.js";

/** Stable across runs — this is how an open issue is recognised again. */
export const ISSUE_TITLE = "CDN watchdog: a published payload has gone silent or empty";

export const ISSUE_LABEL = "infra";

const MARKER = "watchdog-fingerprint";

/** Written when everything passes, so recovery is only ever said once. */
export const CLEAR_FINGERPRINT = "clear";

/**
 * Every mode a finding can carry, in the order the report's sections
 * appear. The one list the report enumerates modes from.
 */
export const MODES = Object.freeze([
  "stale",
  "thin",
  "malformed",
  "blocked",
  "unreachable",
]);

/**
 * How long an unchanged failure goes without a word before the issue
 * gets a heartbeat. A day keeps a week-long outage to seven short
 * comments — a trail that shows the duration, not a feed that gets
 * muted.
 */
export const HEARTBEAT_INTERVAL = DAY;

const MODE_TITLE = {
  stale: "Failure mode 1 — stale timestamp",
  thin: "Failure mode 2 — fresh timestamp, collapsed content",
  malformed: "Malformed — content the app cannot read as published",
  blocked: "Blocked — the edge refused this caller",
  unreachable: "Unreachable — the file did not arrive",
};

const MODE_NOTE = {
  stale:
    "The Worker did not run, errored, or failed its R2 write. Look at the " +
    "Worker's cron and its logs in the Cloudflare dashboard.",
  thin:
    "The Worker ran and wrote successfully — the *upstream* source dried " +
    "up. The timestamp is current, so nothing but this check would have " +
    "noticed. Look at the source, not at the Worker.",
  malformed:
    "The file is current and carries content, but not in the shape the " +
    "app reads: a field changed its JSON type, or a time axis stopped " +
    "ascending or left the range the file claims. Look at what the " +
    "upstream source now returns and at how the Worker maps it — the app " +
    "renders this as a broken or partial chart, not as an error.",
  blocked:
    "The edge answered with 401, 403 or 429: it is refusing *this* " +
    "caller, which says nothing about whether the file exists. Look at " +
    "who is allowed to ask — bot protection, WAF and rate-limiting rules " +
    "on the zone, and the runner's address and User-Agent — before " +
    "looking at R2 or the producer. A file can be current while this " +
    "job is refused it.",
  unreachable:
    "The CDN did not serve the file, or served something that is not the " +
    "JSON it should be. Look at R2 and at the route before looking at the " +
    "producer.",
};

/** The failing rows, in table order. */
export function violations(results) {
  return results.filter((r) => r.findings.length > 0);
}

/**
 * A hash over which payload fails which check, in which mode.
 *
 * Deliberately not over the detail strings: those carry the measured age,
 * which differs every run and would defeat the deduplication it is here
 * to serve.
 */
export function fingerprint(results) {
  const failing = violations(results);
  if (failing.length === 0) return CLEAR_FINGERPRINT;
  const canonical = failing
    .flatMap((r) => r.findings.map((f) => `${r.key}|${f.mode}|${f.checkId}`))
    .sort()
    .join("\n");
  return createHash("sha256").update(canonical).digest("hex").slice(0, 16);
}

/**
 * True when every payload in the table failed in the same run.
 *
 * Five independent Workers do not stop together, so that shape points at
 * the path between the CDN and this job, not at the files. A table of
 * one cannot show a pattern and never reads as "all".
 */
export function everyPayloadFailed(results) {
  return results.length > 1 && violations(results).length === results.length;
}

/** Recover the fingerprint a previous run left in an issue or comment. */
export function readFingerprint(text) {
  if (typeof text !== "string") return null;
  const match = text.match(new RegExp(`<!-- ${MARKER}: ([0-9a-z]+) -->`));
  return match ? match[1] : null;
}

function marker(value) {
  return `<!-- ${MARKER}: ${value} -->`;
}

/**
 * The body of the issue, or of the comment that follows a change in what
 * is failing.
 *
 * `context.source` names where the payloads were read from, so a proof
 * run against the broken fixtures can never be mistaken for a real alarm.
 */
export function renderReport(results, now, context = {}) {
  const failing = violations(results);
  const healthy = results.filter((r) => r.findings.length === 0);
  const lines = [];

  if (context.source && context.source !== "live") {
    lines.push(
      `> **This is not a real alarm.** The run read from \`${context.source}\`, ` +
        "not from the CDN. It exists to prove that a violation reaches this " +
        "issue at all.",
      "",
    );
  }

  lines.push(
    `${failing.length} of ${results.length} published payloads failed their ` +
      `checks at ${now.toISOString()}.`,
    "",
  );

  if (everyPayloadFailed(results)) {
    const nothingArrived = failing.every((r) =>
      r.findings.every((f) => f.mode === "blocked" || f.mode === "unreachable"),
    );
    lines.push(
      "### Every payload failed at once",
      "",
      "The files come from independent Workers, and those do not stop " +
        "together. A failure across the whole table points at what they " +
        "share, not at any one producer. " +
        (nothingArrived
          ? "None of the files arrived, so look at the path between the " +
            "CDN and this job — the edge, its security rules, DNS, the " +
            "runner's network — before looking at the files."
          : "The files arrived and still fail, so the path works: look at " +
            "code every Worker shares (`workers/_shared/`, the last deploy) " +
            "and at the clock this job judges them by.") +
        " Read the rows below as one finding, not as many.",
      "",
    );
  }

  lines.push(
    "| Payload | Mode | What is wrong |",
    "|---|---|---|",
  );
  for (const row of failing) {
    for (const finding of row.findings) {
      lines.push(
        `| \`${row.path}\` | ${shortMode(finding.mode)} | ${finding.detail} |`,
      );
    }
  }
  lines.push("");

  for (const mode of MODES) {
    const keys = failing
      .filter((r) => r.findings.some((f) => f.mode === mode))
      .map((r) => `\`${r.key}\``);
    if (keys.length === 0) continue;
    lines.push(
      `### ${MODE_TITLE[mode]}`,
      "",
      `Affects ${keys.join(", ")}.`,
      "",
      MODE_NOTE[mode],
      "",
    );
  }

  if (healthy.length > 0) {
    lines.push(
      `Passing: ${healthy.map((r) => `\`${r.key}\``).join(", ")}.`,
      "",
    );
  }

  lines.push(
    "The thresholds are declared in `tools/cdn-watchdog/payloads.js`; that " +
      "file is the only place the published payloads are enumerated.",
    "",
    marker(fingerprint(results)),
  );
  return lines.join("\n");
}

/**
 * What is said when everything passes again.
 *
 * It does not close the issue. A watchdog that closes its own report
 * hides the outage from whoever was going to look into it.
 */
export function renderRecovery(results, now) {
  return [
    `All ${results.length} published payloads passed their checks at ` +
      `${now.toISOString()}.`,
    "",
    "Leaving this issue open on purpose: that the data is flowing again is " +
      "for a person to confirm, and the cause is still worth a look.",
    "",
    marker(CLEAR_FINGERPRINT),
  ].join("\n");
}

// === Remembering what was said ============================================

/**
 * What the issue already says, read from its body and comments.
 *
 * `posts` is the issue body followed by its comments, oldest first, each
 * as `{ body, createdAt }`. Posts without a fingerprint — a person's
 * comment — are skipped. Returns `null` when nothing carries one, or:
 *
 *   fingerprint  what the newest stamped post says
 *   since        when that fingerprint was first posted in the current
 *                unbroken run of it
 *   lastAt       when it was last posted (the report or a heartbeat)
 *   posts        how many stamped posts in a row carry it — 1 for the
 *                report alone, 2 after its first heartbeat, and so on
 *
 * This is the repeat count `lastFingerprint()` used to throw away: it is
 * read from the issue rather than kept anywhere, because a stateless job
 * has nowhere else to keep it.
 */
export function readHistory(posts) {
  const stamped = posts
    .map((p) => ({ value: readFingerprint(p.body), at: p.createdAt }))
    .filter((p) => p.value !== null);
  if (stamped.length === 0) return null;

  const last = stamped[stamped.length - 1];
  let first = stamped.length - 1;
  while (first > 0 && stamped[first - 1].value === last.value) first -= 1;

  return {
    fingerprint: last.value,
    since: new Date(stamped[first].at),
    lastAt: new Date(last.at),
    posts: stamped.length - first,
  };
}

/**
 * What this run posts, given what it found and what the issue says.
 *
 *   "none"      nothing to say: all clear and nothing open, or recovery
 *               already said
 *   "open"      failures and no open issue
 *   "report"    the set of failures changed — a full report
 *   "heartbeat" unchanged, and quiet for a day — a short sign of life
 *   "quiet"     unchanged, and said recently — log it, post nothing
 *   "recovery"  everything passes again on an issue that says otherwise
 *
 * `issueOpen` and `history` are separate because an issue the watchdog
 * opened carries a fingerprint in its body, but a person could have
 * edited it away; an open issue without history reports in full.
 */
export function decide({ failing, current, issueOpen, history, now }) {
  if (!issueOpen) return failing ? "open" : "none";
  if (!failing) {
    return history?.fingerprint === CLEAR_FINGERPRINT ? "none" : "recovery";
  }
  if (history === null || history.fingerprint !== current) return "report";
  const since = now.getTime() - history.lastAt.getTime();
  // An unreadable date must not turn into NaN and keep the issue quiet
  // for good; when in doubt, say something.
  if (Number.isNaN(since) || since >= HEARTBEAT_INTERVAL) return "heartbeat";
  return "quiet";
}

/**
 * The daily sign of life for an unchanged failure.
 *
 * Deliberately not the report again: the report is above, unchanged, and
 * repeating it would bury it. This says only what is new — that it is
 * still going, and for how long — and carries the same fingerprint, so
 * the next run still recognises the failure as unchanged.
 */
export function renderHeartbeat(results, now, history) {
  const failing = violations(results);
  const keys = failing
    .map(
      (r) =>
        `\`${r.key}\` (${[...new Set(r.findings.map((f) => shortMode(f.mode)))].join(", ")})`,
    )
    .join(", ");
  const sinceMs = history.since.getTime();
  const unchanged = Number.isNaN(sinceMs)
    ? "unchanged since the last report"
    : `unchanged since ${history.since.toISOString()} — ` +
      humanAge(now.getTime() - sinceMs);
  return [
    `Still failing at ${now.toISOString()}: the same ` +
      `${failing.length} of ${results.length} payloads, ${unchanged}.`,
    "",
    `Failing: ${keys}.`,
    "",
    "Nothing about *what* fails has changed, so the report above still " +
      "stands. This comment follows once a day while that is so; a new " +
      "report follows as soon as it changes.",
    "",
    marker(fingerprint(results)),
  ].join("\n");
}

/** One line for the job log and the step summary. */
export function renderLogLine(results, now) {
  const failing = violations(results);
  if (failing.length === 0) {
    return `${now.toISOString()} — all ${results.length} payloads pass.`;
  }
  const parts = failing.map(
    (r) => `${r.key}(${r.findings.map((f) => shortMode(f.mode)).join(",")})`,
  );
  const all = everyPayloadFailed(results) ? " — every payload at once" : "";
  return (
    `${now.toISOString()} — ${failing.length}/${results.length} failing` +
    `${all}: ${parts.join(" ")}`
  );
}

const SHORT_MODE = {
  stale: "stale",
  thin: "empty",
  malformed: "malformed",
  blocked: "blocked",
  unreachable: "unreachable",
};

function shortMode(mode) {
  return SHORT_MODE[mode] ?? mode;
}
