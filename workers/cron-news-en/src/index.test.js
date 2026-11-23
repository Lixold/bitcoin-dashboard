// MIT License — Copyright (c) 2026 Lixold
//
// Unit tests for the EN feed list and keyword lexicon. The pipeline that
// reads them is tested in `_shared/news_pipeline.test.js`; what is tested
// here is that the English words, as written, hit what they are meant to.

import { describe, it } from "node:test";
import { strict as assert } from "node:assert";

import { compileAlternation, fold } from "../../_shared/lib.js";
import { FEEDS, LEXICON } from "./index.js";

const lists = () => [
  ["positive", LEXICON.positive],
  ["negative", LEXICON.negative],
  ...Object.entries(LEXICON.tags).map(([tag, words]) => [`tags.${tag}`, words]),
];

// Whether `list` hits `text` the way the pipeline reads it: the keywords
// compiled to one word-bounded alternation, the text folded.
const hits = (list, text) => compileAlternation(list).test.test(fold(text));

describe("cron-news-en LEXICON", () => {
  it("writes every keyword already folded", () => {
    for (const [name, words] of lists()) {
      for (const word of words) {
        assert.equal(fold(word), word, `${name}: "${word}"`);
      }
    }
  });

  it("lists no keyword twice in one list", () => {
    for (const [name, words] of lists()) {
      assert.equal(new Set(words).size, words.length, name);
    }
  });

  it("reads 'rally' as positive and as market", () => {
    assert.ok(hits(LEXICON.positive, "Bitcoin Rally Extends"));
    assert.ok(hits(LEXICON.tags.market, "Bitcoin Rally Extends"));
  });

  it("matches whole words only", () => {
    // `up` must not hit `upgrade` or `supply`, `bear` not `bearer`.
    assert.equal(hits(LEXICON.positive, "Supply upgrade ships"), false);
    assert.equal(hits(LEXICON.negative, "Bearer tokens explained"), false);
    assert.ok(hits(LEXICON.positive, "Price is up"));
  });

  it("matches the multi-word and hyphenated keywords", () => {
    assert.ok(hits(LEXICON.tags.technology, "Bitcoin Core 30 released"));
    assert.ok(hits(LEXICON.tags.market, "A sell-off in Asia"));
  });
});

describe("cron-news-en FEEDS", () => {
  it("names each feed once and fetches it over https", () => {
    const names = FEEDS.map(([name]) => name);
    assert.equal(new Set(names).size, names.length);
    for (const [name, url] of FEEDS) {
      assert.equal(new URL(url).protocol, "https:", name);
    }
  });
});
