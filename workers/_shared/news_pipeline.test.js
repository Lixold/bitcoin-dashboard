// MIT License — Copyright (c) 2026 Lixold
//
// Unit tests for the news-pipeline XML parser. Exercises the RSS / Atom
// branches plus the malformed-input fallback. The classifier and the R2
// upload path are not covered here; they're integration-level concerns
// best left to a deploy-time smoke test. `runNewsPipeline` is exercised
// for its failure isolation — one feed that never answers must not hold
// back the others (#130) — and for the Bitcoin keyword filter on whole
// words with the feed footer stripped (#131). The fill rule (#175) is
// tested as the pure `selectNews` against a fixed `now`, and once through
// `runNewsPipeline` for what it reads from the feeds and de-duplicates.

import { afterEach, describe, it, mock } from "node:test";
import { strict as assert } from "node:assert";

import {
  asText,
  atomLinkHref,
  cleanDescription,
  cleanTitle,
  isAllowedArticleUrl,
  isBitcoinItem,
  MAX_AGE_MS,
  maskSourceName,
  MIN_ITEMS,
  parseDate,
  parseFeed,
  rssLink,
  runNewsPipeline,
  selectNews,
  stripFeedFooter,
  WINDOW_MS,
} from "./news_pipeline.js";

describe("parseFeed — RSS", () => {
  it("extracts a single item with CDATA-wrapped title and description", () => {
    const xml = `<?xml version="1.0"?>
<rss>
  <channel>
    <item>
      <title><![CDATA[BTC up 5%]]></title>
      <link>https://example.org/btc-up</link>
      <description><![CDATA[Bitcoin gained 5% overnight.]]></description>
      <pubDate>Wed, 13 May 2026 08:00:00 +0000</pubDate>
    </item>
  </channel>
</rss>`;
    const out = parseFeed(xml);
    assert.equal(out.length, 1);
    assert.equal(out[0].title, "BTC up 5%");
    assert.equal(out[0].url, "https://example.org/btc-up");
    assert.equal(out[0].description, "Bitcoin gained 5% overnight.");
    assert.ok(out[0].publishedAt instanceof Date);
    assert.equal(out[0].publishedAt.toISOString(), "2026-05-13T08:00:00.000Z");
  });

  it("prefers content:encoded over description when both are present", () => {
    const xml = `<?xml version="1.0"?>
<rss xmlns:content="http://purl.org/rss/1.0/modules/content/">
  <channel>
    <item>
      <title>Lightning upgrade</title>
      <link>https://example.org/lightning</link>
      <description>Short summary.</description>
      <content:encoded>Full article body in HTML.</content:encoded>
      <pubDate>Wed, 13 May 2026 09:00:00 +0000</pubDate>
    </item>
  </channel>
</rss>`;
    const out = parseFeed(xml);
    assert.equal(out.length, 1);
    // The pipeline's getDescription chain reads content:encoded first,
    // which is the canonical "full body" field in RSS 2.0.
    assert.match(out[0].description, /Full article body/);
  });

  it("returns multiple items in source order", () => {
    const xml = `<?xml version="1.0"?>
<rss><channel>
  <item><title>First</title><link>https://example.org/1</link><pubDate>Wed, 13 May 2026 07:00:00 +0000</pubDate></item>
  <item><title>Second</title><link>https://example.org/2</link><pubDate>Wed, 13 May 2026 08:00:00 +0000</pubDate></item>
  <item><title>Third</title><link>https://example.org/3</link><pubDate>Wed, 13 May 2026 09:00:00 +0000</pubDate></item>
</channel></rss>`;
    const out = parseFeed(xml);
    assert.equal(out.length, 3);
    assert.deepEqual(out.map((x) => x.title), ["First", "Second", "Third"]);
  });
});

describe("parseFeed — Atom", () => {
  it("extracts an entry with rel=alternate link picked over rel=self", () => {
    const xml = `<?xml version="1.0"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <title>Lightning upgrade</title>
    <link rel="self" href="https://example.org/feed"/>
    <link rel="alternate" href="https://example.org/lightning"/>
    <summary>A new Lightning protocol upgrade.</summary>
    <published>2026-05-13T09:00:00Z</published>
  </entry>
</feed>`;
    const out = parseFeed(xml);
    assert.equal(out.length, 1);
    assert.equal(out[0].title, "Lightning upgrade");
    assert.equal(out[0].url, "https://example.org/lightning");
    assert.equal(out[0].description, "A new Lightning protocol upgrade.");
  });

  it("falls back to summary when content is missing, and vice versa", () => {
    const xmlContent = `<?xml version="1.0"?>
<feed>
  <entry>
    <title>Entry</title>
    <link rel="alternate" href="https://example.org/x"/>
    <content>Body via content.</content>
    <published>2026-05-13T09:00:00Z</published>
  </entry>
</feed>`;
    const out = parseFeed(xmlContent);
    assert.equal(out[0].description, "Body via content.");
  });
});

describe("parseFeed — robustness", () => {
  it("returns empty array on totally malformed XML", () => {
    assert.deepEqual(parseFeed("<not actually xml"), []);
    assert.deepEqual(parseFeed(""), []);
  });

  it("returns empty array when no items or entries are present", () => {
    const xml = `<?xml version="1.0"?>
<rss><channel><title>Empty feed</title></channel></rss>`;
    assert.deepEqual(parseFeed(xml), []);
  });

  it("survives an item with no title/url — caller filters them out", () => {
    const xml = `<?xml version="1.0"?>
<rss><channel>
  <item>
    <pubDate>Wed, 13 May 2026 08:00:00 +0000</pubDate>
  </item>
</channel></rss>`;
    const out = parseFeed(xml);
    // parseFeed itself does not drop items — that's the caller's job.
    // It only asserts that the parser doesn't crash on missing fields.
    assert.equal(out.length, 1);
    assert.equal(out[0].title, "");
    assert.equal(out[0].url, "");
  });
});

describe("rssLink", () => {
  it("returns a plain string verbatim", () => {
    assert.equal(rssLink("https://example.org"), "https://example.org");
  });

  it("returns the first non-empty string from an array (parser-coerced shape)", () => {
    // Because the XMLParser is configured with isArray for `link`, RSS
    // links arrive here as single-element string arrays.
    assert.equal(rssLink(["https://example.org/article"]), "https://example.org/article");
  });

  it("handles Atom-style link smuggled into RSS via atomLinkHref", () => {
    const links = [
      { "@_rel": "self", "@_href": "https://example.org/feed" },
      { "@_rel": "alternate", "@_href": "https://example.org/article" },
    ];
    assert.equal(rssLink(links), "https://example.org/article");
  });

  it("returns empty string for null / undefined / unexpected shape", () => {
    assert.equal(rssLink(null), "");
    assert.equal(rssLink(undefined), "");
    assert.equal(rssLink(42), "");
  });
});

describe("atomLinkHref", () => {
  it("prefers rel=alternate over rel=self", () => {
    const links = [
      { "@_rel": "self", "@_href": "https://feed" },
      { "@_rel": "alternate", "@_href": "https://article" },
    ];
    assert.equal(atomLinkHref(links), "https://article");
  });

  it("accepts an entry without rel as if it were alternate", () => {
    const links = [{ "@_href": "https://article" }];
    assert.equal(atomLinkHref(links), "https://article");
  });

  it("falls back to the first href if no alternate is present", () => {
    const links = [
      { "@_rel": "self", "@_href": "https://feed" },
      { "@_rel": "enclosure", "@_href": "https://image" },
    ];
    assert.equal(atomLinkHref(links), "https://feed");
  });

  it("returns empty string for empty / non-array input", () => {
    assert.equal(atomLinkHref([]), "");
    assert.equal(atomLinkHref(undefined), "");
  });
});

describe("asText", () => {
  it("returns strings unchanged", () => {
    assert.equal(asText("hello"), "hello");
  });

  it("extracts #text from an object wrapper", () => {
    assert.equal(asText({ "#text": "wrapped", "@_attr": "x" }), "wrapped");
  });

  it("stringifies numbers and booleans for safety", () => {
    assert.equal(asText(42), "42");
    assert.equal(asText(true), "true");
  });

  it("returns empty string for nil and unexpected shape", () => {
    assert.equal(asText(null), "");
    assert.equal(asText(undefined), "");
    assert.equal(asText({}), "");
  });
});

describe("parseDate", () => {
  it("parses RFC 822 dates (RSS)", () => {
    const d = parseDate("Wed, 13 May 2026 08:00:00 +0000");
    assert.ok(d instanceof Date);
    assert.equal(d.toISOString(), "2026-05-13T08:00:00.000Z");
  });

  it("parses ISO-8601 (Atom)", () => {
    const d = parseDate("2026-05-13T09:00:00Z");
    assert.equal(d.toISOString(), "2026-05-13T09:00:00.000Z");
  });

  it("returns null on invalid input", () => {
    assert.equal(parseDate(""), null);
    assert.equal(parseDate(null), null);
    assert.equal(parseDate("nope"), null);
  });
});

describe("isAllowedArticleUrl", () => {
  it("accepts an absolute https URL", () => {
    assert.equal(isAllowedArticleUrl("https://example.org/btc-up"), true);
    assert.equal(
      isAllowedArticleUrl("https://www.coindesk.com/a?outputType=xml#top"),
      true,
    );
  });

  it("accepts the scheme in any letter case", () => {
    assert.equal(isAllowedArticleUrl("HTTPS://example.org/a"), true);
  });

  it("refuses javascript: in any letter case", () => {
    assert.equal(isAllowedArticleUrl("javascript:alert(1)"), false);
    assert.equal(isAllowedArticleUrl("JavaScript:alert(1)"), false);
  });

  it("refuses file:, intent:, data: and custom schemes", () => {
    assert.equal(isAllowedArticleUrl("file:///etc/passwd"), false);
    assert.equal(
      isAllowedArticleUrl("intent://scan/#Intent;scheme=zxing;end"),
      false,
    );
    assert.equal(isAllowedArticleUrl("data:text/html,<b>x</b>"), false);
    assert.equal(isAllowedArticleUrl("bitcoin:bc1qexample"), false);
  });

  it("refuses plain http rather than upgrading it", () => {
    assert.equal(isAllowedArticleUrl("http://example.org/a"), false);
  });

  it("refuses relative links", () => {
    assert.equal(isAllowedArticleUrl("/2026/05/btc-up"), false);
    assert.equal(isAllowedArticleUrl("btc-up.html"), false);
    assert.equal(isAllowedArticleUrl("//example.org/a"), false);
  });

  it("refuses https forms the WHATWG parser would repair", () => {
    assert.equal(isAllowedArticleUrl("https:example.org"), false);
    assert.equal(isAllowedArticleUrl("https:/example.org"), false);
    assert.equal(isAllowedArticleUrl("https:\\\\example.org/a"), false);
    assert.equal(isAllowedArticleUrl("https://exam\nple.org/a"), false);
    assert.equal(isAllowedArticleUrl("https://exam\tple.org/a"), false);
    assert.equal(isAllowedArticleUrl(" https://example.org/a"), false);
  });

  it("refuses malformed and non-string input", () => {
    assert.equal(isAllowedArticleUrl("https://"), false);
    assert.equal(isAllowedArticleUrl("https://exa mple.org/"), false);
    assert.equal(isAllowedArticleUrl(""), false);
    assert.equal(isAllowedArticleUrl(undefined), false);
    assert.equal(isAllowedArticleUrl(null), false);
  });
});

describe("runNewsPipeline — a feed that never answers", () => {
  const realFetch = globalThis.fetch;
  afterEach(() => {
    globalThis.fetch = realFetch;
    mock.restoreAll();
  });

  // Built relative to now on purpose: the pipeline drops items older than
  // 72 h against the wall clock, and this test is about the timeout, not
  // about the age cut-off.
  const rss = () => `<?xml version="1.0"?>
<rss version="2.0"><channel><title>Fast</title>
<item>
  <title>Bitcoin holds steady</title>
  <link>https://fast.example/a</link>
  <pubDate>${new Date(Date.now() - 60_000).toUTCString()}</pubDate>
  <description>BTC news.</description>
</item>
</channel></rss>`;

  // The test's own limit turns a regression — a request sent without a
  // signal hangs forever — into a failure instead of a stalled suite.
  it("times the hanging feed out and still publishes the others", { timeout: 2_000 }, async () => {
    globalThis.fetch = (url, init) => {
      if (url.startsWith("https://limited.example/")) {
        return Promise.resolve(new Response("", { status: 429 }));
      }
      if (url.startsWith("https://slow.example/")) {
        // Like a real fetch against a publisher that accepted the
        // connection and went quiet: settles only when the signal fires.
        // Without a signal it never settles at all.
        return new Promise((_, reject) => {
          init?.signal?.addEventListener("abort", () =>
            reject(init.signal.reason),
          );
        });
      }
      return Promise.resolve(new Response(rss(), { status: 200 }));
    };

    const warn = mock.method(console, "warn", () => {});
    const error = mock.method(console, "error", () => {});
    mock.method(console, "log", () => {});

    const uploads = [];
    const env = {
      BUCKET: {
        put: async (key, body) => {
          uploads.push({ key, body: JSON.parse(body) });
        },
      },
    };

    const payload = await runNewsPipeline(
      {
        lang: "en",
        feeds: [
          ["Slow", "https://slow.example/rss"],
          ["Limited", "https://limited.example/rss"],
          ["Fast", "https://fast.example/rss"],
        ],
        lexicon: { positive: [], negative: [], tags: {} },
        timeoutMs: 50,
      },
      env,
    );

    assert.deepEqual(payload._meta.validatedFeeds, ["Fast"]);
    assert.equal(payload.news.length, 1);
    assert.equal(payload.news[0].source, "Fast");
    assert.equal(uploads.length, 1);
    assert.equal(uploads[0].key, "data/news-en.json");

    // A timeout is a failure of that feed and logs as one; a 429 is the
    // publisher's policy and stays a warning under the shared message.
    const errors = error.mock.calls.map((c) => c.arguments[0]);
    const warnings = warn.mock.calls.map((c) => c.arguments[0]);
    assert.deepEqual(errors, [
      "[en] Slow FAIL: GET https://slow.example/rss timed out after 50 ms",
    ]);
    assert.deepEqual(warnings, [
      "[en] Limited FAIL: GET https://limited.example/rss failed: HTTP 429",
    ]);
  });
});

describe("stripFeedFooter", () => {
  it("removes the English WordPress footer", () => {
    assert.equal(
      stripFeedFooter(
        "Ethereum ETF approved. The post Ethereum ETF approved appeared first on NewsBTC.",
      ),
      "Ethereum ETF approved.",
    );
  });

  it("removes the German WordPress footer", () => {
    assert.equal(
      stripFeedFooter(
        "Solana-Rally geht weiter. Der Beitrag Solana-Rally erschien zuerst auf BTC-ECHO.",
      ),
      "Solana-Rally geht weiter.",
    );
  });

  it("cuts only from the footer's own opening, not from an earlier 'The post'", () => {
    assert.equal(
      stripFeedFooter(
        "The post-halving market cooled. The post Bitcoin cools appeared first on NewsBTC.",
      ),
      "The post-halving market cooled.",
    );
  });

  it("matches the phrases in any letter case", () => {
    assert.equal(
      stripFeedFooter("Body. THE POST Title APPEARED FIRST ON NewsBTC."),
      "Body.",
    );
  });

  it("leaves text without a footer unchanged", () => {
    const text = "Bitcoin climbs as the post office accepts BTC.";
    assert.equal(stripFeedFooter(text), text);
    assert.equal(stripFeedFooter(""), "");
  });
});

describe("isBitcoinItem", () => {
  // The two cases verified in #131: before the fix both passed, on the
  // publisher's name in the footer alone.
  it("drops an off-topic item whose footer names NewsBTC", () => {
    const description = stripFeedFooter(
      "Ethereum ETF approved. The post Ethereum ETF approved appeared first on NewsBTC.",
    );
    assert.equal(isBitcoinItem("Ethereum ETF approved", description), false);
  });

  it("drops an off-topic item whose footer names BTC-ECHO", () => {
    const description = stripFeedFooter(
      "Solana-Rally geht weiter. Der Beitrag Solana-Rally erschien zuerst auf BTC-ECHO.",
    );
    assert.equal(isBitcoinItem("Solana-Rally", description), false);
  });

  it("does not read btc inside a longer word", () => {
    assert.equal(isBitcoinItem("NewsBTC weekly digest", ""), false);
  });

  it("keeps BTC, Bitcoin and their plural and compound forms", () => {
    assert.equal(isBitcoinItem("BTC breaks resistance", ""), true);
    assert.equal(isBitcoinItem("Bitcoin holds steady", ""), true);
    assert.equal(isBitcoinItem("Der Bitcoin-Kurs rutscht", ""), true);
    assert.equal(isBitcoinItem("BTC/USD hits a new high", ""), true);
    assert.equal(isBitcoinItem("Treasury buys more bitcoins", ""), true);
    assert.equal(isBitcoinItem("Stacking satoshis", ""), true);
  });

  it("matches in the description and after folding", () => {
    assert.equal(isBitcoinItem("Markets today", "BITCOIN leads the gains."), true);
  });

  it("keeps the Lightning Network in its English and German spellings", () => {
    assert.equal(isBitcoinItem("Lightning Network capacity grows", ""), true);
    assert.equal(isBitcoinItem("Neuer Rekord im Lightning-Network", ""), true);
    assert.equal(isBitcoinItem("Kapazität im Lightning-Netzwerk wächst", ""), true);
  });

  it("drops a bare lightning, and keeps lightning beside a Bitcoin term", () => {
    assert.equal(isBitcoinItem("Lightning strikes delay flights", ""), false);
    assert.equal(isBitcoinItem("Lightning payments for bitcoin", ""), true);
  });
});

describe("maskSourceName", () => {
  it("blanks every occurrence of the folded source name", () => {
    assert.equal(
      maskSourceName("BTC-ECHO-Analyse: btc-echo meint", "BTC-ECHO"),
      " -analyse:   meint",
    );
  });

  it("matches the name literally, not as a pattern", () => {
    assert.equal(maskSourceName("bitcoinblogXde", "BitcoinBlog.de"), "bitcoinblogxde");
    assert.equal(maskSourceName("Neu auf BitcoinBlog.de", "BitcoinBlog.de"), "neu auf  ");
  });

  it("masks a name broken across a line or a double space", () => {
    assert.equal(maskSourceName("Bitcoin\nMagazine on ETH", "Bitcoin Magazine"), "  on eth");
    assert.equal(maskSourceName("Bitcoin  Magazine on ETH", "Bitcoin Magazine"), "  on eth");
  });

  it("folds without masking when no source is given", () => {
    assert.equal(maskSourceName("Bärenmarkt BTC", ""), "barenmarkt btc");
    assert.equal(maskSourceName("Bärenmarkt BTC", undefined), "barenmarkt btc");
  });
});

describe("isBitcoinItem — publisher names (#150)", () => {
  it("drops an item that reads btc only in the BTC-ECHO name", () => {
    assert.equal(isBitcoinItem("BTC-ECHO-Analyse zu Solana", "", "BTC-ECHO"), false);
    assert.equal(
      isBitcoinItem("Solana im Fokus", "Laut BTC-ECHO steigt SOL.", "BTC-ECHO"),
      false,
    );
  });

  it("drops a Bitcoin Magazine item that names Bitcoin only as the magazine", () => {
    assert.equal(
      isBitcoinItem(
        "Ethereum upgrade explained",
        "Bitcoin Magazine looks at the Ethereum roadmap.",
        "Bitcoin Magazine",
      ),
      false,
    );
  });

  it("keeps an item from either feed with a Bitcoin term of its own", () => {
    assert.equal(isBitcoinItem("BTC-ECHO-Analyse zum Bitcoin-Kurs", "", "BTC-ECHO"), true);
    assert.equal(isBitcoinItem("BTC fällt unter 60.000 USD", "", "BTC-ECHO"), true);
    assert.equal(
      isBitcoinItem(
        "Miners sell into strength",
        "Bitcoin Magazine reports that bitcoin miners sold 2,000 BTC.",
        "Bitcoin Magazine",
      ),
      true,
    );
  });

  it("keeps the item's own Bitcoin term beside the masked name", () => {
    assert.equal(
      isBitcoinItem("Bitcoin Magazine: bitcoin hits a record", "", "Bitcoin Magazine"),
      true,
    );
  });

  it("masks only the feed's own name, not other publishers'", () => {
    assert.equal(isBitcoinItem("BTC-ECHO-Analyse zu Solana", "", "Blocktrainer"), true);
  });
});

describe("runNewsPipeline — Bitcoin keyword filter", () => {
  const realFetch = globalThis.fetch;
  afterEach(() => {
    globalThis.fetch = realFetch;
    mock.restoreAll();
  });

  // Built relative to now for the same reason as above: the age cut-off
  // reads the wall clock, and this test is about the filter.
  const item = (title, link, description) => `
<item>
  <title>${title}</title>
  <link>${link}</link>
  <pubDate>${new Date(Date.now() - 60_000).toUTCString()}</pubDate>
  <description><![CDATA[${description}]]></description>
</item>`;

  it("ships only Bitcoin items, without their footer", async () => {
    const rss = `<?xml version="1.0"?>
<rss version="2.0"><channel><title>NewsBTC</title>
${item(
  "Ethereum ETF approved",
  "https://www.newsbtc.com/a",
  "<p>The ETF goes live.</p><p>The post <a>Ethereum ETF approved</a> appeared first on <a>NewsBTC</a>.</p>",
)}
${item(
  "Bitcoin holds steady",
  "https://www.newsbtc.com/b",
  "<p>Price is flat.</p><p>The post <a>Bitcoin holds steady</a> appeared first on <a>NewsBTC</a>.</p>",
)}
</channel></rss>`;
    globalThis.fetch = () => Promise.resolve(new Response(rss, { status: 200 }));
    mock.method(console, "log", () => {});

    const payload = await runNewsPipeline(
      {
        lang: "en",
        feeds: [["NewsBTC", "https://www.newsbtc.com/feed/"]],
        lexicon: { positive: [], negative: [], tags: {} },
      },
      { BUCKET: { put: async () => {} } },
    );

    assert.deepEqual(
      payload.news.map((n) => n.title),
      ["Bitcoin holds steady"],
    );
    assert.equal(payload.news[0].description, "Price is flat.");
  });
});

describe("runNewsPipeline — publisher name filter (#150)", () => {
  const realFetch = globalThis.fetch;
  afterEach(() => {
    globalThis.fetch = realFetch;
    mock.restoreAll();
  });

  const item = (title, link, description) => `
<item>
  <title>${title}</title>
  <link>${link}</link>
  <pubDate>${new Date(Date.now() - 60_000).toUTCString()}</pubDate>
  <description><![CDATA[${description}]]></description>
</item>`;

  it("drops an item whose only Bitcoin term is the feed's name, and keeps its original text", async () => {
    const rss = `<?xml version="1.0"?>
<rss version="2.0"><channel><title>BTC-ECHO</title>
${item(
  "BTC-ECHO-Analyse zu Solana",
  "https://www.btc-echo.de/a",
  "<p>Solana steigt.</p>",
)}
${item(
  "BTC-ECHO-Analyse zum Bitcoin",
  "https://www.btc-echo.de/b",
  "<p>BTC-ECHO sieht Bitcoin stabil.</p>",
)}
</channel></rss>`;
    globalThis.fetch = () => Promise.resolve(new Response(rss, { status: 200 }));
    mock.method(console, "log", () => {});

    const payload = await runNewsPipeline(
      {
        lang: "de",
        feeds: [["BTC-ECHO", "https://www.btc-echo.de/feed/"]],
        // `btc` as a tag word: tags read the unmasked text, so the
        // publisher's name still tags the item it does not let through.
        lexicon: { positive: [], negative: [], tags: { market: ["btc"] } },
      },
      { BUCKET: { put: async () => {} } },
    );

    assert.deepEqual(
      payload.news.map((n) => n.title),
      ["BTC-ECHO-Analyse zum Bitcoin"],
    );
    assert.deepEqual(payload.news[0].tags, ["market"]);
    assert.equal(payload.news[0].description, "BTC-ECHO sieht Bitcoin stabil.");
  });
});

describe("cleanDescription", () => {
  // Through parseFeed, so the input is what fast-xml-parser actually hands
  // the pipeline rather than a guess at it.
  const descriptions = (body) =>
    parseFeed(
      `<rss><channel><item><title>t</title><link>https://example.com/a</link>
      <description>${body}</description></item></channel></rss>`,
    ).map((entry) => cleanDescription(entry.description));

  it("keeps an escaped tag as text instead of stripping it", () => {
    assert.deepEqual(
      descriptions("Wrap it in &amp;lt;b&amp;gt; to bold it"),
      ["Wrap it in <b> to bold it"],
    );
  });

  it("decodes an entity once, not twice", () => {
    assert.deepEqual(descriptions("Write &amp;amp;lt; for a less-than"), [
      "Write &lt; for a less-than",
    ]);
  });

  it("strips real markup and decodes the named entities inside it", () => {
    assert.deepEqual(
      descriptions("&lt;p&gt;K&amp;auml;ufer &lt;em&gt;kehren&lt;/em&gt; zur&amp;uuml;ck&lt;/p&gt;"),
      ["Käufer kehren zurück"],
    );
  });

  it("treats CDATA markup the same way", () => {
    assert.deepEqual(
      descriptions("<![CDATA[<p>a &lt;b&gt; tag, K&auml;ufer</p>]]>"),
      ["a <b> tag, Käufer"],
    );
  });

  it("drops the feed footer after the markup is gone", () => {
    assert.deepEqual(
      descriptions(
        "<![CDATA[<p>Bitcoin rises.</p><p>The post <a href=\"https://example.com\">Bitcoin rises</a> appeared first on Example.</p>]]>",
      ),
      ["Bitcoin rises."],
    );
  });
});

describe("cleanTitle (#174)", () => {
  // Through parseFeed, so the input is what fast-xml-parser actually hands
  // the pipeline rather than a guess at it.
  const titles = (title) =>
    parseFeed(
      `<rss><channel><item><title>${title}</title>
      <link>https://example.com/a</link></item></channel></rss>`,
    ).map((entry) => cleanTitle(entry.title));

  it("decodes the numeric references the live feeds publish", () => {
    // Captured from news-de.json and news-en.json, 2026-11-23.
    assert.deepEqual(
      titles("&#8220;Bitcoin ist unterbewertet&#8221;: Die ideale Einstiegschance"),
      ["\u201cBitcoin ist unterbewertet\u201d: Die ideale Einstiegschance"],
    );
    assert.deepEqual(
      titles("Bitcoin Price Fades Near $61,000 as Stocks Soar on Huang&#8217;s Return"),
      ["Bitcoin Price Fades Near $61,000 as Stocks Soar on Huang\u2019s Return"],
    );
    assert.deepEqual(titles("Bitcoin to 5x &#8211; MSTR"), ["Bitcoin to 5x \u2013 MSTR"]);
  });

  it("decodes hexadecimal and named references", () => {
    assert.deepEqual(titles("K&amp;auml;ufer &#x2014; zur&amp;uuml;ck"), [
      "K\u00e4ufer \u2014 zur\u00fcck",
    ]);
  });

  it("decodes an entity once, not twice", () => {
    assert.deepEqual(titles("Write &amp;amp;lt; for a less-than"), [
      "Write &lt; for a less-than",
    ]);
  });

  it("decodes its own input exactly once", () => {
    assert.equal(cleanTitle("&amp;lt;"), "&lt;");
  });

  it("keeps a reference to no valid character instead of throwing", () => {
    assert.equal(cleanTitle("Bitcoin &#99999999; rises"), "Bitcoin &#99999999; rises");
  });

  it("keeps a tag named in the title instead of stripping it", () => {
    assert.deepEqual(titles("Why &lt;b&gt; still matters"), ["Why <b> still matters"]);
  });

  it("collapses non-breaking spaces and line breaks", () => {
    assert.deepEqual(titles("<![CDATA[Bitcoin&nbsp;&nbsp;rises\n  again]]>"), [
      "Bitcoin rises again",
    ]);
  });

  it("leaves a title without references unchanged", () => {
    assert.deepEqual(titles("Bitcoin holds steady"), ["Bitcoin holds steady"]);
  });
});

describe("runNewsPipeline — decoded titles (#174)", () => {
  const realFetch = globalThis.fetch;
  afterEach(() => {
    globalThis.fetch = realFetch;
    mock.restoreAll();
  });

  it("ships the title as plain text", async () => {
    const rss = `<?xml version="1.0"?>
<rss version="2.0"><channel><title>Example</title>
<item>
  <title>&#8220;Bitcoin ist unterbewertet&#8221;: Die ideale Einstiegschance f&#252;r Anleger?</title>
  <link>https://example.com/a</link>
  <pubDate>${new Date(Date.now() - 60_000).toUTCString()}</pubDate>
  <description>Kurs steigt.</description>
</item>
</channel></rss>`;
    globalThis.fetch = () => Promise.resolve(new Response(rss, { status: 200 }));
    mock.method(console, "log", () => {});

    const payload = await runNewsPipeline(
      {
        lang: "de",
        feeds: [["Example", "https://example.com/feed/"]],
        lexicon: { positive: [], negative: [], tags: {} },
      },
      { BUCKET: { put: async () => {} } },
    );

    assert.deepEqual(
      payload.news.map((n) => n.title),
      ["\u201cBitcoin ist unterbewertet\u201d: Die ideale Einstiegschance f\u00fcr Anleger?"],
    );
  });
});

describe("the fill rule constants (#175)", () => {
  it("are the numbers the issue decided", () => {
    assert.equal(WINDOW_MS, 24 * 60 * 60 * 1000);
    assert.equal(MIN_ITEMS, 10);
    assert.equal(MAX_AGE_MS, 72 * 60 * 60 * 1000);
  });
});

describe("selectNews — the fill rule (#175)", () => {
  const NOW = Date.parse("2026-11-22T08:15:00Z");
  const HOUR = 60 * 60 * 1000;
  // One item per age, newest first, the way the pipeline hands them over:
  // `publishedAt` in the payload's own format.
  const itemsAt = (...agesMs) =>
    agesMs
      .slice()
      .sort((a, b) => a - b)
      .map((age, i) => ({
        id: `item-${i}`,
        publishedAt: new Date(NOW - age).toISOString().replace(/\.\d{3}Z$/, "+00:00"),
      }));
  const ages = (items) => items.map((it) => (NOW - Date.parse(it.publishedAt)) / HOUR);

  it("keeps every item of the window and adds nothing older when it holds ten or more", () => {
    const inWindow = Array.from({ length: 12 }, (_, i) => (i + 1) * HOUR);
    const out = selectNews(itemsAt(...inWindow, 25 * HOUR, 30 * HOUR), NOW);
    assert.deepEqual(ages(out), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
  });

  it("keeps a window of exactly ten and adds nothing older", () => {
    const inWindow = Array.from({ length: 10 }, (_, i) => (i + 1) * HOUR);
    const out = selectNews(itemsAt(...inWindow, 25 * HOUR), NOW);
    assert.equal(out.length, 10);
    assert.ok(ages(out).every((a) => a <= 24));
  });

  it("fills a thin window to exactly ten, newest first", () => {
    const older = Array.from({ length: 20 }, (_, i) => (25 + i) * HOUR);
    const out = selectNews(itemsAt(2 * HOUR, 5 * HOUR, ...older), NOW);
    assert.deepEqual(ages(out), [2, 5, 25, 26, 27, 28, 29, 30, 31, 32]);
  });

  it("fills from older items alone when the window is empty", () => {
    const older = Array.from({ length: 15 }, (_, i) => (30 + i) * HOUR);
    const out = selectNews(itemsAt(...older), NOW);
    assert.deepEqual(ages(out), [30, 31, 32, 33, 34, 35, 36, 37, 38, 39]);
  });

  it("stops the fill at 72 h even when that leaves fewer than ten", () => {
    const out = selectNews(
      itemsAt(3 * HOUR, 40 * HOUR, 71 * HOUR, 72 * HOUR + 1000, 80 * HOUR, 100 * HOUR),
      NOW,
    );
    assert.deepEqual(ages(out), [3, 40, 71]);
  });

  it("never pads a list that 72 h cannot fill", () => {
    assert.deepEqual(selectNews([], NOW), []);
    assert.deepEqual(ages(selectNews(itemsAt(73 * HOUR), NOW)), []);
  });

  it("counts an item exactly 24 h old as inside the window", () => {
    const inWindow = Array.from({ length: 9 }, (_, i) => (i + 1) * HOUR);
    const out = selectNews(itemsAt(...inWindow, 24 * HOUR, 24 * HOUR + 1000), NOW);
    // Ten items inside the window, the one exactly at 24 h among them, so
    // the item one second older is not needed to fill.
    assert.equal(out.length, 10);
    assert.equal(ages(out).at(-1), 24);
  });

  it("keeps every window item past ten when the one exactly at 24 h is the eleventh", () => {
    const inWindow = Array.from({ length: 10 }, (_, i) => (i + 1) * HOUR);
    const out = selectNews(itemsAt(...inWindow, 24 * HOUR, 25 * HOUR), NOW);
    assert.deepEqual(ages(out), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 24]);
  });

  it("may fill with an item exactly 72 h old, but not one a second older", () => {
    const out = selectNews(itemsAt(1 * HOUR, 72 * HOUR, 72 * HOUR + 1000), NOW);
    assert.deepEqual(ages(out), [1, 72]);
  });

  it("counts an item dated after now as inside the window", () => {
    const inWindow = Array.from({ length: 10 }, (_, i) => (i + 1) * HOUR);
    const future = { id: "future", publishedAt: "2026-11-22T09:00:00+00:00" };
    const out = selectNews([future, ...itemsAt(...inWindow, 30 * HOUR)], NOW);
    assert.equal(out.length, 11);
    assert.equal(out[0].id, "future");
  });
});

describe("runNewsPipeline — the fill rule (#175)", () => {
  const realFetch = globalThis.fetch;
  afterEach(() => {
    globalThis.fetch = realFetch;
    mock.restoreAll();
  });

  // Sunday 2026-11-22, 08:15Z: the run that published two EN items.
  const NOW = Date.parse("2026-11-22T08:15:00Z");
  const HOUR = 60 * 60 * 1000;
  const item = (n, ageHours) => `
<item>
  <title>Bitcoin story ${n}</title>
  <link>https://example.com/${n}</link>
  <pubDate>${new Date(NOW - ageHours * HOUR).toUTCString()}</pubDate>
  <description>Bitcoin moves.</description>
</item>`;
  const feed = (items) =>
    `<?xml version="1.0"?><rss version="2.0"><channel><title>x</title>${items.join("")}</channel></rss>`;

  it("reads items older than 24 h from the feeds and fills with them, each once", async () => {
    // Two feeds carry the same three older stories; de-duplication by
    // `id` must hold for items that only ship because of the fill.
    const shared = [item(3, 30), item(4, 31), item(5, 32)];
    const bodies = {
      "https://a.example/feed": feed([
        item(1, 2), ...shared, item(6, 40), item(7, 50), item(8, 60), item(9, 70),
        item(98, 73),
      ]),
      "https://b.example/feed": feed([item(2, 20), ...shared, item(10, 71), item(11, 71.5)]),
    };
    globalThis.fetch = (url) =>
      Promise.resolve(new Response(bodies[String(url)], { status: 200 }));
    mock.method(console, "log", () => {});

    const payload = await runNewsPipeline(
      {
        lang: "en",
        feeds: [
          ["Alpha", "https://a.example/feed"],
          ["Beta", "https://b.example/feed"],
        ],
        lexicon: { positive: [], negative: [], tags: {} },
      },
      { BUCKET: { put: async () => {} } },
      NOW,
    );

    assert.deepEqual(
      payload.news.map((n) => n.title.replace("Bitcoin story ", "")),
      ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10"],
    );
    assert.equal(payload._meta.itemCount, 10);
    assert.equal(payload._meta.fetchedAt, "2026-11-22T08:15:00+00:00");
  });
});
