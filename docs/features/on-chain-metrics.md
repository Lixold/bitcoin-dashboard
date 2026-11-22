# Feature: on-chain and network metrics

Network data read directly from the Bitcoin network and its public
explorers. These metrics say how the network is doing, independent of the
price. They belong to the Network section and answer thesis 4; the
requirements are F04.2 to F04.9 in the
[functional requirements](../product/functional-requirements.md#thesis-4--is-the-bitcoin-network-healthy-and-secure).
Mining-pool concentration and the number of reachable nodes come from a Worker
payload (`network-health.json`) and are specified in F04.1, F04.3 and F04.4.

## Metrics

**Network health**

| Metric | Description | Source |
|---|---|---|
| Hashrate | Current mining capacity (EH/s), 7-day average | mempool.space |
| Hashrate record | 7-day average against the highest 7-day average since 2009 | mempool.space |
| Difficulty | Current mining difficulty | mempool.space |
| Difficulty adjustment | Estimated next adjustment (percent and countdown) | mempool.space |
| Block height and last block | Current height and time of the last block | mempool.space |

**Mempool and fees**

| Metric | Description | Source |
|---|---|---|
| Mempool size | Waiting transactions (count and MB) | mempool.space |
| Fee recommendation | Low, medium and high priority (sat/vB) | mempool.space |
| Fee history | Fee levels over time, as a heat map | mempool.space |

**Network activity**

| Metric | Description | Source |
|---|---|---|
| Active addresses | Unique addresses with activity in 24 h | Blockchain.com or CoinMetrics; not decided |
| Transaction volume | On-chain BTC volume in 24 h | Blockchain.com; not decided |

**Lightning Network** (optional, later): total capacity and number of active
channels, from mempool.space.

## UI concept

Every metric is a Statement (CLAUDE.md §5): a verdict, the figures it rests
on, one sentence that says what they mean, and the evidence a reader can
check the claim against. There are no bare tiles and no figure without its
sentence. The sentence is the claim; the figure is its evidence.

**The tone belongs to the band, not to the screen.** A metric that reads as
one of several levels declares those levels as a `BandScale`, and each band
carries its tone: positive, warning, negative or neutral. No metric takes its
colour from a scheme shared across the screen; the aggregated network health
status (F04.1) is a statement of its own and does not colour the metrics it
draws on. Neutral is a tone in its own right: a reading that is not good or
bad in itself says which way it goes and is not coloured. Where the issue for
a metric does not decide its bands, the slice that ships it decides them, not
this note.

**Network health**

| Metric | What the statement says | Evidence | Tone |
|---|---|---|---|
| Hashrate | How the 7-day average changed over the last week, and what that means for the computing power securing the network | The current 7-day average and the one a week earlier | A rise reads positive, a held level and an ordinary fall neutral, an unusually sharp fall warns |
| Hashrate record | How far the 7-day average is from its all-time high | The current average, the record average and the record week | Near the record reads positive; below it is the network's ordinary state and reads neutral |
| Difficulty adjustment | When the next adjustment is due and whether it will probably make mining harder or easier, by how much | How far through the 2,016-block period the estimate is, and the average block time against the ten-minute target | Neutral either way: a rise means more hashrate and harder mining, a fall the opposite, and neither is good or bad in itself |
| Block height and last block | How long ago the last block arrived, against the ten-minute target | The current height and the time of the last block | Decided in its slice |

The current difficulty is not a statement of its own: as a bare number it
says nothing. It is read through the adjustment above.

**Mempool and fees**

| Metric | What the statement says | Evidence | Tone |
|---|---|---|---|
| Mempool size | How full the queue is and what fee confirms a transaction in about an hour | The queue in blocks' worth, the transaction count, and the distance to the congestion line | Calm and normal read positive, busy warns, congested reads negative |
| Fee recommendation | Part of the mempool statement: what a fee buys. The fee that confirms in about an hour is named in its sentence | The fee for the next block, and the lowest fee, which carries no time promise, in sat/vB | Carried by the mempool statement |
| Fee history | How today's fee level compares with the recent past | The fee levels over time, as a heat map | Decided in its slice |

**Network activity**

| Metric | What the statement says | Evidence | Tone |
|---|---|---|---|
| Active addresses | Whether on-chain use is higher or lower than usual | Unique addresses with activity in 24 h, against what is usual as its slice defines it | Decided in its slice |
| Transaction volume | Whether on-chain volume is higher or lower than usual | On-chain BTC volume in 24 h, against what is usual as its slice defines it | Decided in its slice |

Each statement has its loading, empty and error state, and states the age of
its data where that changes how it reads. A history of a metric, where one is
shown, sits in the evidence of its statement rather than behind a separate
detail view.

## Data

The live metrics are fetched by the app directly from mempool.space, every 60
seconds (fees, mempool), every 5 minutes (hashrate, difficulty) or every hour
(the hashrate record, which reads the whole daily series); see
[ADR-0002](../adr/0002-data-sources-and-apis.md) and
[ADR-0005](../adr/0005-static-json-api-via-cdn.md). Nothing in this module needs
a Worker.

## Open questions

- Which of the activity metrics (active addresses, transaction volume) can be
  had reliably from a free API. The free Glassnode tier does not qualify: it
  serves weekly data only (ADR-0002).
