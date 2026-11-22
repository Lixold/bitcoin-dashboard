import { test } from "node:test";
import assert from "node:assert/strict";

import { languageOf, scanSource } from "./source.js";

const texts = (src, lang) => scanSource(src, lang).literals.map((l) => l.text);

test("drops line and block comments, keeps literals", () => {
  const src = `
// see https://comment.example.com
/* and https://block.example.com */
const a = 'https://code.example.com';
`;
  assert.deepEqual(texts(src, "dart"), ["https://code.example.com"]);
  assert.deepEqual(texts(src, "js"), ["https://code.example.com"]);
});

test("a // inside a literal is not a comment", () => {
  const src = `const a = "https://x.example.com"; // trailing`;
  assert.deepEqual(texts(src, "js"), ["https://x.example.com"]);
});

test("reports the line a literal starts on", () => {
  const src = "a\n/* one\ntwo */\nb = 'x';\n";
  assert.equal(scanSource(src, "dart").literals[0].line, 4);
});

test("Dart: triple-quoted, raw and interpolated strings", () => {
  const src = [
    "final a = '''multi",
    "line''';",
    "final b = r'C:\\path';",
    "final c = 'https://$host/x';",
    "final d = 'https://${cfg.host}/y';",
  ].join("\n");
  assert.deepEqual(texts(src, "dart"), [
    "multi\nline",
    "C:\\path",
    "https://\u0000/x",
    "https://\u0000/y",
  ]);
});

test("Dart: nested block comments", () => {
  const src = "/* a /* b */ 'hidden' */ final x = 'seen';";
  assert.deepEqual(texts(src, "dart"), ["seen"]);
});

test("JS: template literals with nested literals in interpolation", () => {
  const src = "const u = `https://${flag ? 'a.example.com' : `b`}/p`;";
  assert.deepEqual(texts(src, "js"), ["https://\u0000/p", "a.example.com", "b"]);
});

test("JS: a quote inside a regex literal does not open a string", () => {
  const src = `const re = /["']/g; const h = 'https://after.example.com';`;
  assert.deepEqual(texts(src, "js"), ["https://after.example.com"]);
});

test("JS: division is not a regex", () => {
  const src = `const x = a / b; const y = 'k'; const z = c / d;`;
  assert.deepEqual(texts(src, "js"), ["k"]);
});

test("skeleton replaces each literal by its index", () => {
  const { skeleton } = scanSource("Hive.box<String>('a'); f('b');", "dart");
  assert.equal(skeleton, "Hive.box<String>('#0'); f('#1');");
});

test("before carries the code in front of a literal", () => {
  const [lit] = scanSource("Uri.https( 'api.example.org', '/x')", "dart")
    .literals;
  assert.match(lit.before, /Uri\.https\( $/);
});

test("languageOf", () => {
  assert.equal(languageOf("lib/a.dart"), "dart");
  assert.equal(languageOf("workers/x/src/index.js"), "js");
  assert.equal(languageOf("tools/x/run.mjs"), "js");
  assert.equal(languageOf("README.md"), null);
});
