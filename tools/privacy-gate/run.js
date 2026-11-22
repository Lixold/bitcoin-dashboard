// MIT License — Copyright (c) 2026 Lixold
//
// The privacy gate's entry point (#39): read the repository, run the three
// checks in checks.js, print what they found, and exit non-zero when they
// found anything.
//
// Usage:
//   node tools/privacy-gate/run.js [--root=<path>]
//
// Exit code: 0 when every check passes, 1 when any finds a violation, 2
// when the gate cannot run: PRIVACY.md unparseable, a required lock file
// missing, or a source tree that holds no sources. A gate that read
// nothing must not be able to say PASS.
//
// What is read:
//   * hosts — every Dart file under lib/ and every JavaScript file under
//     workers/ and tools/, tests, fixtures, generated code and
//     node_modules excluded: a test names hosts it never contacts.
//   * packages — pubspec.lock and every package-lock.json under workers/
//     and tools/.
//   * persistence — pubspec.yaml and the Dart files under lib/.

import { existsSync, readdirSync, readFileSync } from "node:fs";
import { dirname, join, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

import { checkHosts, checkPackages, checkPersistence } from "./checks.js";
import { parsePrivacy } from "./privacy.js";
import { languageOf } from "./source.js";

const HERE = dirname(fileURLToPath(import.meta.url));

const SKIPPED_DIRS = new Set([
  "node_modules",
  "test",
  "tests",
  "fixtures",
  "generated",
  "build",
  ".dart_tool",
]);
const TEST_FILE = /(?:_test\.dart|\.test\.(?:m|c)?js|\.test\.ts)$/;

/** Lock files the package check must read; a missing one stops the gate. */
const REQUIRED_LOCKS = ["pubspec.lock", "workers/package-lock.json"];

/** Trees that must hold at least one source file. */
const SOURCE_TREES = ["lib", "workers", "tools"];

function walk(root, dir, visit) {
  if (!existsSync(dir)) return;
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      if (!SKIPPED_DIRS.has(entry.name)) walk(root, path, visit);
    } else if (entry.isFile()) {
      visit(relative(root, path).split(sep).join("/"));
    }
  }
}

/**
 * Runs all three checks against the repository at [root].
 *
 * @param {string} root
 * @returns {{ check: string, file: string, line?: number, message: string }[]}
 */
export function runGate(root) {
  const read = (path) => readFileSync(join(root, path), "utf8");
  const privacy = parsePrivacy(read("PRIVACY.md"));

  const sources = [];
  const locks = [];
  for (const top of SOURCE_TREES) {
    const before = sources.length;
    walk(root, join(root, top), (path) => {
      if (path.endsWith("/package-lock.json")) {
        locks.push({ path, text: read(path) });
        return;
      }
      const lang = languageOf(path);
      if (lang === null || TEST_FILE.test(path)) return;
      sources.push({ path, text: read(path), lang });
    });
    if (sources.length === before) {
      throw new Error(`${top}/ holds no Dart or JavaScript sources`);
    }
  }
  if (!existsSync(join(root, "pubspec.lock"))) {
    throw new Error("pubspec.lock is missing");
  }
  locks.unshift({ path: "pubspec.lock", text: read("pubspec.lock") });
  for (const lock of REQUIRED_LOCKS) {
    if (!locks.some((l) => l.path === lock)) {
      throw new Error(`${lock} is missing`);
    }
  }

  return [
    ...checkHosts(sources, privacy),
    ...checkPackages(locks),
    ...checkPersistence(sources, read("pubspec.yaml"), privacy),
  ];
}

const CHECKS = [
  ["hosts", "Every network host is in the PRIVACY.md allowlist"],
  ["packages", "No analytics, telemetry, crash-reporting or ads package"],
  ["persistence", "No persistence outside the listed Hive boxes"],
];

function main() {
  const rootArg = process.argv.find((a) => a.startsWith("--root="));
  const root = resolve(rootArg ? rootArg.slice(7) : join(HERE, "..", ".."));
  const annotate = process.env.GITHUB_ACTIONS === "true";

  let findings;
  try {
    findings = runGate(root);
  } catch (error) {
    console.error(`privacy gate could not run: ${error.message}`);
    process.exit(2);
  }

  for (const [check, title] of CHECKS) {
    const own = findings.filter((f) => f.check === check);
    console.log(`${own.length === 0 ? "PASS" : "FAIL"}  ${check}: ${title}`);
    for (const f of own) {
      const where = f.line ? `${f.file}:${f.line}` : f.file;
      console.log(`      ${where}  ${f.message}`);
      if (annotate) {
        const line = f.line ? `,line=${f.line}` : "";
        console.log(`::error file=${f.file}${line}::${f.message}`);
      }
    }
  }
  process.exit(findings.length === 0 ? 0 : 1);
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
