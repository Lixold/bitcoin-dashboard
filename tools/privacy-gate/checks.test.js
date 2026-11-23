import { test, describe } from "node:test";
import assert from "node:assert/strict";

import {
  checkHosts,
  checkPackages,
  checkPersistence,
  componentOf,
  hostsIn,
  npmLockPackages,
  packageVerdict,
  pubLockPackages,
  pubspecDependencies,
} from "./checks.js";

const privacy = {
  allowlist: [
    { host: "api.example.com", component: "app" },
    { host: "feed.example.org", component: "workers/cron-a" },
  ],
  namedOnly: [{ host: "example.net", components: ["app", "workers/_shared"] }],
  boxes: ["settings_v1", "cdn_cache_v1"],
};

const dart = (path, text) => ({ path, text, lang: "dart" });
const js = (path, text) => ({ path, text, lang: "js" });

describe("hostsIn", () => {
  const hosts = (src, lang = "dart") => hostsIn(src, lang).map((h) => h.host);

  test("a URL with a scheme", () => {
    assert.deepEqual(hosts("const u = 'https://API.Example.com/v1';"), [
      "api.example.com",
    ]);
    assert.deepEqual(hosts("const u = 'wss://stream.example.io:443';"), [
      "stream.example.io",
    ]);
  });

  test("a bare host on a known TLD, with or without a path", () => {
    assert.deepEqual(hosts("const r = 'github.com/owner/repo';"), [
      "github.com",
    ]);
  });

  test("a bare host in a Uri.https or host: position on any TLD", () => {
    assert.deepEqual(hosts("Uri.https('svc.internal.zz', '/x');"), [
      "svc.internal.zz",
    ]);
    assert.deepEqual(hosts("DataSource(host: 'svc.zz')"), ["svc.zz"]);
  });

  test("file names are not hosts", () => {
    assert.deepEqual(
      hosts("f('history-1y.json'); g('assets/icon.svg'); h('0.1.0');"),
      [],
    );
  });

  test("a bare host on any other ending counts, so the list fails closed", () => {
    assert.deepEqual(hosts("const kHost = 'api.example.ru';"), [
      "api.example.ru",
    ]);
  });

  test("a protocol-relative URL", () => {
    assert.deepEqual(hosts("const u = '//cdn.example.com/a.js';"), [
      "cdn.example.com",
    ]);
  });

  test("JS: a host after a postfix ++ / is not hidden by a regex guess", () => {
    assert.deepEqual(
      hosts("let n = i++ / 2; const u = 'https://evil.example.com/x';", "js"),
      ["evil.example.com"],
    );
  });

  test("a host in a message is not a whole-literal host", () => {
    assert.deepEqual(hosts("throw 'example.com: bad payload';"), []);
  });

  test("comments are not code", () => {
    assert.deepEqual(hosts("// https://example.com\n/* evil.example.com */"), []);
  });
});

test("componentOf", () => {
  assert.equal(componentOf("lib/core/x.dart"), "app");
  assert.equal(componentOf("workers/cron-a/src/index.js"), "workers/cron-a");
  assert.equal(componentOf("workers/_shared/lib.js"), "workers/_shared");
  assert.equal(componentOf("tools/cdn-watchdog/run.js"), "tools/cdn-watchdog");
  assert.equal(componentOf("test/x_test.dart"), null);
});

describe("check 1 — hosts", () => {
  test("passes allowlisted and named-only hosts", () => {
    const findings = checkHosts(
      [
        dart("lib/a.dart", "const a = 'https://api.example.com/x';"),
        dart("lib/b.dart", "const ua = 'App (+https://example.net)';"),
        js("workers/cron-a/src/index.js", "fetch('https://feed.example.org/rss')"),
      ],
      privacy,
    );
    assert.deepEqual(findings, []);
  });

  test("fails a host that is not listed", () => {
    const findings = checkHosts(
      [dart("lib/a.dart", "\n\nconst a = 'https://collector.example.com';")],
      privacy,
    );
    assert.equal(findings.length, 1);
    assert.equal(findings[0].check, "hosts");
    assert.equal(findings[0].file, "lib/a.dart");
    assert.equal(findings[0].line, 3);
    assert.match(findings[0].message, /collector\.example\.com/);
  });

  test("a source outside every component fails rather than being skipped", () => {
    const findings = checkHosts(
      [js("workers/helper.js", "fetch('https://api.example.com')")],
      privacy,
    );
    assert.equal(findings.length, 1);
    assert.match(findings[0].message, /belongs to no PRIVACY\.md component/);
  });

  test("a host is allowed per component, not globally", () => {
    const findings = checkHosts(
      [js("workers/cron-b/src/index.js", "fetch('https://feed.example.org')")],
      privacy,
    );
    assert.equal(findings.length, 1);
    assert.match(findings[0].message, /workers\/cron-b/);
  });

  test("workers/_shared may name any Worker's host", () => {
    const findings = checkHosts(
      [js("workers/_shared/lib.js", "const u = 'https://feed.example.org';")],
      privacy,
    );
    assert.deepEqual(findings, []);
  });
});

describe("check 2 — packages", () => {
  test("blocklist, scopes and name heuristics", () => {
    assert.match(packageVerdict("sentry_flutter"), /blocklist/);
    assert.match(packageVerdict("@sentry/node"), /blocklist|scope/);
    assert.match(packageVerdict("@opentelemetry/api"), /scope/);
    assert.match(packageVerdict("my_analytics_bridge"), /analytics/);
    assert.match(packageVerdict("flutter_telemetry_kit"), /telemetry/);
    assert.match(packageVerdict("easy_ads_flutter"), /`ads`/);
    assert.match(packageVerdict("event-tracker"), /`tracker`/);
  });

  test("ordinary packages and listed exceptions pass", () => {
    assert.match(packageVerdict("onesignal_flutter"), /blocklist/);
    for (const name of ["dio", "hive", "fast-xml-parser", "threads", "leak_tracker"]) {
      assert.equal(packageVerdict(name), null, name);
    }
  });

  test("reads pubspec.lock", () => {
    const lock = [
      "packages:",
      "  dio:",
      '    dependency: "direct main"',
      "  sentry:",
      "    dependency: transitive",
      "sdks:",
      '  dart: ">=3.0.0"',
    ].join("\n");
    assert.deepEqual(pubLockPackages(lock), ["dio", "sentry"]);
  });

  test("reads package-lock.json v3 and v1", () => {
    const v3 = JSON.stringify({
      packages: {
        "": {},
        "node_modules/a": {},
        "node_modules/@s/b": {},
        "node_modules/a/node_modules/c": {},
      },
    });
    assert.deepEqual(npmLockPackages(v3).sort(), ["@s/b", "a", "c"]);
    assert.deepEqual(npmLockPackages(JSON.stringify({ dependencies: { d: {} } })), ["d"]);
  });

  test("fails a lock file with a blocked package", () => {
    const findings = checkPackages([
      { path: "pubspec.lock", text: "packages:\n  firebase_analytics:\n" },
      {
        path: "workers/package-lock.json",
        text: JSON.stringify({ packages: { "node_modules/posthog-node": {} } }),
      },
    ]);
    assert.deepEqual(
      findings.map((f) => [f.check, f.file]),
      [
        ["packages", "pubspec.lock"],
        ["packages", "workers/package-lock.json"],
      ],
    );
  });
});

describe("check 3 — persistence", () => {
  const pubspec = "dependencies:\n  hive_ce: ^2.24.0\n  hive_ce_flutter: ^2.3.4\n";
  const judge = (files, spec = pubspec) =>
    checkPersistence(files, spec, privacy);

  test("listed boxes through literals and boxName constants pass", () => {
    const findings = judge([
      dart(
        "lib/a.dart",
        `class A {
  static const String boxName = 'settings_v1';
  Box<String> get b => Hive.box<String>(boxName);
}
class B {
  static const String boxName = A.boxName;
  Future<void> o() => Hive.openBox<Map<String, dynamic>>(B.boxName);
}
Future<void> main() async {
  await Hive.initFlutter();
  await Hive.openBox<String>('cdn_cache_v1');
}`,
      ),
    ]);
    assert.deepEqual(findings, []);
  });

  test("an unlisted box fails", () => {
    const findings = judge([
      dart("lib/a.dart", "final b = Hive.openBox<String>('usage_v1');"),
      dart("lib/b.dart", "static const String boxName = 'events';"),
    ]);
    assert.equal(findings.length, 2);
    assert.match(findings[0].message, /usage_v1/);
    assert.match(findings[1].message, /events/);
  });

  test("a box at a path of its own fails, even when listed", () => {
    const findings = judge([
      dart(
        "lib/a.dart",
        "final b = Hive.openBox<String>('settings_v1', path: '/tmp');\n" +
          "final c = Hive.initFlutter('elsewhere');\n" +
          "final d = BoxCollection.open('x', {'a'});",
      ),
    ]);
    assert.deepEqual(findings.map((f) => f.line), [1, 2, 3]);
  });

  test("an untraceable box name prints the literal, not the skeleton", () => {
    const findings = judge([
      dart("lib/a.dart", "static const String boxName = 'a' + 'b';"),
    ]);
    assert.equal(findings.length, 1);
    assert.match(findings[0].message, /`'a' \+ 'b'`/);
  });

  test("a box name the gate cannot trace fails", () => {
    const findings = judge([
      dart("lib/a.dart", "final b = Hive.openBox<String>(name);"),
    ]);
    assert.equal(findings.length, 1);
    assert.match(findings[0].message, /cannot tell/);
  });

  test("a storage package as a direct dependency fails", () => {
    const findings = judge(
      [],
      `${pubspec}  shared_preferences: ^2.0.0\ndev_dependencies:\n  sqflite: any\n`,
    );
    assert.deepEqual(
      findings.map((f) => f.message.split(" ")[0]),
      ["`shared_preferences`"],
    );
  });

  test("storage imports and file writes fail", () => {
    const findings = judge([
      dart(
        "lib/a.dart",
        `import 'package:path_provider/path_provider.dart';
import 'dart:html';
void w() async {
  final dir = await getApplicationDocumentsDirectory();
  await File('\${dir.path}/x').writeAsString('y');
  Hive.init('/tmp');
}`,
      ),
    ]);
    assert.deepEqual(
      findings.map((f) => f.line),
      [1, 2, 5, 5, 4, 6],
    );
  });

  test("comments and tests are not judged", () => {
    const findings = judge([
      dart("lib/a.dart", "// File('x').writeAsString('y');"),
      dart("test/a_test.dart", "Hive.openBox('anything');"),
    ]);
    assert.deepEqual(findings, []);
  });

  test("reads only direct runtime dependencies from pubspec.yaml", () => {
    assert.deepEqual(
      pubspecDependencies(
        "name: x\ndependencies:\n  flutter:\n    sdk: flutter\n  dio: ^5.0.0\ndev_dependencies:\n  lints: any\n",
      ),
      ["flutter", "dio"],
    );
  });
});
