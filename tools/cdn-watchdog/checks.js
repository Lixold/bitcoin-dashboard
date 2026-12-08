// MIT License — Copyright (c) 2026 Lixold
//
// The watchdog's judgement, as pure functions. Nothing in this file
// fetches, writes, reads the clock or talks to GitHub — a payload and a
// `now` go in, a list of findings comes out. That is what makes both
// failure modes testable against a fixture instead of against the live
// CDN.
//
// A finding is `{ mode, checkId, detail }`. `mode` is one of the five
// the report speaks in:
//
//   "stale"       #43's failure mode 1 — the timestamp fell behind.
//   "thin"        #43's failure mode 2 — the timestamp is current and the
//                 content collapsed anyway.
//   "malformed"   #42 — the content is there, but not in the shape the
//                 app reads: a field changed type, or a time axis is out
//                 of order or outside the range the file claims.
//   "blocked"     #104 — the edge answered, and refused this caller:
//                 401, 403 or 429. The file may be perfectly healthy; the
//                 question is who is allowed to ask, not what is stored.
//   "unreachable" None of those: the file did not arrive, or did not
//                 parse. Kept apart because it asks for a different look
//                 — at the CDN, not at the Worker.

/** Walk a path like `["_meta", "fetchedAt"]`; `undefined` if any hop misses. */
export function at(payload, path) {
  let node = payload;
  for (const step of path) {
    if (node === null || node === undefined || typeof node !== "object") {
      return undefined;
    }
    node = node[step];
  }
  return node;
}

const show = (path) => path.join(".");

// === Age ===================================================================

/**
 * Age of a timestamp in milliseconds, or `null` if it is not a timestamp.
 *
 * The `null` is the point: a missing or unparseable value must not become
 * `NaN` and slip through the `>` comparison as healthy. Callers turn
 * `null` into a finding of its own.
 *
 * `anchor: "date"` marks a day-granular value (`fx-rates._meta.date`).
 * `Date.parse` reads a bare `YYYY-MM-DD` as midnight UTC, which is the
 * anchor `FX_SOURCE_MAX_AGE` is calibrated against — see payloads.js.
 */
export function ageMs(value, now) {
  if (typeof value !== "string") return null;
  const t = Date.parse(value);
  if (Number.isNaN(t)) return null;
  return now.getTime() - t;
}

/**
 * Run one payload's freshness rules.
 *
 * `watches` names what the rule is actually about — the Worker that
 * writes the file, or the upstream source behind it — because those two
 * questions have different answers and different fixes.
 */
export function checkFreshness(payload, rules, now) {
  const findings = [];
  for (const rule of rules) {
    const value = at(payload, rule.at);
    const age = ageMs(value, now);
    if (age === null) {
      findings.push({
        mode: "stale",
        checkId: `freshness:${show(rule.at)}`,
        detail:
          value === undefined
            ? `${show(rule.at)} is missing`
            : `${show(rule.at)} is not a timestamp: ${JSON.stringify(value)}`,
      });
      continue;
    }
    if (age > rule.maxAge) {
      findings.push({
        mode: "stale",
        checkId: `freshness:${show(rule.at)}`,
        detail:
          `${show(rule.at)} is ${humanAge(age)} old, over the ` +
          `${humanAge(rule.maxAge)} allowed for the ${rule.watches} ` +
          `(${value})`,
      });
    }
  }
  return findings;
}

/** Round an age to the largest unit that still reads precisely. */
export function humanAge(ms) {
  const minutes = ms / 60_000;
  if (Math.abs(minutes) < 90) return `${Math.round(minutes)} min`;
  const hours = minutes / 60;
  if (Math.abs(hours) < 48) return `${hours.toFixed(1)} h`;
  return `${(hours / 24).toFixed(1)} d`;
}

// === Volume check builders =================================================
//
// Each builder returns `(payload) => finding | null`. They are small on
// purpose: the configuration table stays readable, and each rule is
// unit-testable without a payload fixture around it.

/** The array at `path` carries at least `min` entries. */
export function minItems(path, min) {
  return (payload) => {
    const value = at(payload, path);
    if (!Array.isArray(value)) {
      return thin(`volume:${show(path)}`, `${show(path)} is not an array`);
    }
    if (value.length < min) {
      return thin(
        `volume:${show(path)}`,
        `${show(path)} carries ${value.length}, floor is ${min}`,
      );
    }
    return null;
  };
}

/**
 * Two arrays are exactly as long as each other.
 *
 * Separate from `minItems` because it catches something a floor cannot:
 * 288 timestamps against 287 prices passes any floor and renders as a
 * chart silently shifted against its own time axis.
 */
export function sameLength(pathA, pathB) {
  return (payload) => {
    const a = at(payload, pathA);
    const b = at(payload, pathB);
    const id = `volume:${show(pathA)}=${show(pathB)}`;
    if (!Array.isArray(a) || !Array.isArray(b)) {
      return thin(id, `${show(pathA)} and ${show(pathB)} are not both arrays`);
    }
    if (a.length !== b.length) {
      return thin(
        id,
        `${show(pathA)} has ${a.length} entries, ${show(pathB)} has ${b.length}`,
      );
    }
    return null;
  };
}

/** Every named path holds a value that is neither missing nor null. */
export function allPresent(paths) {
  return (payload) => {
    const missing = paths.filter((p) => {
      const v = at(payload, p);
      return v === undefined || v === null;
    });
    if (missing.length === 0) return null;
    return thin(
      `volume:present:${paths.map(show).join(",")}`,
      `null or missing: ${missing.map(show).join(", ")}`,
    );
  };
}

/**
 * The count a payload declares about itself matches what it carries.
 *
 * A mismatch is neither staleness nor thinness in the ordinary sense —
 * the producer wrote a header and a body that disagree. Two comparisons,
 * and it catches a corruption that neither the floor above nor the type
 * check below would see: both halves can be well-typed and still disagree.
 */
export function selfCount(arrayPath, declaredPath) {
  return (payload) => {
    const items = at(payload, arrayPath);
    const declared = at(payload, declaredPath);
    if (!Array.isArray(items) || typeof declared !== "number") return null;
    if (items.length !== declared) {
      return thin(
        `volume:selfcount:${show(arrayPath)}`,
        `${show(declaredPath)} says ${declared}, ${show(arrayPath)} carries ` +
          `${items.length}`,
      );
    }
    return null;
  };
}

/**
 * `fx-rates.json` is a square conversion matrix at the top level, one
 * object per currency, plus `_meta`.
 *
 * Four things have to hold together, and a missing one is invisible in
 * the app until some currency pair renders nothing: enough currencies,
 * the rows present are exactly the ones `_meta.currencies` announces
 * (the header-vs-body check the news files get from `selfCount`), every
 * row complete, and every self-rate 1.
 */
export function currencyMatrix(min) {
  const id = "volume:fx-matrix";
  return (payload) => {
    const declared = at(payload, ["_meta", "currencies"]);
    if (!Array.isArray(declared)) {
      return thin(id, "_meta.currencies is missing or not an array");
    }
    if (declared.length < min) {
      return thin(
        id,
        `_meta.currencies lists ${declared.length}, floor is ${min}`,
      );
    }

    const rows = Object.keys(payload).filter((k) => k !== "_meta");
    const announced = new Set(declared);
    const unannounced = rows.filter((r) => !announced.has(r));
    const absent = declared.filter((c) => !rows.includes(c));
    if (unannounced.length > 0 || absent.length > 0) {
      return thin(
        id,
        `_meta.currencies and the rows disagree — ` +
          `announced but absent: [${absent.join(", ")}], ` +
          `present but unannounced: [${unannounced.join(", ")}]`,
      );
    }

    for (const code of declared) {
      const row = payload[code];
      if (row === null || typeof row !== "object") {
        return thin(id, `row ${code} is not an object`);
      }
      const width = Object.keys(row).length;
      if (width !== declared.length) {
        return thin(
          id,
          `row ${code} has ${width} rates, expected ${declared.length}`,
        );
      }
      if (row[code] !== 1) {
        return thin(id, `${code}/${code} is ${row[code]}, expected 1`);
      }
    }
    return null;
  };
}

function thin(checkId, detail) {
  return { mode: "thin", checkId, detail };
}

// === Shape check builders ==================================================
//
// Same contract as the volume builders, plus `now` as a second argument
// for the one that needs it. They report in the fourth mode, "malformed":
// the file arrived on time and with content, and the app still cannot use
// it as published.

/**
 * The JSON type of a parsed value, in the words a field spec uses.
 *
 * `undefined` reads as "missing" and is treated like `null` wherever a
 * spec allows null — a Dart `json['x'] as num?` reads both the same way.
 */
export function jsonType(value) {
  if (value === undefined) return "missing";
  if (value === null) return "null";
  if (Array.isArray(value)) return "array";
  return typeof value; // "number" | "string" | "boolean" | "object"
}

/**
 * Every field the app reads holds the JSON type its Dart model expects.
 *
 * `specs` is a list of field specs:
 *
 *   { at: ["ath"], type: "number", nullable: true }
 *   { at: ["timestamps"], type: "array", nullable: true, items: { type: "number" } }
 *   { at: ["USD"], type: "object", values: { type: "number" } }
 *   { at: ["miningPools"], type: "array",
 *     items: { type: "object", fields: [{ at: ["name"], type: "string" }] } }
 *
 * `nullable` is true exactly where the model gives `null` a meaning; the
 * default is false. `items` describes every element of an array,
 * `values` every value of an object, `fields` named members of an
 * object. One finding per payload, naming every field that is off, so
 * the report row stays one row however many fields broke.
 */
export function fieldTypes(specs) {
  return (payload) => {
    const errors = [];
    for (const spec of specs) {
      collectTypeErrors(at(payload, spec.at), spec, show(spec.at), errors);
    }
    if (errors.length === 0) return null;
    return malformed("types", errors.join("; "));
  };
}

function collectTypeErrors(value, spec, label, errors) {
  const actual = jsonType(value);
  if (actual === "missing" || actual === "null") {
    if (!spec.nullable) errors.push(`${label}: expected ${spec.type}, got ${actual}`);
    return;
  }
  if (actual !== spec.type) {
    errors.push(`${label}: expected ${spec.type}, got ${actual}`);
    return;
  }
  if (spec.items) {
    collectMemberErrors(
      value.map((item, i) => [`${label}[${i}]`, item]),
      spec.items,
      label,
      value.length,
      errors,
    );
  }
  if (spec.values) {
    collectMemberErrors(
      Object.entries(value).map(([k, v]) => [`${label}.${k}`, v]),
      spec.values,
      label,
      Object.keys(value).length,
      errors,
    );
  }
  if (spec.fields) {
    for (const field of spec.fields) {
      collectTypeErrors(
        at(value, field.at),
        field,
        `${label}.${show(field.at)}`,
        errors,
      );
    }
  }
}

/**
 * The members of an array or object against one spec, folded into a
 * single error: a producer that starts writing prices as strings breaks
 * all 288 of them, and the report needs the first and the count, not 288
 * lines.
 */
function collectMemberErrors(members, spec, label, total, errors) {
  const bad = [];
  for (const [memberLabel, member] of members) {
    const own = [];
    collectTypeErrors(member, spec, memberLabel, own);
    if (own.length > 0) bad.push(own[0]);
  }
  if (bad.length === 0) return;
  errors.push(
    bad.length === 1
      ? bad[0]
      : `${bad[0]} (${bad.length} of ${total} in ${label})`,
  );
}

/**
 * A timestamp array — epoch milliseconds — is strictly ascending and lies
 * inside the window the file's range claims.
 *
 * `window` declares the window: `range` is the span the file claims;
 * `anchor` the path of the moment the producer read its source
 * (`fetchedAt`); `newestMaxAge` how far behind that moment the last point
 * may sit; `oldestSlack` how much further back than `anchor - range` the
 * first point may sit; `futureSlack` how far ahead of `now` any point may
 * sit. The values and the measurements behind them are in payloads.js.
 *
 * A series that claims no fixed span — `history-ALL.json` reaches back to
 * 2010 and grows — declares `startsBy` instead of `range` and
 * `oldestSlack`: the latest epoch millisecond its first point may carry.
 * Its finding is `order:…:start`. That bound is a date, not an age, so it
 * is read without the anchor.
 *
 * **The two "too old" bounds are measured against the anchor, the future
 * bound against `now`.** Measured against `now`, a Worker that merely
 * stopped would also read as malformed within the hour — the commonest
 * outage reported twice, the second time pointing at the wrong place.
 * Against the anchor, this check speaks only where freshness cannot: a
 * current `fetchedAt` over a series that stopped moving. Freshness holds
 * the anchor within its own window of `now`, so for a file that passes
 * freshness both bounds are bounds against `now` too. A missing or
 * unparseable anchor skips them; freshness already reports it.
 *
 * Reports the first of five failures it finds, in this order: not
 * ascending, in the future, starting too late, newest point too old,
 * oldest point too old.
 * Elements that are not numbers are the type check's to report; this
 * check steps back from an array that has any, rather than reading a
 * string as a moment.
 */
export function timeAxis(path, window) {
  const label = show(path);
  return (payload, now) => {
    const series = at(payload, path);
    if (!Array.isArray(series) || series.length === 0) return null;
    if (!series.every((t) => typeof t === "number" && Number.isFinite(t))) {
      return null;
    }

    for (let i = 1; i < series.length; i += 1) {
      if (series[i] <= series[i - 1]) {
        return malformed(
          `order:${label}:ascending`,
          `${label} is not strictly ascending: [${i - 1}] ` +
            `${iso(series[i - 1])}, [${i}] ${iso(series[i])}`,
        );
      }
    }

    const nowMs = now.getTime();
    const oldest = series[0];
    const newest = series[series.length - 1];

    if (newest > nowMs + window.futureSlack) {
      return malformed(
        `order:${label}:future`,
        `${label} ends ${humanAge(newest - nowMs)} in the future ` +
          `(${iso(newest)}), more than the ${humanAge(window.futureSlack)} ` +
          `clock skew allowed`,
      );
    }

    if (window.startsBy !== undefined && oldest > window.startsBy) {
      return malformed(
        `order:${label}:start`,
        `${label} starts ${iso(oldest)}, after ${iso(window.startsBy)}, ` +
          `the latest start the file may have`,
      );
    }

    const anchorValue = at(payload, window.anchor);
    const anchorMs =
      typeof anchorValue === "string" ? Date.parse(anchorValue) : Number.NaN;
    if (Number.isNaN(anchorMs)) return null;
    const anchorLabel = show(window.anchor);

    if (anchorMs - newest > window.newestMaxAge) {
      return malformed(
        `order:${label}:newest`,
        `${label} ends ${humanAge(anchorMs - newest)} before ${anchorLabel} ` +
          `(${iso(newest)}), over the ${humanAge(window.newestMaxAge)} its ` +
          `newest point may lag`,
      );
    }
    if (
      window.range !== undefined &&
      oldest < anchorMs - window.range - window.oldestSlack
    ) {
      return malformed(
        `order:${label}:oldest`,
        `${label} starts ${humanAge(anchorMs - oldest)} before ` +
          `${anchorLabel} (${iso(oldest)}), further back than the ` +
          `${humanAge(window.range)} the file claims plus ` +
          `${humanAge(window.oldestSlack)}`,
      );
    }
    return null;
  };
}

const iso = (ms) => new Date(ms).toISOString();

function malformed(checkId, detail) {
  return { mode: "malformed", checkId, detail };
}

// === Running the table =====================================================

/**
 * The HTTP statuses that mean "not allowed to ask" rather than "not
 * there": an authentication demand, a refusal (a bot challenge or a WAF
 * rule answers with 403), and a rate limit. #103 spent its first hours
 * looking at R2 because a 403 from Bot Fight Mode read as "unreachable".
 */
export const BLOCKED_STATUSES = Object.freeze([401, 403, 429]);

/**
 * Judge one fetched payload against its configuration row.
 *
 * `fetched` is what the fetch layer produced: either `{ ok: true, json }`
 * or `{ ok: false, reason, status? }`, where `status` is the HTTP status
 * of the last answer, absent when no answer came at all. A refused
 * request is reported as blocked, any other file that did not arrive as
 * unreachable, and nothing else — running volume checks against a
 * payload that is not there would only bury the one fact that matters.
 */
export function evaluatePayload(config, fetched, now) {
  if (!fetched.ok) {
    const mode = BLOCKED_STATUSES.includes(fetched.status)
      ? "blocked"
      : "unreachable";
    return [{ mode, checkId: "fetch", detail: fetched.reason }];
  }
  const findings = checkFreshness(fetched.json, config.freshness, now);
  for (const check of config.volume) {
    const finding = check(fetched.json, now);
    if (finding) findings.push(finding);
  }
  return findings;
}

/**
 * Judge the whole table. Returns one result per configured payload, in
 * table order, so the report reads the same way twice running.
 */
export function evaluateAll(configs, fetchedByKey, now) {
  return configs.map((config) => ({
    key: config.key,
    path: config.path,
    findings: evaluatePayload(
      config,
      fetchedByKey[config.key] ?? {
        ok: false,
        reason: "not fetched",
      },
      now,
    ),
  }));
}
