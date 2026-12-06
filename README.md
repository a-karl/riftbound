# riftbound

Daily snapshots of Riftbound card data and TCGplayer-based price summaries, built on the public [OpenRift](https://openrift.app) API.

The project does three things:

1. **Fetches** the card catalog (`/api/v1/catalog`) and prices (`/api/v1/prices`) as raw, versioned JSON snapshots.
2. **Flattens** them into tidy tibbles you can analyse in R.
3. **Summarises** prices by set and rarity once a day and saves each day as a CSV, so a price history accumulates for time-series work.

## Quick start

Requires R >= 4.1 and these packages (dplyr >= 1.1):

```r
install.packages(c("httr2", "jsonlite", "rlang", "dplyr", "tidyr", "purrr", "tibble"))
```

Open `riftbound.Rproj` (or set the working directory to the project root), then:

```r
# Latest catalog + prices as a list of tibbles (refreshes data first)
source("scripts/load_data.R")
catalog$printings   # one row per printing, joined to card and set info
catalog$prices      # one row per printing x marketplace

# All saved daily summaries stacked, for time series
source("scripts/load_price_history.R")
history$price_totals
```

Run the full daily job (fetch, analyse, save) with:

```r
source("scripts/run_daily.R")
```

or from a terminal: `Rscript scripts/run_daily.R`. It can run from any directory and is safe to re-run: each source is checked at most once per local day, and a day's summary is written once.

## Project layout

```
R/                      functions only (no side effects when sourced)
  config.R              URLs, data paths, table names
  fetch.R               download snapshots; manifest of checks
  catalog.R             JSON -> tidy tibbles
  analysis.R            price tables and TCGplayer fallback model
  history.R             save and combine daily summaries
scripts/
  run_daily.R           scheduled entry point
  load_data.R           source() to get `catalog`
  load_price_history.R  source() to get `history`
data/
  catalog/              raw catalog JSON + manifest.csv       (git-ignored)
  prices/               raw prices JSON  + manifest.csv       (git-ignored)
  summary/              daily CSV summaries, one folder per table
```

## Data

### Raw snapshots

Files are named `<source>_<version>_<hash>.json`.

- `catalog_<YYYYMMDD>_<hash>.json`: the date is the newest record in the catalog (the API has no version field, but ids are UUIDv7 and embed a creation time). The hash is of the full response, so edits to existing records still create a new version.
- `prices_<UTC timestamp>_<hash>.json`: when that content was first downloaded.

Each folder has a `manifest.csv` logging every check (`checked_at` in UTC, `hash`, `file`, `is_new`). The last row identifies the latest file. If the downloaded content is identical to an existing file, no new file is written.

### Daily summaries

`data/summary/<table>/<table>_<YYYY-MM-DD>.csv`, for these tables:

| Table | One row per |
|---|---|
| `price_summary` | set x rarity |
| `price_totals` | set |
| `card_prices` | card x set |

Every row also has `date` (run date), `snapshot_time` (UTC time of the prices file used), `fallback_market` and `fallback_r2_log`. Summaries include `n_cards`, `n_observed`, `n_estimated`, `n_missing`, `total_price`, `total_observed`, and mean, median, max and sd of price. All prices are TCGplayer USD.

## Methodology

- **Scope:** main sets (`set_type == "main"`); English printings only; rarity common, uncommon, rare or epic; finish normal or foil; not signed; not overnumbered.
- **Card price:** printings are collapsed to the card within each set. A card's price is the cheapest price among its in-scope printings.
- **Fallback for missing prices:** a card with no TCGplayer price is estimated from the one other marketplace that best predicts TCGplayer on cards priced in both (lowest residual error of `log(tcgplayer) ~ log(other)`). The fitted regression also converts currency. Estimates are flagged in `card_prices$price_source` (`observed`, `estimated from <market>`, or `missing`), and `price_totals` reports both `total_price` (with estimates) and `total_observed`.
- **No outlier removal.** Extreme listings are kept deliberately, so means and totals can be dominated by a few cards; compare with `median_price`.
- **Price units:** the API returns integer minor units (cents); the tidy tables divide by 100.

## Scheduling (Windows)

Create a daily task with Task Scheduler (adjust the Rscript path and time):

```
schtasks /Create /SC DAILY /ST 09:00 /TN "riftbound daily" /TR "\"C:\PROGRA~1\R\R-4.6.0\bin\x64\Rscript.exe\" \"C:\path\to\riftbound\scripts\run_daily.R\""
```

On macOS or Linux, use cron: `0 9 * * * Rscript /path/to/riftbound/scripts/run_daily.R`.

The API only serves current data, so a day the job doesn't run can't be backfilled.

## Caveats

- The summary of a day reflects the API's most recent data, not necessarily a new price update; check `snapshot_time` to see when the prices content last changed.
- Prices come from third-party marketplaces and may be missing, stale or placeholder values. Marketplace coverage varies, and TCGplayer prices are absent for a small share of cards (those are filled by the fallback).
- This project is not affiliated with OpenRift, Riot Games or any marketplace.
