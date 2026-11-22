// MIT License — Copyright (c) 2026 Lixold
//
// A small lexer for Dart and JavaScript sources. It does not parse either
// language; it only knows enough to tell code, comments and string
// literals apart, which is all the gate needs:
//
//   * a host named in a comment is documentation, not a connection, so
//     comments are dropped;
//   * a host the code can reach sits in a string literal, so every literal
//     is returned with its line and the code just in front of it;
//   * calls such as `Hive.openBox(...)` are matched on the code with each
//     literal replaced by a numbered token, so a quote inside a literal can
//     never end a match early.

const IDENT = /[A-Za-z0-9_$]/;

/** Characters after which a `/` in JavaScript starts a regex literal. */
const REGEX_AFTER = "(,=:[!&|?{};+-*%<>~^";
const REGEX_AFTER_WORD =
  /\b(?:return|typeof|case|do|else|in|of|void|yield|await|delete|throw)$/;

/**
 * @typedef {object} Literal
 * @property {string} text   the literal's content; each interpolation is
 *                           replaced by U+0000 so it can never form part
 *                           of a host
 * @property {number} line   1-based line the literal starts on
 * @property {string} before up to 60 characters of skeleton in front of it
 */

/**
 * @param {string} text the source file
 * @param {"dart" | "js"} lang
 * @returns {{ literals: Literal[], skeleton: string }} `skeleton` is the
 *   code with comments removed and the n-th literal written as `'#n'`.
 */
export function scanSource(text, lang) {
  /** @type {Literal[]} */
  const literals = [];
  let skeleton = "";
  let i = 0;
  let line = 1;
  const n = text.length;

  function regexAllowed() {
    const prev = skeleton.trimEnd();
    if (prev === "") return true;
    if (prev.endsWith("++") || prev.endsWith("--")) return false;
    if (REGEX_AFTER.includes(prev.at(-1))) return true;
    return REGEX_AFTER_WORD.test(prev);
  }

  function skipRegex() {
    i++;
    let inClass = false;
    while (i < n) {
      const c = text[i];
      if (c === "\\") {
        i += 2;
        continue;
      }
      if (c === "\n") return;
      if (inClass) {
        if (c === "]") inClass = false;
      } else if (c === "[") {
        inClass = true;
      } else if (c === "/") {
        i++;
        while (i < n && /[a-z]/i.test(text[i])) i++;
        return;
      }
      i++;
    }
  }

  function skipBlockComment() {
    i += 2;
    let depth = 1;
    while (i < n && depth > 0) {
      if (text[i] === "\n") {
        line++;
        skeleton += "\n";
      }
      if (lang === "dart" && text.startsWith("/*", i)) {
        depth++;
        i += 2;
        continue;
      }
      if (text.startsWith("*/", i)) {
        depth--;
        i += 2;
        continue;
      }
      i++;
    }
  }

  function scanString(raw) {
    const quote = text[i];
    const triple = lang === "dart" && text.startsWith(quote.repeat(3), i);
    const multiline = triple || quote === "`";
    const interpolates = !raw && (lang === "dart" || quote === "`");
    const index = literals.length;
    /** @type {Literal} */
    const literal = { text: "", line, before: skeleton.slice(-60) };
    literals.push(literal);
    skeleton += `'#${index}'`;
    i += triple ? 3 : 1;

    let buf = "";
    while (i < n) {
      const c = text[i];
      if (c === "\n") {
        if (!multiline) break; // unterminated; let the code path count it
        line++;
        skeleton += "\n";
        buf += c;
        i++;
        continue;
      }
      if (!raw && c === "\\") {
        const next = text[i + 1] ?? "";
        if (next === "\n") {
          line++;
          skeleton += "\n";
        }
        buf += next;
        i += 2;
        continue;
      }
      if (triple ? text.startsWith(quote.repeat(3), i) : c === quote) {
        i += triple ? 3 : 1;
        break;
      }
      if (interpolates && c === "$" && text[i + 1] === "{") {
        i += 2;
        buf += "\u0000";
        skeleton += "${";
        scanCode(true);
        skeleton += "}";
        continue;
      }
      if (interpolates && lang === "dart" && c === "$") {
        // `$name` interpolation: the identifier is code, not text.
        buf += "\u0000";
        i++;
        while (i < n && /[A-Za-z0-9_]/.test(text[i])) i++;
        continue;
      }
      buf += c;
      i++;
    }
    literal.text = buf;
  }

  /** @param {boolean} inInterpolation stop at the `}` that closes it */
  function scanCode(inInterpolation) {
    let depth = 0;
    while (i < n) {
      const c = text[i];
      if (c === "\n") {
        line++;
        skeleton += c;
        i++;
        continue;
      }
      if (c === "/" && text[i + 1] === "/") {
        while (i < n && text[i] !== "\n") i++;
        continue;
      }
      if (c === "/" && text[i + 1] === "*") {
        skipBlockComment();
        continue;
      }
      if (inInterpolation) {
        if (c === "{") depth++;
        if (c === "}") {
          if (depth === 0) {
            i++;
            return;
          }
          depth--;
        }
      }
      if (c === '"' || c === "'" || (c === "`" && lang === "js")) {
        const raw =
          lang === "dart" &&
          text[i - 1] === "r" &&
          !(i > 1 && IDENT.test(text[i - 2]));
        if (raw) skeleton = skeleton.slice(0, -1);
        scanString(raw);
        continue;
      }
      if (lang === "js" && c === "/" && regexAllowed()) {
        skipRegex();
        skeleton += "/re/";
        continue;
      }
      skeleton += c;
      i++;
    }
  }

  scanCode(false);
  return { literals, skeleton };
}

/** @param {string} path */
export function languageOf(path) {
  if (path.endsWith(".dart")) return "dart";
  if (/\.(?:m|c)?js$|\.ts$/.test(path)) return "js";
  return null;
}
