// MIT License — Copyright (c) 2026 Lixold
//
// Unit tests for the DE feed list and keyword lexicon. The pipeline that
// reads them is tested in `_shared/news_pipeline.test.js`; what is tested
// here is that the German words, as written, hit what they are meant to.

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

describe("cron-news-de LEXICON", () => {
  it("writes every keyword already folded", () => {
    // The file promises lowercase, diacritic-free keywords; a keyword with
    // an umlaut would still match, but would break that promise silently.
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

  it("matches the umlaut spellings a headline uses", () => {
    assert.ok(hits(LEXICON.negative, "Bärenmarkt voraus"));
    assert.ok(hits(LEXICON.negative, "BÄRENMARKT voraus"));
    assert.ok(hits(LEXICON.negative, "Rückgang am Wochenende"));
    assert.ok(hits(LEXICON.tags.regulation, "Behörde prüft Börsen"));
    assert.ok(hits(LEXICON.tags.market, "Volatilität steigt"));
    assert.ok(hits(LEXICON.tags.technology, "Sicherheitslücke geschlossen"));
  });

  it("does not transliterate: the ae spelling is another word", () => {
    assert.equal(hits(LEXICON.negative, "Baerenmarkt voraus"), false);
  });

  it("reads 'Rally' as positive and 'Rallye' as market, each on its own", () => {
    // Both spellings are in use; the word boundary keeps them apart, so
    // each hits only the list it is written in.
    assert.ok(hits(LEXICON.positive, "Bitcoin-Rally hält an"));
    assert.ok(hits(LEXICON.tags.market, "Bitcoin-Rallye hält an"));
    assert.equal(hits(LEXICON.positive, "Bitcoin-Rallye hält an"), false);
    assert.equal(hits(LEXICON.tags.market, "Bitcoin-Rally hält an"), false);
  });
});

describe("cron-news-de FEEDS", () => {
  it("names each feed once and fetches it over https", () => {
    const names = FEEDS.map(([name]) => name);
    assert.equal(new Set(names).size, names.length);
    for (const [name, url] of FEEDS) {
      assert.equal(new URL(url).protocol, "https:", name);
    }
  });
});
