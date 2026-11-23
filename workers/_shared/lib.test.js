// MIT License — Copyright (c) 2026 Lixold
//
// Unit tests for the shared helpers used by every Worker. Run via:
//
//   cd workers && npm test
//
// Uses the Node.js built-in test runner (stable since Node 20). No
// additional dev-dependency required.

import { afterEach, describe, it } from "node:test";
import { strict as assert } from "node:assert";

import {
  compileAlternation,
  countMatches,
  decodeEntities,
  fold,
  getJson,
  getText,
  isoUtcSeconds,
  roundTo,
  stripHtml,
  UPSTREAM_TIMEOUT_MS,
  withRetry,
} from "./lib.js";

describe("fold", () => {
  it("lowercases ASCII unchanged", () => {
    assert.equal(fold("Bitcoin"), "bitcoin");
  });

  it("strips diacritics from Latin combining marks", () => {
    // The classic German news-feed case: "Bärenmarkt" must match
    // diacritic-free lexicon entries like "barenmarkt".
    assert.equal(fold("Bärenmarkt"), "barenmarkt");
    assert.equal(fold("Rückgang"), "ruckgang");
    assert.equal(fold("Anstieg"), "anstieg");
  });

  it("works on non-Latin combining marks via \\p{M}", () => {
    // Tonemark accents stripped — important for future Asian-language
    // pipelines (Vietnamese, etc.). Plain Han / hiragana / hangul pass
    // through because they don't decompose under NFKD.
    assert.equal(fold("Bitcôin"), "bitcoin");
    // 中文 / 日本語 / 한국어 are not combining-mark-decorated and survive
    // unchanged. We only assert they don't throw and stay lowercase.
    assert.equal(fold("BITCOIN中文"), "bitcoin中文");
  });

  it("returns empty string on empty input", () => {
    assert.equal(fold(""), "");
  });
});

describe("compileAlternation", () => {
  it("matches whole words only — no prefix bleeding", () => {
    const alt = compileAlternation(["up", "rise"]);
    // Critical contract from the audit: `up` must not match `upgrade`.
    assert.equal(alt.test.test("network upgrade landed"), false);
    assert.equal(alt.test.test("price is up today"), true);
    assert.equal(alt.test.test("rise of bitcoin"), true);
    // `supply` must not match `up`.
    assert.equal(alt.test.test("circulating supply"), false);
  });

  it("matches case-insensitively via fold()", () => {
    const alt = compileAlternation(["Bullenmarkt"]);
    // Keywords are folded at compile time; haystack is also folded by
    // the news pipeline. We test the haystack-folded form.
    assert.equal(alt.test.test("der bullenmarkt geht weiter"), true);
  });

  it("supports multi-word keywords with word boundaries", () => {
    const alt = compileAlternation(["bitcoin core"]);
    assert.equal(alt.test.test("a bitcoin core release"), true);
    // Substring match across word break must not fire.
    assert.equal(alt.test.test("bitcoin-only core lib"), false);
  });

  it("exposes separate { test, count } so .test() never mutates state", () => {
    const alt = compileAlternation(["btc"]);
    // The test regex has no `g` flag, so consecutive .test() calls are
    // deterministic regardless of the count regex's lastIndex state.
    assert.equal(alt.test.test("btc dropped"), true);
    assert.equal(alt.test.test("btc dropped"), true);
    assert.equal(alt.test.test("btc dropped"), true);
  });

  it("counts via count regex without leaking lastIndex", () => {
    const alt = compileAlternation(["up", "down"]);
    assert.equal(countMatches(alt.count, "up up down"), 3);
    // Second call must reset lastIndex internally.
    assert.equal(countMatches(alt.count, "up"), 1);
  });

  it("escapes regex metacharacters in keywords", () => {
    // A naive implementation would let `.` match any character.
    const alt = compileAlternation(["a.b"]);
    assert.equal(alt.test.test("axb"), false);
    assert.equal(alt.test.test("a.b foo"), true);
  });
});

describe("countMatches", () => {
  it("returns 0 for no match", () => {
    const alt = compileAlternation(["xyz"]);
    assert.equal(countMatches(alt.count, "abc"), 0);
  });

  it("returns the total number of matches", () => {
    const alt = compileAlternation(["btc"]);
    assert.equal(countMatches(alt.count, "btc btc btc"), 3);
  });
});

describe("isoUtcSeconds", () => {
  it("emits the Python-compatible UTC offset suffix", () => {
    const d = new Date(Date.UTC(2026, 4, 13, 8, 0, 0, 123));
    // Native toISOString would emit `…Z` with millisecond precision; we
    // strip ms and replace the suffix to match the shape the Flutter
    // client originally consumed from the Python scripts.
    assert.equal(isoUtcSeconds(d), "2026-05-13T08:00:00+00:00");
  });
});

describe("roundTo", () => {
  it("rounds to the requested decimal precision", () => {
    assert.equal(roundTo(1.234567, 2), 1.23);
    assert.equal(roundTo(1.235, 2), 1.24);
  });

  it("handles integers", () => {
    assert.equal(roundTo(2, 4), 2);
  });
});

describe("decodeEntities", () => {
  it("decodes the standard XML entities", () => {
    assert.equal(decodeEntities("a &amp; b"), "a & b");
    assert.equal(decodeEntities("&lt;br&gt;"), "<br>");
  });

  it("decodes numeric character references", () => {
    assert.equal(decodeEntities("&#65;&#x42;"), "AB");
  });

  it("decodes German named entities used by some RSS feeds", () => {
    assert.equal(decodeEntities("B&auml;renmarkt"), "Bärenmarkt");
    assert.equal(decodeEntities("Stra&szlig;e"), "Straße");
  });

  it("keeps a reference to no valid character as written (#174)", () => {
    assert.equal(decodeEntities("a&#99999999;b"), "a&#99999999;b");
    assert.equal(decodeEntities("&#x110000;"), "&#x110000;");
    assert.equal(decodeEntities("&#0;&#xD800;&#57343;"), "&#0;&#xD800;&#57343;");
    assert.equal(decodeEntities("&#x10FFFF;"), "\u{10FFFF}");
  });

  it("passes unknown named entities through unchanged", () => {
    assert.equal(decodeEntities("&notarealentity;"), "&notarealentity;");
  });
});

describe("stripHtml", () => {
  it("removes simple tags and collapses whitespace", () => {
    assert.equal(stripHtml("<p>Hello   world</p>"), "Hello world");
  });

  it("decodes entities after stripping", () => {
    assert.equal(stripHtml("<p>5 &lt; 10</p>"), "5 < 10");
  });

  it("returns empty string for empty input", () => {
    assert.equal(stripHtml(""), "");
    assert.equal(stripHtml(null), "");
  });
});

describe("getJson / getText — timeout", () => {
  const realFetch = globalThis.fetch;
  afterEach(() => {
    globalThis.fetch = realFetch;
  });

  // A fetch that never answers and settles only when its signal fires —
  // which is what the real fetch does against a stalled upstream.
  function hangingFetch(calls) {
    return (url, init) => {
      calls.push({ url, init });
      return new Promise((_, reject) => {
        init.signal.addEventListener("abort", () => reject(init.signal.reason));
      });
    };
  }

  it("defaults to ten seconds", () => {
    assert.equal(UPSTREAM_TIMEOUT_MS, 10_000);
  });

  for (const [name, get] of [
    ["getJson", getJson],
    ["getText", getText],
  ]) {
    it(`${name} rejects a hanging request with a timeout error`, async () => {
      const calls = [];
      globalThis.fetch = hangingFetch(calls);
      await assert.rejects(
        get("https://slow.example/x", {}, { timeoutMs: 20 }),
        { message: "GET https://slow.example/x timed out after 20 ms" },
      );
      assert.equal(calls.length, 1, "a timeout is not retried");
      assert.ok(calls[0].init.signal instanceof AbortSignal);
    });

    it(`${name} times out a body that stalls after the headers`, async () => {
      globalThis.fetch = (url, init) => {
        // Headers arrive at once; the body never sends a byte and errors
        // only when the request's signal fires, as a real stream does.
        const body = new ReadableStream({
          start(controller) {
            init.signal.addEventListener("abort", () =>
              controller.error(init.signal.reason),
            );
          },
        });
        return Promise.resolve(new Response(body, { status: 200 }));
      };
      await assert.rejects(
        get("https://stall.example/x", {}, { timeoutMs: 20 }),
        { message: "GET https://stall.example/x timed out after 20 ms" },
      );
    });

    it(`${name} keeps the original error as cause`, async () => {
      const original = new TypeError("fetch failed");
      globalThis.fetch = () => Promise.reject(original);
      await assert.rejects(get("https://gone.example/x"), (err) => {
        assert.equal(err.message, "GET https://gone.example/x failed: fetch failed");
        assert.equal(err.cause, original);
        return true;
      });
    });

    it(`${name} passes a signal when no timeout is given`, async () => {
      let seen;
      globalThis.fetch = (url, init) => {
        seen = init;
        return Promise.resolve(new Response("{}", { status: 200 }));
      };
      await get("https://fast.example/x");
      assert.ok(seen.signal instanceof AbortSignal);
      assert.equal(seen.signal.aborted, false);
      assert.match(seen.headers["User-Agent"], /BitcoinDashboardBot/);
    });

    it(`${name} still throws on non-2xx`, async () => {
      globalThis.fetch = () =>
        Promise.resolve(new Response("", { status: 503 }));
      await assert.rejects(get("https://down.example/x"), {
        message: "GET https://down.example/x failed: HTTP 503",
      });
    });
  }
});

describe("withRetry", () => {
  // Records the waits instead of sleeping them.
  function fakeSleep(waits) {
    return (ms) => {
      waits.push(ms);
      return Promise.resolve();
    };
  }

  it("returns the first result without waiting", async () => {
    const waits = [];
    let calls = 0;
    const got = await withRetry(
      "t",
      async () => {
        calls++;
        return "ok";
      },
      { delaysMs: [30, 120], sleep: fakeSleep(waits) },
    );
    assert.equal(got, "ok");
    assert.equal(calls, 1);
    assert.deepEqual(waits, []);
  });

  it("recovers from a transient failure after the first delay", async () => {
    const waits = [];
    let calls = 0;
    const got = await withRetry(
      "t",
      async () => {
        calls++;
        if (calls === 1) throw new Error("HTTP 503");
        return "ok";
      },
      { delaysMs: [30, 120], sleep: fakeSleep(waits) },
    );
    assert.equal(got, "ok");
    assert.equal(calls, 2);
    assert.deepEqual(waits, [30]);
  });

  it("makes one attempt more than it has delays, then rethrows the last error", async () => {
    const waits = [];
    let calls = 0;
    await assert.rejects(
      withRetry(
        "t",
        async () => {
          calls++;
          throw new Error(`failure ${calls}`);
        },
        { delaysMs: [30, 120], sleep: fakeSleep(waits) },
      ),
      { message: "failure 3" },
    );
    assert.equal(calls, 3);
    assert.deepEqual(waits, [30, 120]);
  });

  it("makes a single attempt when no delays are given", async () => {
    let calls = 0;
    await assert.rejects(
      withRetry("t", async () => {
        calls++;
        throw new Error("once");
      }),
      { message: "once" },
    );
    assert.equal(calls, 1);
  });
});
