# Privacy

Bitcoin Dashboard has no accounts and no server of its own that the app
can write to. This file states, for the app and for everything this
repository runs on its behalf, which hosts are contacted and why, what is
stored on the device, and what never happens.

It is also the **host allowlist**: the table below is read by the
`Privacy Gate` check in `tools/privacy-gate/`, and the app links to it from
Settings → About → Data sources, so its format and its heading are part of
the contract — see [Format](#format) before editing it. The
reasoning behind each source is in
[ADR-0002](docs/adr/0002-data-sources-and-apis.md); this file is the list,
the ADR is the decision.

---

## Allowlist

Every host a component of this repository opens a connection to. One row
per host and component: a host used by two components has two rows.

<!-- allowlist:begin -->
| Host | Component | Purpose | Covered by |
|---|---|---|---|
| `api.binance.com` | `app` | Live BTC price | [ADR-0002](docs/adr/0002-data-sources-and-apis.md) |
| `mempool.space` | `app` | Mempool and fees, difficulty adjustment, hashrate, hashrate record, live BTC price (fallback) | [ADR-0002](docs/adr/0002-data-sources-and-apis.md) |
| `api.alternative.me` | `app` | Fear & Greed index | [ADR-0002](docs/adr/0002-data-sources-and-apis.md) |
| `data.bitcoin-dashboard.app` | `app` | Published payloads: market snapshot, price history, network health, FX rates | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0005](docs/adr/0005-static-json-api-via-cdn.md) |
| `api.coingecko.com` | `workers/cron-history` | Price history and market snapshot | [ADR-0002](docs/adr/0002-data-sources-and-apis.md) |
| `mempool.space` | `workers/cron-history` | Latest price, and the close of a week it has to fill, for the weekly long-range history | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0009](docs/adr/0009-long-range-price-history.md) |
| `www.ecb.europa.eu` | `workers/cron-fx-rates` | Daily euro reference rates | [ADR-0002](docs/adr/0002-data-sources-and-apis.md) |
| `bitcoinmagazine.com` | `workers/cron-news-en` | RSS feed | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0006](docs/adr/0006-news-filtering-and-lexicon-tagging.md) |
| `cointelegraph.com` | `workers/cron-news-en` | RSS feed | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0006](docs/adr/0006-news-filtering-and-lexicon-tagging.md) |
| `www.theblock.co` | `workers/cron-news-en` | RSS feed | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0006](docs/adr/0006-news-filtering-and-lexicon-tagging.md) |
| `www.newsbtc.com` | `workers/cron-news-en` | RSS feed | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0006](docs/adr/0006-news-filtering-and-lexicon-tagging.md) |
| `www.coindesk.com` | `workers/cron-news-en` | RSS feed | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0006](docs/adr/0006-news-filtering-and-lexicon-tagging.md) |
| `www.blocktrainer.de` | `workers/cron-news-de` | RSS feed | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0006](docs/adr/0006-news-filtering-and-lexicon-tagging.md) |
| `bitcoinblog.de` | `workers/cron-news-de` | RSS feed | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0006](docs/adr/0006-news-filtering-and-lexicon-tagging.md) |
| `www.btc-echo.de` | `workers/cron-news-de` | RSS feed | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0006](docs/adr/0006-news-filtering-and-lexicon-tagging.md) |
| `cryptomonday.de` | `workers/cron-news-de` | RSS feed | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0006](docs/adr/0006-news-filtering-and-lexicon-tagging.md) |
| `btcnodes.io` | `workers/cron-network-stats` | Reachable-node census | [ADR-0002](docs/adr/0002-data-sources-and-apis.md) |
| `mempool.space` | `workers/cron-network-stats` | Mining-pool shares over 24 h | [ADR-0002](docs/adr/0002-data-sources-and-apis.md) |
| `data.bitcoin-dashboard.app` | `tools/cdn-watchdog` | Reads the published payloads it checks | [CLAUDE.md §6](CLAUDE.md#the-cdn-watchdog) |
| `api.github.com` | `tools/cdn-watchdog` | Opens and comments on its one issue, through the `gh` CLI | [CLAUDE.md §6](CLAUDE.md#the-cdn-watchdog) |
| `mempool.space` | `tools/history-seed` | Full price history since 2010, read once to seed the weekly long-range history | [ADR-0002](docs/adr/0002-data-sources-and-apis.md), [ADR-0009](docs/adr/0009-long-range-price-history.md) |
<!-- allowlist:end -->

The Workers write their output to R2 through a Worker binding, not over a
host of their own, so the bucket has no row. Build, CI and deploy
tooling (pub.dev, npm, GitHub Actions, the Cloudflare API during a
deploy) ships to nobody and is not listed.

### Named, never contacted

Hosts that appear in code — a URL literal or a header value — without
anything opening a connection to them. They are listed so a scanner can
tell them from an unlisted host. Hosts named only in comments, in
documentation or in user-facing copy (the ARB files) are neither
contacted nor code, and are not listed.

<!-- named-only:begin -->
| Host | Where | Why it appears |
|---|---|---|
| `alternative.me` | `app` | Name of the Fear & Greed source in Settings → About; the connection goes to `api.alternative.me` |
| `bitcoin-dashboard.app` | `app`, `workers/_shared` | Contact address inside the `User-Agent` header |
| `github.com` | `app`, `tools/cdn-watchdog` | About links handed to the platform browser ([SECURITY.md](SECURITY.md#threat-model-notes)); contact address inside the watchdog's `User-Agent` |
<!-- named-only:end -->

A link the app hands to the platform browser is not a connection the
app makes — the browser makes it, and reads nothing back into the app.
Link targets therefore belong here, not in the allowlist.

One of those links carries values: **Report a problem** opens a GitHub
issue form with the app version, the platform (`macOS`, `Windows`,
`Linux`, `iOS`, `Android` or `Web`) and the app language with its region
(for example `de-CH`, the region the number format follows) already in
the URL, so the tester does not have to type them. Nothing else goes into
it — no OS version, no device model, no identifier. These values reach
GitHub as part of the address the browser opens; no issue is filed unless
the tester signs in and submits the form, where every value can still be
changed or cleared first.

---

## What never happens

- **No accounts.** There is no login, no session and no user identity
  anywhere in the code.
- **No analytics, no telemetry.** Nothing reports usage to the maintainer
  or to a third party, and no analytics or advertising SDK is a
  dependency.
- **No crash reporting, no remote logging.** Errors stay on the device;
  the Workers log to Cloudflare's own log for their run, which holds no
  data about app users because no app user ever talks to a Worker.
- **No identifier that correlates a user across requests.** Requests
  carry no cookie, no auth header, no device ID and no query string that
  is specific to the user. Every app on every device sends the same
  `User-Agent`. What a host sees is what it sees for any HTTPS request:
  the IP address and the time.
- **No write path.** The app only issues `GET` requests. Nothing it
  sends is stored by this project.

---

## What stays on the device

Two local [Hive](https://pub.dev/packages/hive_ce) boxes inside the
platform's per-app sandbox:

<!-- boxes:begin -->
| Box | What it holds |
|---|---|
| `settings_v1` | Three preferences: language, fiat currency and theme |
| `cdn_cache_v1` | The last successful copy of each CDN payload and of the Fear & Greed index, with the time it was fetched, so a failed fetch can still show it. The live price and the mempool.space reads are not cached |
<!-- boxes:end -->

Neither box is uploaded, synced or backed up by the app. Removing the app
removes both.

---

## Format

The privacy gate parses this file, so these rules hold:

- The allowlist is the one Markdown table between
  `<!-- allowlist:begin -->` and `<!-- allowlist:end -->`; the named-only
  list is the one between `<!-- named-only:begin -->` and
  `<!-- named-only:end -->`; the box list is the one between
  `<!-- boxes:begin -->` and `<!-- boxes:end -->`. Each marker stands on a
  line of its own.
- The first row in each block is the header, the second the separator.
  Every row after them is one entry.
- In the allowlist and the named-only list, the first cell is an exact,
  lower-case hostname in backticks — no
  scheme, port, path or wildcard.
- In the allowlist, the second cell is one component in backticks: `app`,
  or the repository path of a Worker (`workers/cron-…`) or a tool
  (`tools/…`). In the named-only list it is one or more components, each
  in its own backticks, separated by `, `; there `workers/_shared` is a
  component too.
- In the box list, the first cell is the exact Hive box name in
  backticks. The app opens no box that is not listed there.
- The remaining cells are prose and are not parsed.

A new host lands as a row here and as an entry in
[ADR-0002](docs/adr/0002-data-sources-and-apis.md), in the same pull
request as the code that contacts it (`CLAUDE.md` §1). The app names no
host itself: Settings → About → Data sources opens this file at the
`## Allowlist` heading (`AppInfo.dataSourcesUrl` in
`lib/core/app_info.dart`), so that heading keeps its text, and
`test/core/app_info_test.dart` fails when it does not.
