// MIT License — Copyright (c) 2026 Lixold
//
// Checks a release tag and writes the release notes for it (#50). The tag
// workflow calls it twice: once with the tag alone, before the build, so a
// tag that does not match pubspec.yaml or has no changelog section fails in
// seconds rather than after a macOS build; and once with the artifact and
// its checksum, to print the notes it drafts the release with.
//
// Usage:
//   node tools/release/notes.js --tag=v0.1.0
//   node tools/release/notes.js --tag=v0.1.0 --artifact=<file name> --sha256=<hex>
//
// Exit code: 0 when the tag is releasable (and the notes were printed), 1
// when it is not, 2 on wrong usage.

import { readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

import { checkRelease, extractRelease, renderNotes, versionOfTag } from "./lib.js";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..", "..");

const options = {};
for (const arg of process.argv.slice(2)) {
  const match = /^--(tag|artifact|sha256)=(.+)$/.exec(arg);
  if (match === null) {
    console.error(`notes: unknown argument ${arg}`);
    process.exit(2);
  }
  options[match[1]] = match[2];
}
if (options.tag === undefined || (options.artifact === undefined) !== (options.sha256 === undefined)) {
  console.error("usage: node tools/release/notes.js --tag=<vX.Y.Z> [--artifact=<name> --sha256=<hex>]");
  process.exit(2);
}

const changelog = readFileSync(join(ROOT, "CHANGELOG.md"), "utf8");
const problems = checkRelease({
  tag: options.tag,
  pubspec: readFileSync(join(ROOT, "pubspec.yaml"), "utf8"),
  changelog,
});
if (problems.length > 0) {
  for (const problem of problems) console.error(`notes: ${problem}`);
  process.exit(1);
}

if (options.artifact === undefined) {
  console.error(`notes: ${options.tag} is releasable`);
} else {
  if (!/^[0-9a-f]{64}$/.test(options.sha256)) {
    console.error("notes: --sha256 is not a SHA-256 hex digest");
    process.exit(2);
  }
  const version = versionOfTag(options.tag);
  process.stdout.write(
    renderNotes({
      version,
      section: extractRelease(changelog, version),
      artifact: options.artifact,
      sha256: options.sha256,
    }),
  );
}
