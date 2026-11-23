// MIT License — Copyright (c) 2026 Lixold
//
// Unit tests for the pure release logic. Every case is hand-built input;
// nothing here reads git, the filesystem or the clock.

import { describe, it } from "node:test";
import { strict as assert } from "node:assert";

import {
  CHANGELOG_TITLE,
  GENERATED_NOTICE,
  NO_CHANGES,
  checkRelease,
  compareVersions,
  extractRelease,
  isNotable,
  parseCommit,
  parsePubspecVersion,
  releaseTags,
  renderChangelog,
  renderNotes,
  renderRelease,
  versionOfTag,
} from "./lib.js";

const commit = (subject, body = "") => parseCommit({ subject, body });

describe("parseCommit", () => {
  it("reads type, scope, description and the squash-merge PR number", () => {
    assert.deepEqual(commit("feat(cron-history): add a 30-day mean for volume24h (#181)"), {
      type: "feat",
      scope: "cron-history",
      breaking: false,
      description: "add a 30-day mean for volume24h",
      pr: 181,
    });
  });

  it("reads a subject without scope and without PR number", () => {
    assert.deepEqual(commit("fix: tolerate a missing pubDate"), {
      type: "fix",
      scope: null,
      breaking: false,
      description: "tolerate a missing pubDate",
      pr: null,
    });
  });

  it("keeps a parenthesis inside the description", () => {
    const parsed = commit("fix(price): read the high (all-time) correctly (#12)");
    assert.equal(parsed.description, "read the high (all-time) correctly");
    assert.equal(parsed.pr, 12);
  });

  it("marks `!` as breaking", () => {
    assert.equal(commit("feat(settings)!: drop the legacy box (#200)").breaking, true);
  });

  it("marks a BREAKING CHANGE footer as breaking, in either spelling", () => {
    assert.equal(commit("chore(hive): rename box", "Text.\n\nBREAKING CHANGE: cache is dropped").breaking, true);
    assert.equal(commit("chore(hive): rename box", "BREAKING-CHANGE: cache is dropped").breaking, true);
    assert.equal(commit("chore(hive): rename box", "mentions breaking change: in prose").breaking, false);
  });

  it("returns null for subjects that are not Conventional Commits", () => {
    assert.equal(commit("ci+refactor: Workers Lint, price backoff (#22)"), null);
    assert.equal(commit("Merge pull request #5 from somewhere"), null);
    assert.equal(commit("Feat(price): capitalised type"), null);
    assert.equal(commit("feat(price):missing space"), null);
  });
});

describe("isNotable", () => {
  it("keeps features, slices, fixes, performance and reverts", () => {
    for (const type of ["feat", "slice", "fix", "perf", "revert"]) {
      assert.equal(isNotable(commit(`${type}(x): y`)), true, type);
    }
  });

  it("leaves out changes no user of the app sees", () => {
    for (const type of ["chore", "ci", "docs", "test", "refactor", "style", "build"]) {
      assert.equal(isNotable(commit(`${type}(x): y`)), false, type);
    }
  });

  it("keeps any type once it is breaking", () => {
    assert.equal(isNotable(commit("chore(x)!: y")), true);
  });
});

describe("versions and tags", () => {
  it("orders versions numerically, not as text", () => {
    assert.ok(compareVersions("0.10.0", "0.9.0") > 0);
    assert.ok(compareVersions("1.0.0", "0.99.99") > 0);
    assert.equal(compareVersions("0.1.0", "0.1.0"), 0);
    assert.ok(compareVersions("0.1.1", "0.1.2") < 0);
  });

  it("rejects anything but MAJOR.MINOR.PATCH", () => {
    assert.throws(() => compareVersions("0.1", "0.1.0"));
    assert.throws(() => compareVersions("0.1.0-beta", "0.1.0"));
  });

  it("keeps release tags only, oldest first", () => {
    assert.deepEqual(releaseTags(["v0.10.0", "v0.2.0", "nightly", "v1.0", "v0.9.1", ""]), [
      { tag: "v0.2.0", version: "0.2.0" },
      { tag: "v0.9.1", version: "0.9.1" },
      { tag: "v0.10.0", version: "0.10.0" },
    ]);
  });

  it("reads the version of a release tag", () => {
    assert.equal(versionOfTag("v0.1.0"), "0.1.0");
    assert.throws(() => versionOfTag("0.1.0"));
    assert.throws(() => versionOfTag("v0.1.0-rc.1"));
  });

  it("reads version and build number from pubspec.yaml", () => {
    const pubspec = "name: bitcoin_dashboard\nversion: 0.1.0+1\nenvironment:\n";
    assert.deepEqual(parsePubspecVersion(pubspec), { version: "0.1.0", build: 1 });
  });

  it("requires a build number in pubspec.yaml", () => {
    assert.throws(() => parsePubspecVersion("version: 0.1.0\n"));
    assert.throws(() => parsePubspecVersion("name: x\n"));
  });
});

describe("renderRelease", () => {
  it("lists breaking changes first, then the sections in their fixed order", () => {
    const body = renderRelease([
      commit("fix(price): b (#3)"),
      commit("chore(ci): hidden (#4)"),
      commit("slice(network): a (#2)"),
      commit("feat(settings)!: c (#5)"),
      commit("perf: d"),
    ]);
    assert.equal(
      body,
      [
        "### Breaking changes",
        "",
        "- **settings:** c (#5)",
        "",
        "### Features",
        "",
        "- **network:** a (#2)",
        "- **settings:** c (#5)",
        "",
        "### Fixes",
        "",
        "- **price:** b (#3)",
        "",
        "### Performance",
        "",
        "- d",
      ].join("\n"),
    );
  });

  it("says so when a release has nothing user-visible", () => {
    assert.equal(renderRelease([commit("chore: tidy"), commit("docs: typo")]), NO_CHANGES);
    assert.equal(renderRelease([]), NO_CHANGES);
  });
});

describe("renderChangelog and extractRelease", () => {
  const file = renderChangelog([
    { version: "0.2.0", commits: [commit("feat(price): new (#9)")] },
    { version: "0.1.0", commits: [commit("fix(price): old (#1)")] },
  ]);

  it("starts with the title and the generated notice and ends with one newline", () => {
    assert.ok(file.startsWith(`${CHANGELOG_TITLE}\n\n${GENERATED_NOTICE}\n\n`));
    assert.ok(file.endsWith("(#1)\n"));
    assert.ok(!file.endsWith("\n\n"));
  });

  it("puts the newest release first", () => {
    assert.ok(file.indexOf("## 0.2.0") < file.indexOf("## 0.1.0"));
  });

  it("extracts one release without its heading and without its neighbour", () => {
    assert.equal(extractRelease(file, "0.2.0"), "### Features\n\n- **price:** new (#9)");
    assert.equal(extractRelease(file, "0.1.0"), "### Fixes\n\n- **price:** old (#1)");
  });

  it("does not take a version for a prefix of another", () => {
    assert.equal(extractRelease(file, "0.2"), null);
    assert.equal(extractRelease(file, "0.3.0"), null);
  });
});

describe("checkRelease", () => {
  const changelog = renderChangelog([{ version: "0.1.0", commits: [commit("feat: a")] }]);
  const pubspec = "version: 0.1.0+1\n";

  it("passes a tag that matches pubspec.yaml and has a section", () => {
    assert.deepEqual(checkRelease({ tag: "v0.1.0", pubspec, changelog }), []);
  });

  it("names a pubspec.yaml that declares another version", () => {
    const problems = checkRelease({ tag: "v0.1.0", pubspec: "version: 0.2.0+2\n", changelog });
    assert.equal(problems.length, 1);
    assert.match(problems[0], /does not match pubspec\.yaml, which declares 0\.2\.0\+2/);
  });

  it("names a changelog without a section for the tag", () => {
    const problems = checkRelease({ tag: "v0.1.0", pubspec, changelog: "# Changelog\n" });
    assert.deepEqual(problems, ['CHANGELOG.md has no "## 0.1.0" section']);
  });

  it("refuses a tag that is not a release tag", () => {
    assert.equal(checkRelease({ tag: "v0.1", pubspec, changelog }).length, 1);
  });
});

describe("renderNotes", () => {
  const notes = renderNotes({
    version: "0.1.0",
    section: "### Features\n\n- a",
    artifact: "bitcoin-dashboard-0.1.0-macos.zip",
    sha256: "a".repeat(64),
  });

  it("carries the changelog section", () => {
    assert.ok(notes.includes("## What's new in 0.1.0\n\n### Features\n\n- a"));
  });

  it("states plainly that the build is unsigned and how to open it anyway", () => {
    assert.match(notes, /not signed with an Apple Developer ID and not notarised/);
    assert.match(notes, /Open Anyway/);
    assert.match(notes, /xattr -dr com\.apple\.quarantine/);
  });

  it("names the artifact and its checksum", () => {
    assert.ok(notes.includes("bitcoin-dashboard-0.1.0-macos.zip.sha256"));
    assert.ok(notes.includes("a".repeat(64)));
  });
});
