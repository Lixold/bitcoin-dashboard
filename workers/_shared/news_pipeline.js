// MIT License — Copyright (c) 2026 Lixold
//
// Reusable news pipeline used by the per-language news Workers
// (cron-news-en, cron-news-de, …).
//
// Why this module exists:
// The news Workers were near-identical copies (>95 % overlap) of the same
// fetch → parse → fold → classify → dedup → upload pipeline; only the feed
// list and keyword lexicon differed. Centralising the pipeline keeps the
// per-language Workers as thin configuration shells while preserving the
// "one Worker per language" deployment topology required by the
// Cloudflare Free-Tier 10 ms CPU budget (see ADR-0003).
//
// XML parsing uses fast-xml-parser (see workers/package.json). The
// regex-based parser that used to live in this file was ~100 LOC of
// hand-rolled CDATA / tag / atom-link extraction; fast-xml-parser is
// bundle-clean in the workerd runtime, covers more feed shapes out of
// the box, and removes a long tail of feed-specific failure modes.

import { XMLParser } from "fast-xml-parser";

import {
  compileAlternation,
  countMatches,
  decodeEntities,
  fold,
  getText,
  isoUtcSeconds,
  putJson,
  sha1Hex,
  stripHtml,
  UPSTREAM_TIMEOUT_MS,
} from "./lib.js";

// === Pipeline-wide constants ================================================
//
// These are policy decisions shared by every language. Per-language tuning
// happens via the `lexicon` argument; per-pipeline tuning lives here so all
// languages stay in lockstep on cadence, age, and payload shape.

// The Bitcoin keyword filter, matched on whole words (#131). A plain
// substring test let `btc` hit publisher names such as `newsbtc`, and a
// bare `lightning` let weather stories through. `lightning` therefore only
// counts as `lightning network` (or the German `lightning-netzwerk`);
// together with any other term the item passes on that term anyway. Plurals are listed because `\b` no longer
// lets `bitcoin` match inside `bitcoins`.
const KEYWORD_FILTER = [
  "bitcoin", "bitcoins", "btc", "satoshi", "satoshis",
  "lightning network", "lightning-network", "lightning-netzwerk",
];
const KEYWORD_ALT = compileAlternation(KEYWORD_FILTER);
const MAX_ITEMS_PER_FEED = 30;

// The fill rule (#175, ADR-0006). Every item of the last `WINDOW_MS` ships.
// When that window holds fewer than `MIN_ITEMS`, the list is filled with the
// next-newest items until it holds `MIN_ITEMS`, but never with an item older
// than `MAX_AGE_MS`. A fixed 24 h window left the EN list at one to five
// items on every weekend while all feeds answered; the fill keeps a quiet
// day readable without padding the list with stale news. One rule for every
// language, not configurable per Worker.
const HOUR_MS = 60 * 60 * 1000;
export const WINDOW_MS = 24 * HOUR_MS;
export const MIN_ITEMS = 10;
export const MAX_AGE_MS = 72 * HOUR_MS;
const DESC_MAX_CHARS = 150;
const NEWS_CACHE_CONTROL = "public, max-age=900";

// === XML parsing (fast-xml-parser) =========================================
//
// A single parser instance is reused across feeds — fast-xml-parser is
// stateless once constructed, so this is purely a startup optimisation.
//
// Options of note:
//   * `ignoreAttributes: false`  — Atom <link href="..."/> only lives
//                                   in attributes; we need them.
//   * `attributeNamePrefix: "@_"` — fast-xml-parser default; keeps
//                                   attributes namespaced apart from
//                                   child elements.
//   * `isArray`                  — RSS items/Atom entries/Atom links can
//                                   appear once or many times; forcing
//                                   array shape removes a long if/else
//                                   spiral downstream.
//   * `trimValues: true`         — feed bodies are noisy with whitespace
//                                   we have no use for.

const _xmlParser = new XMLParser({
  ignoreAttributes: false,
  attributeNamePrefix: "@_",
  trimValues: true,
  isArray: (_name, jpath) =>
    /\.(item|entry|link)$/.test(jpath),
});

export function asText(node) {
  // fast-xml-parser collapses CDATA to text by default. A field may still
  // arrive as an object when the source feed wraps it (e.g. an empty tag
  // with attributes), in which case `#text` carries the body.
  if (node === undefined || node === null) return "";
  if (typeof node === "string") return node;
  if (typeof node === "number" || typeof node === "boolean") return String(node);
  if (typeof node === "object" && typeof node["#text"] === "string") {
    return node["#text"];
  }
  return "";
}

export function atomLinkHref(links) {
  // Atom: prefer rel="alternate" (or rel absent). Self-links sometimes
  // arrive first; without this we'd surface the feed URL rather than the
  // article URL.
  if (!Array.isArray(links)) return "";
  for (const l of links) {
    if (!l || typeof l !== "object") continue;
    const href = l["@_href"];
    if (!href) continue;
    const rel = l["@_rel"];
    if (!rel || rel === "alternate") return href;
  }
  return links[0]?.["@_href"] ?? "";
}

export function rssLink(link) {
  // RSS: usually a plain string. Because the parser is configured to
  // coerce every `link` field to an array (for Atom feeds with multiple
  // entry-links), a plain RSS `<link>` arrives here as `["https://..."]`.
  // First plain string wins; we fall through to atomLinkHref only when
  // every entry is an object (Atom-style `<link rel="..." href="..."/>`
  // smuggled into an RSS channel).
  if (typeof link === "string") return link;
  if (Array.isArray(link)) {
    for (const l of link) {
      if (typeof l === "string" && l) return l;
    }
    return atomLinkHref(link);
  }
  if (link && typeof link === "object") {
    return link["@_href"] || asText(link);
  }
  return "";
}

export function parseDate(s) {
  if (!s) return null;
  const d = new Date(s);
  return Number.isNaN(d.getTime()) ? null : d;
}

/**
 * Parse a feed XML body into a uniform `[{ title, url, description,
 * publishedAt }]` shape across both RSS and Atom flavours.
 *
 * Returns an empty array (rather than throwing) when the XML is
 * unrecognisable — the caller's per-feed isolation logic logs and skips
 * accordingly. Item-level field issues are handled lazily in the caller
 * by checking for empty title/url and skipping.
 */
export function parseFeed(xmlText) {
  let doc;
  try {
    doc = _xmlParser.parse(xmlText);
  } catch (exc) {
    console.warn(`Feed XML parse failed: ${exc}`);
    return [];
  }

  // RSS 2.0
  const channel = doc?.rss?.channel;
  if (channel && Array.isArray(channel.item)) {
    return channel.item.map((it) => {
      const title = asText(it.title).trim();
      const url = rssLink(it.link).trim();
      const description = asText(
        it["content:encoded"] ?? it.description ?? it.summary ?? it.content,
      ).trim();
      const dateStr = asText(it.pubDate ?? it["dc:date"]);
      return {
        title,
        url,
        description,
        publishedAt: parseDate(dateStr),
      };
    });
  }

  // Atom 1.0
  const entries = doc?.feed?.entry;
  if (Array.isArray(entries)) {
    return entries.map((it) => {
      const title = asText(it.title).trim();
      const url = atomLinkHref(it.link).trim();
      const description = asText(it.summary ?? it.content).trim();
      const dateStr = asText(it.published ?? it.updated);
      return {
        title,
        url,
        description,
        publishedAt: parseDate(dateStr),
      };
    });
  }

  return [];
}

// === Article URL policy ====================================================

/**
 * Whether a feed item's link may ship in the payload.
 *
 * The app hands every article URL to the platform, which opens it in
 * whatever claims the scheme. A broken or compromised feed could carry
 * `javascript:`, `file:`, `intent:` or a custom scheme that another app on
 * the device would act on, so only absolute `https` URLs with a host pass.
 * `http` is refused rather than upgraded: rewriting a publisher's address
 * would change the item `id` and point at a page nobody checked exists.
 * Relative links fail `new URL()` without a base and are refused too.
 *
 * The app checks the same rule again before it opens anything
 * (`lib/core/links/url_opener.dart`) — this is the first of two gates,
 * not the only one.
 */
export function isAllowedArticleUrl(raw) {
  if (typeof raw !== "string" || raw === "") return false;
  // The WHATWG parser is lenient with special schemes: it reads
  // `https:host` and `https:/host` as `https://host/` and strips tabs and
  // newlines anywhere in the input. The payload ships the raw string, not
  // the parsed one (the item `id` hashes it), so the raw string itself has
  // to be well-formed — the app's stricter parser would otherwise refuse
  // a link that shipped.
  if (!/^https:\/\//i.test(raw)) return false;
  if (/[\u0000-\u0020\u007f]/.test(raw)) return false;
  let parsed;
  try {
    parsed = new URL(raw);
  } catch {
    return false;
  }
  return parsed.protocol === "https:" && parsed.hostname !== "";
}

// === Bitcoin keyword filter =================================================

// WordPress appends a footer that repeats the title and names the
// publisher: "The post <title> appeared first on NewsBTC." and its German
// form "Der Beitrag <title> erschien zuerst auf BTC-ECHO.". The publisher
// name is no evidence of the topic — `BTC-ECHO` still reads as `btc` on a
// word boundary — so the footer goes before anything reads the text.
const FEED_FOOTERS = [
  [/\bthe post\s/gi, /\sappeared first on\s/gi],
  [/\bder beitrag\s/gi, /\serschien zuerst auf\s/gi],
];

// Index of the last match of the global regex `re` in `text` that starts
// before `before`, or -1. Searched on the text itself rather than on a
// lower-cased copy, whose indices can drift for characters that change
// length when lower-cased.
function lastMatchIndex(re, text, before = Infinity) {
  let last = -1;
  for (const m of text.matchAll(re)) {
    if (m.index >= before) break;
    last = m.index;
  }
  return last;
}

/**
 * Reduce a parsed feed description to the plain text the pipeline reads.
 *
 * fast-xml-parser already unwraps CDATA and resolves the five basic XML
 * entities, so what arrives here is the publisher's HTML: markup, and
 * HTML entities such as `&auml;` or an escaped `&lt;b&gt;`. `stripHtml`
 * removes the tags first and decodes the entities once afterwards (#140)
 * — decoding before it would turn an escaped `&lt;b&gt;` into a tag and
 * strip it, and decode `&amp;lt;` twice. The feed footer is boilerplate,
 * not content: it goes before the filter, the classifiers and the
 * shipped description read the text.
 */
export function cleanDescription(raw) {
  return stripFeedFooter(stripHtml(raw));
}

/**
 * Reduce a parsed feed title to the plain text the pipeline reads (#174).
 *
 * A title is text, not markup, but publishers escape it as HTML: what
 * fast-xml-parser hands over still carries numeric character references
 * such as `&#8220;` and named ones such as `&auml;`, because the parser
 * resolves only the five XML entities. They are decoded once — no tags
 * are stripped, so a title that names `<b>` keeps it — and the whitespace
 * is collapsed, so a `&nbsp;` or a line break in the feed does not reach
 * the app as a gap. The filter, the classifiers and the shipped title all
 * read the decoded form.
 */
export function cleanTitle(raw) {
  return decodeEntities(raw).replace(/\s+/g, " ").trim();
}

/**
 * Remove a trailing WordPress "appeared first on" footer from `text`.
 *
 * Looks for the last occurrence of the closing phrase and the last opening
 * phrase before it, so a body that itself starts a sentence with "The
 * post" is only cut from the footer's own opening onwards. Text without a
 * footer is returned unchanged.
 */
export function stripFeedFooter(text) {
  let out = text;
  for (const [open, close] of FEED_FOOTERS) {
    const end = lastMatchIndex(close, out);
    if (end < 0) continue;
    const start = lastMatchIndex(open, out, end);
    if (start < 0) continue;
    out = out.slice(0, start).trimEnd();
  }
  return out;
}

/**
 * Fold `text`, collapse its whitespace, and blank out every occurrence of
 * the folded `source` name.
 *
 * A publisher's own name is no evidence of the topic (#150): `BTC-ECHO`
 * reads as `btc` on a word boundary, `Bitcoin Magazine` as `bitcoin`.
 * Whitespace is collapsed on both sides so a title that breaks the name
 * across a line or a double space is still masked. The name is matched
 * as a literal substring, never as a pattern and not on word boundaries;
 * each occurrence becomes a space, so the words on either side cannot run
 * together into a keyword — though a name glued to a word (`theblockbtc`)
 * leaves that word standing on its own.
 */
export function maskSourceName(text, source) {
  const collapse = (t) => fold(t).replace(/\s+/g, " ");
  const folded = collapse(text);
  const name = collapse(source || "").trim();
  return name ? folded.split(name).join(" ") : folded;
}

/**
 * Whether an item is about Bitcoin: one of `KEYWORD_FILTER` as a whole
 * word in its folded title or description, outside the publisher's own
 * name `source`. Expects the description with its feed footer already
 * stripped. Only the filter reads the masked text; sentiment, tags and the
 * shipped description keep the original.
 */
export function isBitcoinItem(title, description, source) {
  return KEYWORD_ALT.test.test(
    maskSourceName(title + " " + description, source),
  );
}

// === Per-feed processing ===================================================

async function fetchFeed(url, timeoutMs) {
  // `getText` sends the shared browser-shaped User-Agent, which unblocks
  // publishers (NewsBTC, BTC-ECHO) that 403 on the default Worker UA, and
  // abandons a publisher that does not answer within `timeoutMs`.
  const xml = await getText(
    url,
    {
      Accept:
        "application/rss+xml, application/atom+xml, application/xml;q=0.9, */*;q=0.5",
    },
    { timeoutMs },
  );
  return parseFeed(xml);
}

async function processFeed(name, url, classifiers, cutoffMs, timeoutMs) {
  const { posAlt, negAlt, tagAlts } = classifiers;
  const entries = await fetchFeed(url, timeoutMs);
  const inCount = entries.length;
  const kept = [];
  let droppedUrls = 0;

  for (const entry of entries.slice(0, MAX_ITEMS_PER_FEED)) {
    const title = cleanTitle(entry.title);
    const link = entry.url;
    if (!title || !link) continue;
    if (!isAllowedArticleUrl(link)) {
      droppedUrls += 1;
      continue;
    }
    if (!entry.publishedAt) continue;
    if (entry.publishedAt.getTime() < cutoffMs) continue;

    const descriptionFull = cleanDescription(entry.description || "");
    if (!isBitcoinItem(title, descriptionFull, name)) continue;
    const haystack = fold(title + " " + descriptionFull);

    const publishedAt = isoUtcSeconds(entry.publishedAt);
    const id = (await sha1Hex(link + publishedAt)).slice(0, 16);

    const pos = countMatches(posAlt.count, haystack);
    const neg = countMatches(negAlt.count, haystack);
    let sentiment = "neutral";
    if (pos > neg) sentiment = "positive";
    else if (neg > pos) sentiment = "negative";

    const tags = [];
    for (const [tag, alt] of Object.entries(tagAlts)) {
      if (alt.test.test(haystack)) tags.push(tag);
    }

    kept.push({
      id,
      title,
      url: link,
      source: name,
      publishedAt,
      tags,
      sentiment,
      description: descriptionFull.slice(0, DESC_MAX_CHARS),
    });
  }

  return { name, inCount, kept, droppedUrls };
}

// === Fill rule =============================================================

/**
 * Pick the items that ship from `items`, already de-duplicated and sorted
 * newest first, as of `nowMs`.
 *
 * Every item published at most `WINDOW_MS` before `nowMs` is kept. When
 * those are fewer than `MIN_ITEMS`, the next-newest items follow, newest
 * first, until the list holds `MIN_ITEMS`. No item published more than
 * `MAX_AGE_MS` before `nowMs` ships: if that bound leaves fewer than
 * `MIN_ITEMS`, the list is shorter. Both bounds are inclusive — an item
 * exactly `WINDOW_MS` old is inside the window, one exactly `MAX_AGE_MS`
 * old may still fill. An item dated after `nowMs` counts as inside the
 * window, as it did under the fixed cutoff.
 */
export function selectNews(items, nowMs) {
  const windowStart = nowMs - WINDOW_MS;
  const oldest = nowMs - MAX_AGE_MS;
  const out = [];
  for (const item of items) {
    const t = Date.parse(item.publishedAt);
    if (t < oldest) break;
    if (t < windowStart && out.length >= MIN_ITEMS) break;
    out.push(item);
  }
  return out;
}

// === Public entry point ====================================================

/**
 * Run the full news pipeline for one language.
 *
 * @param {object}  cfg              Language configuration
 * @param {string}  cfg.lang         Two-letter language code ("en", "de", …)
 * @param {Array<[string,string]>} cfg.feeds  Feed list as `[name, url]` tuples
 * @param {object}  cfg.lexicon      Per-language keyword lists
 * @param {string[]} cfg.lexicon.positive
 * @param {string[]} cfg.lexicon.negative
 * @param {Object.<string,string[]>} cfg.lexicon.tags
 * @param {number}  [cfg.timeoutMs]  Per-feed request timeout; defaults to
 *                                   `UPSTREAM_TIMEOUT_MS`
 * @param {object}  env              Worker `env` binding (must expose BUCKET)
 * @param {number}  [nowMs]          The run's clock, in epoch milliseconds;
 *                                   defaults to `Date.now()`. Tests pin it.
 *
 * Side effect: writes `data/news-{lang}.json` to R2. The function returns
 * the upload payload so callers (or future tests) can inspect what was
 * shipped without re-parsing R2.
 *
 * Throws only when every feed in the language fails — partial successes
 * are normal and produce a payload with whatever did arrive.
 */
export async function runNewsPipeline(
  { lang, feeds, lexicon, timeoutMs = UPSTREAM_TIMEOUT_MS },
  env,
  nowMs = Date.now(),
) {
  // Compile regexes once per invocation. Cheap, and keeps every feed
  // working against the same set of regex objects (no per-feed compile
  // churn). The per-tag entries are exposed as `{ test, count }` pairs so
  // the per-feed loop can use the safe non-global `.test()` path.
  const classifiers = {
    posAlt: compileAlternation(lexicon.positive),
    negAlt: compileAlternation(lexicon.negative),
    tagAlts: Object.fromEntries(
      Object.entries(lexicon.tags).map(([tag, kws]) => [
        tag,
        compileAlternation(kws),
      ]),
    ),
  };

  // Items are read back to the fill rule's outer bound, not to the 24 h
  // window, so older items are there for `selectNews` to fill with.
  const cutoffMs = nowMs - MAX_AGE_MS;

  // Independent feeds in parallel — `Promise.allSettled` keeps a single
  // failing feed from blocking the rest, and the per-request timeout keeps
  // a feed that never answers from holding the whole settle open. Each
  // feed lands in its own settled result; we tally successes and failures
  // below.
  const settled = await Promise.allSettled(
    feeds.map(([name, url]) =>
      processFeed(name, url, classifiers, cutoffMs, timeoutMs),
    ),
  );

  const items = [];
  const seenIds = new Set();
  const validatedFeeds = [];
  let failureCount = 0;

  settled.forEach((res, idx) => {
    const [name] = feeds[idx];
    if (res.status === "rejected") {
      failureCount += 1;
      // 429 (rate-limited) is a publisher policy decision, not a Worker
      // failure — surface as warn to keep the dashboard noise low.
      const msg = res.reason && res.reason.message ? res.reason.message : String(res.reason);
      const level = /HTTP 429\b/.test(msg) ? "warn" : "error";
      console[level](`[${lang}] ${name} FAIL: ${msg}`);
      return;
    }
    const { kept, inCount, droppedUrls } = res.value;
    let added = 0;
    for (const item of kept) {
      if (seenIds.has(item.id)) continue;
      seenIds.add(item.id);
      items.push(item);
      added += 1;
    }
    validatedFeeds.push(name);
    console.log(
      `[${lang}] ${name} OK  (${added}/${inCount} kept after filter)`,
    );
    if (droppedUrls > 0) {
      // Not an error: the feed answered and the rest of it shipped. A
      // warn keeps a publisher that starts emitting odd links visible.
      console.warn(
        `[${lang}] ${name} dropped ${droppedUrls} item(s) with an unusable link`,
      );
    }
  });

  if (validatedFeeds.length === 0) {
    throw new Error(`[${lang}] All ${feeds.length} feeds failed`);
  }

  items.sort((a, b) => (a.publishedAt < b.publishedAt ? 1 : -1));
  const news = selectNews(items, nowMs);

  const payload = {
    _meta: {
      fetchedAt: isoUtcSeconds(new Date(nowMs)),
      language: lang,
      feedCount: feeds.length,
      itemCount: news.length,
      validatedFeeds,
    },
    news,
  };

  await putJson(env, `data/news-${lang}.json`, payload, NEWS_CACHE_CONTROL);

  console.log(
    `[${lang}] Uploaded ${news.length} items from ` +
      `${validatedFeeds.length}/${feeds.length} feeds ` +
      `(failures=${failureCount})`,
  );

  return payload;
}
