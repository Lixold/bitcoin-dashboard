// The gate against whole repository trees: the committed one passes, and
// each of the three checks fails on a copy of it that breaks exactly what
// that check guards (#39, "each of the three checks bites").

import { test, describe, before, after } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  appendFileSync,
  cpSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import { runGate } from "./run.js";

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, "..", "..");
const RUN = join(HERE, "run.js");

/** A copy of what the gate reads, in a fresh temporary directory. */
function copyRepository() {
  const dir = mkdtempSync(join(tmpdir(), "privacy-gate-"));
  for (const path of ["PRIVACY.md", "pubspec.yaml", "pubspec.lock", "lib"]) {
    cpSync(join(ROOT, path), join(dir, path), { recursive: true });
  }
  const skipNodeModules = (src) => !src.includes("node_modules");
  for (const path of ["workers", "tools"]) {
    cpSync(join(ROOT, path), join(dir, path), {
      recursive: true,
      filter: skipNodeModules,
    });
  }
  return dir;
}

function gate(dir) {
  return spawnSync(process.execPath, [RUN, `--root=${dir}`], {
    encoding: "utf8",
    env: { ...process.env, GITHUB_ACTIONS: "" },
  });
}

test("the committed repository passes every check", () => {
  assert.deepEqual(runGate(ROOT), []);
});

describe("each check bites", () => {
  let dir;
  before(() => {
    dir = copyRepository();
  });
  after(() => rmSync(dir, { recursive: true, force: true }));

  test("the copy itself passes", () => {
    const result = gate(dir);
    assert.equal(result.status, 0, result.stdout + result.stderr);
  });

  test("check 1: an unlisted host in the app", () => {
    const path = join(dir, "lib", "core", "beacon.dart");
    writeFileSync(
      path,
      "const String beacon = 'https://collect.example.com/v1/event';\n",
    );
    try {
      const result = gate(dir);
      assert.equal(result.status, 1);
      assert.match(result.stdout, /FAIL {2}hosts/);
      assert.match(result.stdout, /lib\/core\/beacon\.dart:1 {2}`collect\.example\.com`/);
      assert.match(result.stdout, /PASS {2}packages/);
      assert.match(result.stdout, /PASS {2}persistence/);
    } finally {
      rmSync(path);
    }
  });

  test("check 1: an unlisted host in a Worker", () => {
    const path = join(dir, "workers", "cron-history", "src", "index.js");
    const original = readFileSync(path, "utf8");
    appendFileSync(path, "\nawait fetch('https://ingest.example.io/log');\n");
    try {
      const result = gate(dir);
      assert.equal(result.status, 1);
      assert.match(result.stdout, /`ingest\.example\.io` is not in the PRIVACY\.md allowlist for `workers\/cron-history`/);
    } finally {
      writeFileSync(path, original);
    }
  });

  test("check 2: an analytics package in pubspec.lock", () => {
    const path = join(dir, "pubspec.lock");
    const original = readFileSync(path, "utf8");
    writeFileSync(
      path,
      original.replace(
        "packages:\n",
        'packages:\n  firebase_analytics:\n    dependency: "direct main"\n',
      ),
    );
    try {
      const result = gate(dir);
      assert.equal(result.status, 1);
      assert.match(result.stdout, /PASS {2}hosts/);
      assert.match(result.stdout, /FAIL {2}packages/);
      assert.match(result.stdout, /`firebase_analytics` is on the blocklist/);
      assert.match(result.stdout, /PASS {2}persistence/);
    } finally {
      writeFileSync(path, original);
    }
  });

  test("check 2: a crash reporter in workers/package-lock.json", () => {
    const path = join(dir, "workers", "package-lock.json");
    const original = readFileSync(path, "utf8");
    const lock = JSON.parse(original);
    lock.packages["node_modules/@sentry/cloudflare"] = { version: "9.0.0" };
    writeFileSync(path, JSON.stringify(lock));
    try {
      const result = gate(dir);
      assert.equal(result.status, 1);
      assert.match(result.stdout, /`@sentry\/cloudflare`/);
    } finally {
      writeFileSync(path, original);
    }
  });

  test("check 3: a box PRIVACY.md does not list", () => {
    const path = join(dir, "lib", "core", "usage_log.dart");
    writeFileSync(
      path,
      "import 'package:hive/hive.dart';\n\n" +
        "Future<Box<String>> open() => Hive.openBox<String>('usage_v1');\n",
    );
    try {
      const result = gate(dir);
      assert.equal(result.status, 1);
      assert.match(result.stdout, /PASS {2}hosts/);
      assert.match(result.stdout, /PASS {2}packages/);
      assert.match(result.stdout, /FAIL {2}persistence/);
      assert.match(result.stdout, /lib\/core\/usage_log\.dart:3 .*`usage_v1`/);
    } finally {
      rmSync(path);
    }
  });

  test("check 3: a storage package next to Hive", () => {
    const path = join(dir, "pubspec.yaml");
    const original = readFileSync(path, "utf8");
    writeFileSync(
      path,
      original.replace("  hive_ce: ", "  shared_preferences: ^2.5.0\n  hive_ce: "),
    );
    try {
      const result = gate(dir);
      assert.equal(result.status, 1);
      assert.match(result.stdout, /pubspec\.yaml {2}`shared_preferences` is a storage package/);
    } finally {
      writeFileSync(path, original);
    }
  });

  test("a missing Workers lock file stops the gate instead of passing it", () => {
    const path = join(dir, "workers", "package-lock.json");
    const original = readFileSync(path, "utf8");
    rmSync(path);
    try {
      const result = gate(dir);
      assert.equal(result.status, 2);
      assert.match(result.stderr, /workers\/package-lock\.json is missing/);
    } finally {
      writeFileSync(path, original);
    }
  });

  test("an empty source tree stops the gate instead of passing it", () => {
    const empty = mkdtempSync(join(tmpdir(), "privacy-gate-empty-"));
    try {
      for (const path of ["PRIVACY.md", "pubspec.yaml", "pubspec.lock"]) {
        cpSync(join(ROOT, path), join(empty, path));
      }
      const result = gate(empty);
      assert.equal(result.status, 2);
      assert.match(result.stderr, /lib\/ holds no Dart or JavaScript sources/);
    } finally {
      rmSync(empty, { recursive: true, force: true });
    }
  });

  test("an unparseable PRIVACY.md stops the gate instead of passing it", () => {
    const path = join(dir, "PRIVACY.md");
    const original = readFileSync(path, "utf8");
    writeFileSync(path, original.replace("<!-- allowlist:end -->", ""));
    try {
      const result = gate(dir);
      assert.equal(result.status, 2);
      assert.match(result.stderr, /no allowlist block/);
    } finally {
      writeFileSync(path, original);
    }
  });
});
