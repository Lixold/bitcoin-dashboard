// MIT License — Copyright (c) 2026 Lixold
//
// End-to-end tests of changelog.js against a throwaway git repository in a
// temporary directory: the release path as the maintainer walks it —
// bump, `--release`, tag, `--check` — and the ways it is refused. Offline;
// the only process started is git.

import { after, before, describe, it } from "node:test";
import { strict as assert } from "node:assert";
import { execFileSync, spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const SCRIPT = join(dirname(fileURLToPath(import.meta.url)), "changelog.js");

let repo;

const git = (...args) =>
  execFileSync("git", ["-C", repo, ...args], {
    encoding: "utf8",
    env: {
      ...process.env,
      GIT_AUTHOR_NAME: "test",
      GIT_AUTHOR_EMAIL: "test@example.invalid",
      GIT_COMMITTER_NAME: "test",
      GIT_COMMITTER_EMAIL: "test@example.invalid",
    },
  });

const commit = (message) => git("commit", "--allow-empty", "-q", "-m", message);

const setVersion = (version) => {
  writeFileSync(join(repo, "pubspec.yaml"), `name: app\nversion: ${version}\n`);
  git("add", "pubspec.yaml");
};

const run = (...args) =>
  spawnSync(process.execPath, [SCRIPT, `--root=${repo}`, ...args], { encoding: "utf8" });

const changelog = () => readFileSync(join(repo, "CHANGELOG.md"), "utf8");

describe("changelog.js", () => {
  before(() => {
    repo = mkdtempSync(join(tmpdir(), "release-tools-"));
    git("init", "-q", "-b", "main");
    setVersion("0.1.0+1");
    commit("feat(price): first feature (#1)");
    commit("ci+refactor: not conventional (#2)");
    commit("chore(ci): invisible (#3)");
  });

  after(() => rmSync(repo, { recursive: true, force: true }));

  it("prepares the first release from the whole history", () => {
    const result = run("--release");
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stderr, /left out [0-9a-f]{7}, not a Conventional Commit: ci\+refactor/);
    const file = changelog();
    assert.match(file, /## 0\.1\.0\n\n### Features\n\n- \*\*price:\*\* first feature \(#1\)\n$/);
    assert.ok(!file.includes("invisible"));
  });

  it("fails --check while the release is not tagged", () => {
    assert.equal(run("--check").status, 1);
  });

  it("passes --check once the commit carrying the changelog is tagged", () => {
    git("add", "CHANGELOG.md");
    commit("chore(release): 0.1.0 (#4)");
    git("tag", "v0.1.0");
    const result = run("--check");
    assert.equal(result.status, 0, result.stderr);
  });

  it("fails --check after a hand edit", () => {
    const original = changelog();
    writeFileSync(join(repo, "CHANGELOG.md"), original.replace("first feature", "edited"));
    assert.equal(run("--check").status, 1);
    writeFileSync(join(repo, "CHANGELOG.md"), original);
  });

  it("refuses --release while pubspec.yaml still declares the released version", () => {
    commit("fix(price): a fix (#5)");
    const result = run("--release");
    assert.equal(result.status, 2);
    assert.match(result.stderr, /declares 0\.1\.0, which is not after the last release 0\.1\.0/);
  });

  it("puts the commits since the last tag under the bumped version, above the old one", () => {
    setVersion("0.1.1+2");
    commit("chore(release): bump");
    const result = run("--release");
    assert.equal(result.status, 0, result.stderr);
    const file = changelog();
    assert.ok(file.indexOf("## 0.1.1") < file.indexOf("## 0.1.0"));
    assert.match(file, /## 0\.1\.1\n\n### Fixes\n\n- \*\*price:\*\* a fix \(#5\)\n\n## 0\.1\.0/);
  });

  it("refuses a shallow clone", () => {
    const shallow = mkdtempSync(join(tmpdir(), "release-tools-shallow-"));
    try {
      execFileSync("git", ["clone", "-q", "--depth=1", `file://${repo}`, shallow]);
      const result = spawnSync(process.execPath, [SCRIPT, `--root=${shallow}`, "--check"], {
        encoding: "utf8",
      });
      assert.equal(result.status, 2);
      assert.match(result.stderr, /shallow/);
    } finally {
      rmSync(shallow, { recursive: true, force: true });
    }
  });

  it("rejects unknown arguments", () => {
    assert.equal(run("--publish").status, 2);
    assert.equal(run("--release", "--check").status, 2);
  });
});
