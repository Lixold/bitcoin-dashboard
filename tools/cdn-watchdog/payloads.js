// MIT License — Copyright (c) 2026 Lixold
//
// The watchdog's configuration table: every file published to the CDN,
// where its timestamp lives, how old it may get, and how much content it
// must carry.
//
// **This is the canonical list.** A new published payload is not watched
// until it appears here, and nothing else in this tool enumerates the
// files. Adding a Worker output means adding a row.
//
// Two things in here are easy to get wrong and are therefore declared
// rather than guessed:
//
//   1. The timestamp is not in the same place in every file. `market.json`
//      and the `history-*.json` set carry it top-level as `fetchedAt`;
//      `fx-rates.json`, `news-*.json` and `network-health.json` carry it
//      as `_meta.fetchedAt`. A heuristic that tries both reads `undefined`
//      for the shape it does not expect, turns that into an age of `NaN`,
//      and `NaN > threshold` is `false` — the file would be waved through
//      as healthy. So the location is per-file configuration.
//
//   2. `fx-rates.json` has two ages and only one of them is about the
//      Worker. See FX_SOURCE_MAX_AGE below.

import {
  allPresent,
  currencyMatrix,
  fieldTypes,
  minItems,
  sameLength,
  selfCount,
  timeAxis,
} from "./checks.js";

export const MINUTE = 60_000;
export const HOUR = 60 * MINUTE;
export const DAY = 24 * HOUR;

// === Freshness thresholds ==================================================

/**
 * Age at which a 15-minute payload counts as silent.
 *
 * The same 45 minutes the app uses as `marketStaleAge` in
 * `lib/core/market/market_snapshot.dart` — three missed runs.
 * One number for one cadence, written down in two languages rather than
 * two numbers for the same fact.
 */
export const FAST_MAX_AGE = 45 * MINUTE;

/**
 * Age at which a daily payload counts as silent.
 *
 * The same 26 hours the app uses as `stalePayloadAge` in
 * `lib/features/network/domain/network_health_snapshot.dart` — one
 * certainly-missed run plus two hours of slack. `cron-network-stats` catches
 * a missed 01:00 snapshot up from 04:00 UTC on, so an issue opened in between
 * can recover the same day.
 */
export const DAILY_MAX_AGE = 26 * HOUR;

/**
 * Age at which the *ECB* — not the Worker — counts as silent.
 *
 * `cron-fx-rates` rewrites the file every day with a fresh
 * `_meta.fetchedAt` whether or not the ECB published anything new, so
 * that timestamp only proves the Worker ran. `_meta.date` is the ECB's
 * own reference day and is the only value in the file that would notice
 * the source going quiet.
 *
 * The number has to clear every *scheduled* gap, because a watchdog that
 * cries on a bank holiday gets muted and then it protects nothing. The
 * gaps, measured from midnight UTC of the last published day (the date is
 * day-granular, so that is the only anchor it offers) to the last moment
 * the stale value is still legitimately on the CDN — 16:14 UTC, one
 * minute before the Worker's 16:15 run picks the new day up:
 *
 * | Closure | Last published | Seen until | Gap |
 * |---|---|---|---|
 * | Ordinary weekend | Fri | Mon 16:14 | 88 h |
 * | Weekend + TARGET Monday | Fri | Tue 16:14 | 112 h |
 * | Christmas 2026 (25th Fri, 26th Sat) | Thu 24th | Mon 28th 16:14 | 112 h |
 * | Easter 2027 (Good Fri 26.3., Easter Mon 29.3.) | Thu 25th | Tue 30th 16:14 | 136 h |
 *
 * So 144 h — six days. The handover for #43 proposed 100 h on the
 * assumption that the gap is measured from the ECB's publication hour;
 * measured from the only anchor the payload actually carries, 100 h fires
 * on every TARGET-holiday Monday. Raising the number is what that
 * decision's own abort criterion asks for, and it is preferred to
 * carrying a TARGET holiday calendar that would itself go stale.
 *
 * What this costs: an ECB outage is reported within six days instead of
 * one. What it does not cost: a dead Worker is still caught in 26 hours
 * by `_meta.fetchedAt`, which is the far likelier failure.
 */
export const FX_SOURCE_MAX_AGE = 144 * HOUR;

// === Time-axis window =======================================================

/**
 * How far the `timestamps` of a `history-*.json` may sit from the range
 * the file claims, measured against `now`.
 *
 * Measured on the capture of 2026-09-13 (`fixtures/cdn-2026-09-13/`),
 * against each file's own `fetchedAt`:
 *
 * | Range | Points | Newest behind fetchedAt | Oldest beyond fetchedAt − range |
 * |---|---|---|---|
 * | 1D | 288 | 1.7 min | −0.08 h (inside) |
 * | 1W | 169 | 2.4 min | +0.25 h |
 * | 1M | 721 | 2.4 min | +0.25 h |
 * | 3M | 2161 | 2.4 min | +0.25 h |
 * | 1Y | 366 | 2.4 min | −3.75 h (inside; daily points start at midnight) |
 *
 * All five ascend strictly. The margins over that measurement:
 *
 *   - newest point at most 15 min behind `fetchedAt` — six times the
 *     2.4 min measured. This is the check a fresh `fetchedAt` cannot
 *     replace: a Worker that writes a current timestamp over a series its
 *     source stopped extending.
 *   - oldest point at most 1 h further back than `fetchedAt − range` —
 *     four times the 0.25 h measured.
 *   - no point more than 5 min ahead of `now` — the newest point always
 *     sat before `fetchedAt`, so anything in the future is wrong; the
 *     5 min only absorbs clock skew between the runner and the source.
 *
 * The first two are measured against `fetchedAt`, not `now`, so that a
 * Worker that merely stopped reads as stale and nothing else; freshness
 * keeps `fetchedAt` within 45 min of `now`, so for a file that passes it
 * they hold against `now` as well (`timeAxis` in checks.js says why).
 */
export const SERIES_NEWEST_MAX_AGE = 15 * MINUTE;
export const SERIES_OLDEST_SLACK = HOUR;
export const SERIES_FUTURE_SLACK = 5 * MINUTE;

// === The long-range history (#44) ==========================================

/**
 * Age at which `history-ALL.json` counts as silent. `cron-history` appends
 * to it once its `fetchedAt` is a day old, inside the 15-minute tick, so a
 * healthy file reads at most 24 h 15 min; 48 h is one certainly-missed
 * append and most of a second. #44 fixes the number.
 */
export const ALL_MAX_AGE = 48 * HOUR;

/**
 * Weeks the file must carry. The seed built from mempool.space on
 * 2026-12-08 held 856, and the file gains one a week; 800 leaves room for
 * weeks the source has no point in and still refuses a file that lost a
 * year. #44 fixes the number.
 */
export const ALL_MIN_POINTS = 800;

/**
 * The latest first timestamp the file may carry: 2010-08-01 00:00 UTC.
 * mempool.space's series starts on 2010-07-19; `ALL_STARTS_BY` in
 * cron-history guards the same date before a write.
 */
export const ALL_STARTS_BY = Date.UTC(2010, 7, 1);

/**
 * How far the file's newest point may sit behind its `fetchedAt`. The
 * newest point is the latest hourly mempool.space price at the time of the
 * write, so by construction it lags less than an hour — 3 min and 9 min
 * when measured on 2026-12-08. Three hours is that hour plus two the source
 * may miss; a file whose newest point lags further is a current
 * `fetchedAt` over a series that stopped moving.
 */
export const ALL_NEWEST_MAX_AGE = 3 * HOUR;

/** The span each history file claims — `RANGE_TO_DAYS` in cron-history. */
export const HISTORY_RANGES = {
  "1D": 1 * DAY,
  "1W": 7 * DAY,
  "1M": 30 * DAY,
  "3M": 90 * DAY,
  "1Y": 365 * DAY,
};

// === Field types ===========================================================
//
// What the app reads from each payload, and as which JSON type. Each list
// is read from the Dart model that parses the file, named above it;
// `nullable` is set exactly where that model's read is nullable (`as T?`)
// and a `null` is a state it renders. A field the app does not read is
// not listed: a type check on it would be a contract nobody relies on.
//
// The timestamps the freshness rules already read (`fetchedAt`,
// `_meta.fetchedAt`, `_meta.date`) are not repeated here — a non-string
// there is reported by `checkFreshness` as "not a timestamp", and a
// second finding for the same value would only double the row.

/** `lib/core/market/market_snapshot.dart` — `MarketSnapshot.fromJson`. */
export const MARKET_FIELDS = [
  { at: ["currency"], type: "string", nullable: true },
  { at: ["ath"], type: "number", nullable: true },
  { at: ["athDate"], type: "string", nullable: true },
  { at: ["btcDominance"], type: "number", nullable: true },
  { at: ["marketCap"], type: "number", nullable: true },
  { at: ["volume24h"], type: "number", nullable: true },
  {
    at: ["volume30d"],
    type: "object",
    nullable: true,
    fields: [
      { at: ["mean"], type: "number", nullable: true },
      { at: ["days"], type: "number", nullable: true },
    ],
  },
];

/**
 * `lib/core/history/price_history.dart` — `PriceHistory.fromJson`.
 *
 * The model skips a pair whose element is not a number rather than
 * throwing, so a wrong element type does not crash the app — it silently
 * drops points from the chart, which is why it is a finding.
 */
export const HISTORY_FIELDS = [
  // Read since #215: the ALL range states amounts and converts them from
  // the currency the file names. Nullable: without it the amounts fall
  // away and the series still renders.
  { at: ["currency"], type: "string", nullable: true },
  { at: ["timestamps"], type: "array", nullable: true, items: { type: "number" } },
  { at: ["prices"], type: "array", nullable: true, items: { type: "number" } },
];

/**
 * `lib/core/fx/fx_rates.dart` — `FxRates.fromJson`. The app reads one row
 * of the matrix, `sourceCurrency` (`USD`), and the announced list.
 */
export const FX_FIELDS = [
  { at: ["_meta"], type: "object" },
  // Nullable: without the list the model falls back to the row's own
  // codes. That the list is absent is `currencyMatrix`'s finding.
  {
    at: ["_meta", "currencies"],
    type: "array",
    nullable: true,
    items: { type: "string" },
  },
  // Not nullable, although the model survives its absence: without the
  // USD row it has no rate to convert with, so every non-USD amount on
  // the price screen falls away.
  { at: ["USD"], type: "object", values: { type: "number" } },
];

/**
 * `lib/features/network/domain/network_health_snapshot.dart`
 * (`NetworkHealthSnapshot.fromJson`), `node_count.dart` (`NodeCount.from`)
 * and `mining_pool.dart` (`MiningPool.fromJson`).
 *
 * `fullNodes.count` is nullable here and required by `allPresent` below,
 * and that is not a contradiction: the model reads a `null` count without
 * failing (the statement falls away), so its *type* is fine; that half the
 * screen then has nothing to render is the volume question.
 */
export const NETWORK_HEALTH_FIELDS = [
  { at: ["_meta"], type: "object" },
  { at: ["_meta", "sources"], type: "array", nullable: true, items: { type: "string" } },
  { at: ["fullNodes"], type: "object", nullable: true },
  { at: ["fullNodes", "count"], type: "number", nullable: true },
  { at: ["fullNodes", "percentChange24h"], type: "number", nullable: true },
  { at: ["fullNodes", "trend"], type: "string", nullable: true },
  { at: ["aggregatedHealth"], type: "string", nullable: true },
  {
    at: ["miningPools"],
    type: "array",
    items: {
      type: "object",
      fields: [
        { at: ["name"], type: "string" },
        { at: ["hashratePercent"], type: "number" },
      ],
    },
  },
];

/**
 * `lib/features/news/domain/news_feed.dart` — `NewsFeed.fromJson` and
 * `NewsItem.tryParse` (#33).
 *
 * The model drops an item whose field is missing or mistyped rather than
 * failing the list, so a wrong type does not crash the app — it silently
 * removes headlines from the News section, which is why it is a finding.
 * `tags` and `description` are in the payload and are not read, so they
 * are not checked. `_meta.fetchedAt` is the freshness rule's.
 */
export const NEWS_FIELDS = [
  { at: ["_meta"], type: "object" },
  {
    at: ["news"],
    type: "array",
    items: {
      type: "object",
      fields: [
        { at: ["id"], type: "string" },
        { at: ["title"], type: "string" },
        { at: ["url"], type: "string" },
        { at: ["source"], type: "string" },
        { at: ["publishedAt"], type: "string" },
        { at: ["sentiment"], type: "string" },
      ],
    },
  },
];

// === The table =============================================================

/**
 * Volume floors sit below the readings measured live on 2026-09-13 with
 * room for normal variation; the `history-*` densities have been stable
 * since the 2026-08-30 reading in #43. They are floors, not equality
 * checks — ADR-0005 does not guarantee the counts constant.
 *
 * `volume` is the list of content checks, not only of floors: the type
 * and time-axis checks from #42 sit in it too, because a row is the one
 * place a payload's rules are read.
 */
export const PAYLOADS = [
  {
    key: "market",
    path: "data/market.json",
    freshness: [{ at: ["fetchedAt"], maxAge: FAST_MAX_AGE, watches: "producer" }],
    // No array to count. The four scalars the price screen reports are
    // the volume signal: CoinGecko answering with nulls is this file's
    // version of collapsing.
    volume: [
      allPresent([["marketCap"], ["volume24h"], ["ath"], ["athDate"]]),
      fieldTypes(MARKET_FIELDS),
    ],
  },
  ...historyRow("1D", 200),
  ...historyRow("1W", 120),
  ...historyRow("1M", 500),
  ...historyRow("3M", 1500),
  ...historyRow("1Y", 300),
  {
    key: "history-ALL",
    path: "data/history-ALL.json",
    freshness: [{ at: ["fetchedAt"], maxAge: ALL_MAX_AGE, watches: "producer" }],
    volume: [
      sameLength(["timestamps"], ["prices"]),
      minItems(["timestamps"], ALL_MIN_POINTS),
      fieldTypes(HISTORY_FIELDS),
      timeAxis(["timestamps"], {
        startsBy: ALL_STARTS_BY,
        anchor: ["fetchedAt"],
        newestMaxAge: ALL_NEWEST_MAX_AGE,
        futureSlack: SERIES_FUTURE_SLACK,
      }),
    ],
  },
  {
    key: "fx-rates",
    path: "data/fx-rates.json",
    freshness: [
      { at: ["_meta", "fetchedAt"], maxAge: DAILY_MAX_AGE, watches: "producer" },
      {
        at: ["_meta", "date"],
        maxAge: FX_SOURCE_MAX_AGE,
        watches: "source",
        anchor: "date",
      },
    ],
    // The matrix check also holds `_meta.currencies` against the rows
    // that are actually in the file, so the header-vs-body consistency
    // `selfCount` gives the news files is covered here too.
    volume: [currencyMatrix(25), fieldTypes(FX_FIELDS)],
  },
  ...newsRow("en"),
  ...newsRow("de"),
  {
    key: "network-health",
    path: "data/network-health.json",
    freshness: [
      { at: ["_meta", "fetchedAt"], maxAge: DAILY_MAX_AGE, watches: "producer" },
    ],
    volume: [
      minItems(["miningPools"], 5),
      // `fullNodes.count` is checked but `percentChange24h` is not: since
      // #101 the Worker legitimately degrades the trend to "unknown" when
      // the 24h reference sits outside tolerance, and that is an honest
      // reading, not a collapse. A null *count* is the collapse — half the
      // network section has nothing to render.
      allPresent([["fullNodes", "count"]]),
      fieldTypes(NETWORK_HEALTH_FIELDS),
    ],
  },
];

function historyRow(range, floor) {
  return [
    {
      key: `history-${range}`,
      path: `data/history-${range}.json`,
      freshness: [
        { at: ["fetchedAt"], maxAge: FAST_MAX_AGE, watches: "producer" },
      ],
      volume: [
        // Equal length first: a mismatch is corruption the app would
        // render as a chart shifted against its own time axis, and #43
        // asks for it by name.
        sameLength(["timestamps"], ["prices"]),
        minItems(["timestamps"], floor),
        fieldTypes(HISTORY_FIELDS),
        timeAxis(["timestamps"], {
          range: HISTORY_RANGES[range],
          anchor: ["fetchedAt"],
          newestMaxAge: SERIES_NEWEST_MAX_AGE,
          oldestSlack: SERIES_OLDEST_SLACK,
          futureSlack: SERIES_FUTURE_SLACK,
        }),
      ],
    },
  ];
}

function newsRow(language) {
  return [
    {
      key: `news-${language}`,
      path: `data/news-${language}.json`,
      freshness: [
        { at: ["_meta", "fetchedAt"], maxAge: FAST_MAX_AGE, watches: "producer" },
      ],
      volume: [
        // Five, for both languages (#175). Since the fill rule the
        // pipeline tops a quiet day up to ten items from the last 72 h
        // (ADR-0006), so a thin weekend no longer reaches this floor: a
        // list below five means feeds failed or went stale, not that the
        // publishers were quiet. Before the fill rule the EN list read
        // two to five on every Sunday with all feeds answering, which is
        // why the floor sat at two.
        minItems(["news"], 5),
        selfCount(["news"], ["_meta", "itemCount"]),
        fieldTypes(NEWS_FIELDS),
      ],
    },
  ];
}
