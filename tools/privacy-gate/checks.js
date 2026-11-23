// MIT License — Copyright (c) 2026 Lixold
//
// The three judgements of the privacy gate (#39). Each takes the content it
// judges as arguments and returns its findings; nothing here reads the
// filesystem, so every check can be shown to bite on a few lines of input.
//
// A finding is { check, file, line?, message }. No findings means pass.

import { scanSource } from "./source.js";

// ---------------------------------------------------------------------------
// 1. Hosts
// ---------------------------------------------------------------------------

const LABEL = "[a-z0-9](?:[a-z0-9-]*[a-z0-9])?";
const HOST = `${LABEL}(?:\\.${LABEL})+`;

/** A URL with a scheme, anywhere inside a literal. */
const SCHEME_URL = new RegExp(
  `(?:\\b(?:https?|wss?|ftp):|^)//(?:[^/@\\s\\u0000]*@)?(${HOST})`,
  "gi",
);

/** A literal that is a host and nothing else, optionally with a path. */
const WHOLE_HOST = new RegExp(`^(${HOST})(?::\\d+)?(?:/[^\\s]*)?$`, "i");

/** Code in front of a literal that makes the literal a host by position. */
const HOST_POSITION = /(?:\bUri\s*\.\s*(?:https?|wss?)\s*\(\s*|\bhost\s*:\s*)$/;

/**
 * Endings that make a bare dotted literal a file name rather than a host.
 * The list fails closed: a dotted literal whose ending is not here counts
 * as a host, so a host on an unusual TLD is caught and a new file type at
 * worst produces a finding that adds its extension here.
 */
const FILE_EXTENSIONS = new Set([
  "arb", "css", "csv", "dart", "gif", "html", "ico", "jpeg", "jpg", "js",
  "json", "md", "mjs", "cjs", "png", "svg", "toml", "ts", "ttf", "txt",
  "webp", "xml", "yaml", "yml", "otf", "woff", "woff2", "lock", "log",
]);

/**
 * Every host a source file names in a string literal.
 *
 * @param {string} text
 * @param {"dart" | "js"} lang
 * @returns {{ host: string, line: number }[]}
 */
export function hostsIn(text, lang) {
  const found = [];
  for (const literal of scanSource(text, lang).literals) {
    for (const match of literal.text.matchAll(SCHEME_URL)) {
      found.push({ host: match[1].toLowerCase(), line: literal.line });
    }
    const whole = WHOLE_HOST.exec(literal.text.trim());
    if (whole) {
      const host = whole[1].toLowerCase();
      const byPosition = HOST_POSITION.test(literal.before);
      const ending = host.split(".").at(-1);
      const looksLikeTld = /^[a-z]{2,}$/.test(ending);
      if (byPosition || (looksLikeTld && !FILE_EXTENSIONS.has(ending))) {
        found.push({ host, line: literal.line });
      }
    }
  }
  return found;
}

/**
 * The PRIVACY.md component a repository path belongs to, or null for a
 * path the host check does not cover.
 *
 * @param {string} path repository-relative, forward slashes
 */
export function componentOf(path) {
  if (path.startsWith("lib/")) return "app";
  const match = /^((?:workers|tools)\/[^/]+)\//.exec(path);
  return match ? match[1] : null;
}

/**
 * Whether PRIVACY.md lets [component] name [host].
 *
 * `workers/_shared` is code every Worker runs, so a host any Worker is
 * allowed to contact is allowed there too.
 */
function permitted(privacy, host, component) {
  const allowed = privacy.allowlist.some(
    (row) =>
      row.host === host &&
      (row.component === component ||
        (component === "workers/_shared" &&
          row.component.startsWith("workers/"))),
  );
  if (allowed) return true;
  return privacy.namedOnly.some(
    (row) => row.host === host && row.components.includes(component),
  );
}

/**
 * Check 1: every host in Dart and Worker sources appears in PRIVACY.md.
 *
 * @param {{ path: string, text: string, lang: "dart" | "js" }[]} files
 * @param {ReturnType<import("./privacy.js").parsePrivacy>} privacy
 */
export function checkHosts(files, privacy) {
  const findings = [];
  for (const file of files) {
    const component = componentOf(file.path);
    if (component === null) {
      findings.push({
        check: "hosts",
        file: file.path,
        message:
          "belongs to no PRIVACY.md component: sources live in lib/, in a " +
          "Worker directory under workers/ or in a tool under tools/.",
      });
      continue;
    }
    for (const { host, line } of hostsIn(file.text, file.lang)) {
      if (permitted(privacy, host, component)) continue;
      findings.push({
        check: "hosts",
        file: file.path,
        line,
        message:
          `\`${host}\` is not in the PRIVACY.md allowlist for ` +
          `\`${component}\`. Add a row there and an entry in ADR-0002 in ` +
          "the same pull request (CLAUDE.md §1), or list it under " +
          '"Named, never contacted" if nothing connects to it.',
      });
    }
  }
  return findings;
}

// ---------------------------------------------------------------------------
// 2. Packages
// ---------------------------------------------------------------------------

/**
 * Packages that exist to report about their users. Exact names; scoped npm
 * packages are covered by [BLOCKED_SCOPES].
 */
const BLOCKED_PACKAGES = new Set([
  // Dart / Flutter
  "firebase_analytics",
  "firebase_crashlytics",
  "firebase_performance",
  "firebase_in_app_messaging",
  "sentry",
  "sentry_flutter",
  "sentry_dio",
  "sentry_logging",
  "bugsnag_flutter",
  "mixpanel_flutter",
  "amplitude_flutter",
  "segment_analytics",
  "posthog_flutter",
  "datadog_flutter_plugin",
  "appcenter_analytics",
  "appcenter_crashes",
  "instabug_flutter",
  "newrelic_mobile",
  "rollbar_flutter",
  "matomo_tracker",
  "countly_flutter",
  "appsflyer_sdk",
  "adjust_sdk",
  "facebook_app_events",
  "google_mobile_ads",
  "applovin_max",
  "unity_ads_plugin",
  "flurry_analytics",
  "smartlook",
  "flutter_uxcam",
  "raygun4flutter",
  "onesignal_flutter",
  "flutter_branch_sdk",
  "appmetrica_plugin",
  "yandex_mobileads",
  "clarity_flutter",
  "statsig",
  "pendo_sdk",
  "embrace",
  "plausible_analytics",
  // npm
  "dd-trace",
  "newrelic",
  "rollbar",
  "logrocket",
  "mixpanel",
  "mixpanel-browser",
  "posthog-js",
  "posthog-node",
  "analytics-node",
  "bugsnag",
  "raygun",
  "honeybadger",
  "applicationinsights",
  "elastic-apm-node",
  "toucan-js",
]);

const BLOCKED_SCOPES = new Set([
  "@sentry",
  "@bugsnag",
  "@amplitude",
  "@segment",
  "@datadog",
  "@newrelic",
  "@posthog",
  "@mixpanel",
  "@honeybadger-io",
  "@opentelemetry",
  "@logrocket",
]);

/** Name fragments that mark a package as reporting, wherever they occur. */
const BLOCKED_FRAGMENTS = [
  "analytics",
  "telemetry",
  "crashlytics",
  "crashreport",
  "advertis",
];

/** Whole name tokens (split on anything not a letter or digit). */
const BLOCKED_TOKENS = new Set([
  "ads",
  "admob",
  "adsense",
  "adservices",
  "tracking",
  "tracker",
  "crash",
  "crashes",
  "sentry",
  "bugsnag",
  "mixpanel",
  "amplitude",
  "posthog",
  "datadog",
  "appcenter",
  "instabug",
  "newrelic",
  "rollbar",
  "logrocket",
  "matomo",
  "countly",
  "appsflyer",
  "flurry",
  "smartlook",
  "uxcam",
  "raygun",
  "honeybadger",
  "applovin",
  "ironsource",
  "chartboost",
  "adcolony",
  "vungle",
  "mopub",
  "inmobi",
  "fullstory",
  "hotjar",
  "onesignal",
  "appmetrica",
  "mobileads",
  "statsig",
  "pendo",
  "plausible",
]);

/**
 * Packages the heuristic flags that are not what it fears, each with the
 * reason it is safe. An entry is a reviewed decision, not a convenience:
 * it names one package exactly, never a pattern.
 *
 * @type {Map<string, string>}
 */
export const PACKAGE_EXCEPTIONS = new Map([
  [
    "leak_tracker",
    "Flutter SDK memory-leak detector for tests, pulled in by flutter_test; " +
      "it tracks object lifetimes in the test process and reports nowhere",
  ],
  [
    "leak_tracker_flutter_testing",
    "test harness half of leak_tracker, pulled in by flutter_test",
  ],
  [
    "leak_tracker_testing",
    "test harness half of leak_tracker, pulled in by flutter_test",
  ],
]);

/**
 * Why [name] is not allowed in a lock file, or null.
 * @param {string} name
 */
export function packageVerdict(name) {
  if (PACKAGE_EXCEPTIONS.has(name)) return null;
  const lower = name.toLowerCase();
  if (BLOCKED_PACKAGES.has(lower)) return "is on the blocklist";
  const scope = lower.startsWith("@") ? lower.split("/")[0] : null;
  if (scope && BLOCKED_SCOPES.has(scope)) {
    return `belongs to the blocked scope \`${scope}\``;
  }
  const fragment = BLOCKED_FRAGMENTS.find((f) => lower.includes(f));
  if (fragment) return `has \`${fragment}\` in its name`;
  const token = lower
    .split(/[^a-z0-9]+/)
    .find((t) => BLOCKED_TOKENS.has(t));
  if (token) return `has the name part \`${token}\``;
  return null;
}

/** Package names in a pubspec.lock. */
export function pubLockPackages(text) {
  const names = [];
  let inPackages = false;
  for (const line of text.split("\n")) {
    if (/^packages:\s*$/.test(line)) {
      inPackages = true;
      continue;
    }
    if (/^\S/.test(line)) inPackages = false;
    const match = inPackages && /^ {2}([A-Za-z0-9_]+):\s*$/.exec(line);
    if (match) names.push(match[1]);
  }
  return names;
}

/** Package names in a package-lock.json (lockfile v1 to v3). */
export function npmLockPackages(text) {
  const lock = JSON.parse(text);
  const names = new Set();
  for (const key of Object.keys(lock.packages ?? {})) {
    const match = /(?:^|\/)node_modules\/((?:@[^/]+\/)?[^/]+)$/.exec(key);
    if (match) names.add(match[1]);
  }
  for (const key of Object.keys(lock.dependencies ?? {})) names.add(key);
  return [...names];
}

/**
 * Check 2: no analytics, telemetry, crash-reporting or advertising package
 * in a lock file.
 *
 * @param {{ path: string, text: string }[]} locks
 */
export function checkPackages(locks) {
  const findings = [];
  for (const lock of locks) {
    const names = lock.path.endsWith("pubspec.lock")
      ? pubLockPackages(lock.text)
      : npmLockPackages(lock.text);
    for (const name of names) {
      const reason = packageVerdict(name);
      if (reason === null) continue;
      findings.push({
        check: "packages",
        file: lock.path,
        message:
          `\`${name}\` ${reason} — analytics, telemetry, crash-reporting ` +
          "and advertising packages are excluded by CLAUDE.md §1.",
      });
    }
  }
  return findings;
}

// ---------------------------------------------------------------------------
// 3. Persistence
// ---------------------------------------------------------------------------

/**
 * Storage packages the app must not depend on directly. Hive is the one
 * store, and it is judged by box name below. `path_provider` is on the list
 * even though `hive_ce_flutter` pulls it in: a transitive dependency is fine,
 * a direct one means the app picks its own paths to write to.
 */
const STORAGE_PACKAGES = new Set([
  "shared_preferences",
  "sqflite",
  "sqflite_common_ffi",
  "sqlite3",
  "sqlite3_flutter_libs",
  "drift",
  "moor",
  "floor",
  "isar",
  "isar_flutter_libs",
  "objectbox",
  "objectbox_flutter_libs",
  "realm",
  "sembast",
  "get_storage",
  "flutter_secure_storage",
  "hydrated_bloc",
  "path_provider",
  "flutter_cache_manager",
  "cached_network_image",
  "localstorage",
  "idb_shim",
]);

/** Imports that reach browser storage (localStorage, IndexedDB). */
const STORAGE_IMPORTS = ["dart:html", "dart:indexed_db", "package:web/"];

const HIVE_BOX_CALL =
  /\bHive\s*\.\s*(?:openBox|openLazyBox|box|lazyBox|boxExists|deleteBoxFromDisk|isBoxOpen)\s*(?:<[^()]*?>)?\s*\(\s*([^,)]*)/g;
const BOX_NAME_ASSIGNMENT = /\bboxName\s*=\s*([^;,\n]+)/g;
const HIVE_CALL_WITH_PATH =
  /\bHive\s*\.\s*(?:openBox|openLazyBox)\s*(?:<[^()]*?>)?\s*\([^;]*?\bpath\s*:/g;
const BOX_NAME_REFERENCE = /^(?:[A-Za-z_]\w*\.)?boxName$/;
const LITERAL_TOKEN = /^'#(\d+)'$/;

const FILE_APIS = [
  // `Link` is left out: url_launcher has a widget of that name.
  [/\b(?:File|Directory|RandomAccessFile)\s*\(/, "opens a file handle"],
  [
    /\.\s*(?:writeAsString|writeAsBytes|writeAsStringSync|writeAsBytesSync|openWrite)\s*\(/,
    "writes a file",
  ],
  [
    /\bget(?:ApplicationDocuments|ApplicationSupport|ApplicationCache|Temporary|Library|ExternalStorage|Downloads)Directory\s*\(/,
    "resolves a storage directory",
  ],
  [/\bHive\s*\.\s*init\s*\(/, "points Hive at a path of its own"],
  [/\bHive\s*\.\s*initFlutter\s*\(\s*[^\s)]/, "points Hive at a path of its own"],
  [/\bBoxCollection\s*\.\s*open\s*\(/, "opens a Hive box collection"],
];

function lineAt(skeleton, index) {
  return skeleton.slice(0, index).split("\n").length;
}

/** Direct dependency names under `dependencies:` in a pubspec.yaml. */
export function pubspecDependencies(text) {
  const names = [];
  let inDependencies = false;
  for (const line of text.split("\n")) {
    if (/^dependencies:\s*$/.test(line)) {
      inDependencies = true;
      continue;
    }
    if (/^\S/.test(line)) inDependencies = false;
    const match = inDependencies && /^ {2}([A-Za-z0-9_]+):/.exec(line);
    if (match) names.push(match[1]);
  }
  return names;
}

/**
 * Check 3: no persistence outside the boxes PRIVACY.md lists.
 *
 * @param {{ path: string, text: string, lang: "dart" | "js" }[]} files
 * @param {string} pubspec the content of pubspec.yaml
 * @param {ReturnType<import("./privacy.js").parsePrivacy>} privacy
 */
export function checkPersistence(files, pubspec, privacy) {
  const findings = [];
  const listed = new Set(privacy.boxes);
  const listedText = privacy.boxes.map((b) => `\`${b}\``).join(", ");

  for (const name of pubspecDependencies(pubspec)) {
    if (!STORAGE_PACKAGES.has(name)) continue;
    findings.push({
      check: "persistence",
      file: "pubspec.yaml",
      message:
        `\`${name}\` is a storage package. The app stores nothing outside ` +
        `the Hive boxes PRIVACY.md lists (${listedText}).`,
    });
  }

  for (const file of files) {
    if (file.lang !== "dart" || !file.path.startsWith("lib/")) continue;
    const { literals, skeleton } = scanSource(file.text, "dart");
    const report = (line, message) =>
      findings.push({ check: "persistence", file: file.path, line, message });

    for (const literal of literals) {
      if (!/\b(?:import|export)\s*$/.test(literal.before)) continue;
      const hit = STORAGE_IMPORTS.find((p) => literal.text.startsWith(p));
      const pkg = /^package:([a-z0-9_]+)\//.exec(literal.text)?.[1];
      if (hit || (pkg && STORAGE_PACKAGES.has(pkg))) {
        report(
          literal.line,
          `imports \`${literal.text}\`, a storage API outside Hive.`,
        );
      }
    }

    const judgeBoxArgument = (argument, index, what) => {
      const arg = argument.trim();
      const token = LITERAL_TOKEN.exec(arg);
      if (token) {
        const name = literals[Number(token[1])].text;
        if (!listed.has(name)) {
          report(
            lineAt(skeleton, index),
            `${what} \`${name}\`, which PRIVACY.md does not list ` +
              `(${listedText}). A new box is a new stored field: list it ` +
              'under "What stays on the device" in the same pull request.',
          );
        }
        return;
      }
      if (!BOX_NAME_REFERENCE.test(arg)) {
        const shown = arg.replace(
          /'#(\d+)'/g,
          (_, n) => `'${literals[Number(n)].text}'`,
        );
        report(
          lineAt(skeleton, index),
          `${what} \`${shown}\`, which is neither a listed name nor a ` +
            "`boxName` constant, so the gate cannot tell which box it is.",
        );
      }
    };

    for (const match of skeleton.matchAll(HIVE_BOX_CALL)) {
      judgeBoxArgument(match[1], match.index, "opens the Hive box");
    }
    for (const match of skeleton.matchAll(BOX_NAME_ASSIGNMENT)) {
      judgeBoxArgument(match[1], match.index, "declares the box name");
    }
    for (const match of skeleton.matchAll(HIVE_CALL_WITH_PATH)) {
      report(
        lineAt(skeleton, match.index),
        "opens a Hive box at a `path:` of its own, outside the sandbox " +
          "directory `Hive.initFlutter()` sets.",
      );
    }
    for (const [pattern, what] of FILE_APIS) {
      const global = new RegExp(pattern.source, "g");
      for (const match of skeleton.matchAll(global)) {
        report(
          lineAt(skeleton, match.index),
          `${what} (\`${match[0].trim()}\`). The app persists only through ` +
            "the Hive boxes PRIVACY.md lists.",
        );
      }
    }
  }
  return findings;
}
