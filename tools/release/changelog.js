// MIT License — Copyright (c) 2026 Lixold
//
// Generates CHANGELOG.md from the Conventional Commits on main (#50). The
// file is never typed: every section is the commits between two release
// tags, rendered by lib.js. The release workflow runs `--check` on the tag
// and refuses to build when the committed file differs from what the tags
// generate.
//
// Usage:
//   node tools/release/changelog.js --release
//       Prepare a release: write CHANGELOG.md with every tagged release
//       plus the commits since the last tag, under the version that
//       pubspec.yaml declares. Run in the release pull request, after the
//       version bump.
//   node tools/release/changelog.js --check
//       Exit 1 when CHANGELOG.md is not exactly what the release tags
//       generate. Run by the release workflow once the tag exists.
//   node tools/release/changelog.js
//       Rewrite CHANGELOG.md from the release tags alone.
//
//   --root=<path> runs against another checkout; the tests use it.
//
// Exit code: 0 on success, 1 when --check finds a difference, 2 when the
// tools cannot run (no git history, a version that does not move forward).
//
// The history must be complete: in a shallow clone the oldest release
// would silently lose its commits, so a shallow repository stops the run.

import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

import {
  compareVersions,
  parseCommit,
  parsePubspecVersion,
  releaseTags,
  renderChangelog,
} from "./lib.js";

const rootArg = process.argv.slice(2).find((a) => a.startsWith("--root="));
const ROOT =
  rootArg === undefined
    ? resolve(dirname(fileURLToPath(import.meta.url)), "..", "..")
    : resolve(rootArg.slice("--root=".length));
const CHANGELOG = join(ROOT, "CHANGELOG.md");
const PUBSPEC = join(ROOT, "pubspec.yaml");

// Unit and record separators: neither can occur in a commit message.
const FIELD = "\x1f";
const RECORD = "\x1e";

function git(...args) {
  return execFileSync("git", ["-C", ROOT, ...args], {
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
  });
}

/** The commits in `range`, newest first, as `{hash, subject, body}`. */
function commitsIn(range) {
  const out = git("log", "--no-merges", `--format=%H${FIELD}%s${FIELD}%b${RECORD}`, range);
  return out
    .split(RECORD)
    .map((r) => r.replace(/^\n/, ""))
    .filter((r) => r.length > 0)
    .map((r) => {
      const [hash, subject, body] = r.split(FIELD);
      return { hash, subject, body };
    });
}

/** Parses `raw`, reporting every subject that is not a Conventional Commit. */
function parseAll(raw, skipped) {
  const parsed = [];
  for (const commit of raw) {
    const result = parseCommit(commit);
    if (result === null) skipped.push(commit);
    else parsed.push(result);
  }
  return parsed;
}

function fail(message) {
  console.error(`changelog: ${message}`);
  process.exit(2);
}

/** Every release the tags describe, plus the pending one, newest first. */
function collect({ pending }) {
  if (git("rev-parse", "--is-shallow-repository").trim() === "true") {
    fail("the clone is shallow; fetch the full history (fetch-depth: 0) first");
  }
  const tags = releaseTags(git("tag", "--list", "v*").split("\n"));
  const skipped = [];
  const releases = [];
  let previous = null;
  for (const { tag, version } of tags) {
    const range = previous === null ? tag : `${previous}..${tag}`;
    releases.push({ version, commits: parseAll(commitsIn(range), skipped) });
    previous = tag;
  }
  if (pending !== null) {
    const last = tags.at(-1);
    if (last !== undefined && compareVersions(pending, last.version) <= 0) {
      fail(
        `pubspec.yaml declares ${pending}, which is not after the last release ${last.version}; ` +
          "bump the version first",
      );
    }
    const range = previous === null ? "HEAD" : `${previous}..HEAD`;
    releases.push({ version: pending, commits: parseAll(commitsIn(range), skipped) });
  }
  for (const commit of skipped) {
    console.error(
      `changelog: left out ${commit.hash.slice(0, 7)}, not a Conventional Commit: ${commit.subject}`,
    );
  }
  return releases.reverse();
}

const args = new Set(process.argv.slice(2).filter((a) => !a.startsWith("--root=")));
const unknown = [...args].filter((a) => a !== "--release" && a !== "--check");
if (unknown.length > 0 || (args.has("--release") && args.has("--check"))) {
  fail("usage: node tools/release/changelog.js [--release | --check]");
}

const pending = args.has("--release")
  ? parsePubspecVersion(readFileSync(PUBSPEC, "utf8")).version
  : null;
const generated = renderChangelog(collect({ pending }));

if (args.has("--check")) {
  let committed = "";
  try {
    committed = readFileSync(CHANGELOG, "utf8");
  } catch {
    // A missing file differs from anything generated; reported below.
  }
  if (committed !== generated) {
    console.error(
      "changelog: CHANGELOG.md is not what the release tags generate. " +
        "Regenerate it with `node tools/release/changelog.js --release` in the release " +
        "pull request, and tag the commit that pull request merged as.",
    );
    process.exit(1);
  }
  console.log("changelog: CHANGELOG.md matches the release tags");
} else {
  writeFileSync(CHANGELOG, generated);
  console.log(`changelog: wrote ${CHANGELOG}`);
}
