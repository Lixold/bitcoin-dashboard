import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import { parsePrivacy } from "./privacy.js";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

const doc = (allow, named, boxes) => `
<!-- allowlist:begin -->
| Host | Component | Purpose |
|---|---|---|
${allow}
<!-- allowlist:end -->

<!-- named-only:begin -->
| Host | Where | Why |
|---|---|---|
${named}
<!-- named-only:end -->

<!-- boxes:begin -->
| Box | What |
|---|---|
${boxes}
<!-- boxes:end -->
`;

test("parses the three blocks", () => {
  const parsed = parsePrivacy(
    doc(
      "| `api.example.com` | `app` | x |\n| `feed.example.org` | `workers/cron-a` | y |",
      "| `example.net` | `app`, `workers/_shared` | z |",
      "| `settings_v1` | prefs |",
    ),
  );
  assert.deepEqual(parsed, {
    allowlist: [
      { host: "api.example.com", component: "app" },
      { host: "feed.example.org", component: "workers/cron-a" },
    ],
    namedOnly: [
      { host: "example.net", components: ["app", "workers/_shared"] },
    ],
    boxes: ["settings_v1"],
  });
});

test("a missing block fails rather than reading as empty", () => {
  assert.throws(() => parsePrivacy("no blocks here"), /no allowlist block/);
});

test("a host with a scheme or a wildcard is rejected", () => {
  for (const cell of ["`https://a.example.com`", "`*.example.com`", "a.example.com"]) {
    assert.throws(
      () => parsePrivacy(doc(`| ${cell} | \`app\` | x |`, "", "")),
      /unparseable host/,
    );
  }
});

test("an unknown component is rejected", () => {
  assert.throws(
    () => parsePrivacy(doc("| `a.example.com` | `server` | x |", "", "")),
    /unparseable component/,
  );
});

test("the committed PRIVACY.md parses", () => {
  const parsed = parsePrivacy(readFileSync(join(ROOT, "PRIVACY.md"), "utf8"));
  assert.ok(parsed.allowlist.length > 0);
  assert.deepEqual(parsed.boxes, ["settings_v1", "cdn_cache_v1"]);
});
