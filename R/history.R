# Daily summary snapshots: save one dated CSV per table, combine for time series.
# Layout: data/summary/<table>/<table>_<YYYY-MM-DD>.csv

summary_files <- function(date = Sys.Date(), dir = SUMMARY_DIR) {
  stats::setNames(
    file.path(dir, SUMMARY_TABLES, sprintf("%s_%s.csv", SUMMARY_TABLES, format(date))),
    SUMMARY_TABLES
  )
}

summary_saved <- function(date = Sys.Date(), dir = SUMMARY_DIR) {
  all(file.exists(summary_files(date, dir)))
}

# `results` is the list from build_price_tables(). Every row gets `date` (run
# date, local), `snapshot_time` (UTC time of the prices file used), and the
# fallback market with its fit quality.
save_daily_summary <- function(results, snapshot_time, date = Sys.Date(), dir = SUMMARY_DIR) {
  meta <- list(
    date = date,
    snapshot_time = format(snapshot_time, "%Y-%m-%d %H:%M:%S", tz = "UTC"),
    fallback_market = results$fallback_comparison$marketplace[1],
    fallback_r2_log = round(results$fallback_comparison$r2_log[1], 4)
  )
  files <- summary_files(date, dir)

  for (nm in SUMMARY_TABLES) {
    df <- results[[nm]]
    for (col in rev(names(meta))) df[[col]] <- meta[[col]]
    df <- df[c(names(meta), setdiff(names(df), names(meta)))]
    dir.create(dirname(files[[nm]]), recursive = TRUE, showWarnings = FALSE)
    utils::write.csv(df, files[[nm]], row.names = FALSE, na = "")
    message("Saved ", files[[nm]])
  }
  invisible(files)
}

# Stack all saved days; returns list(price_summary, price_totals, card_prices)
load_price_history <- function(dir = SUMMARY_DIR) {
  out <- lapply(SUMMARY_TABLES, \(nm) {
    files <- list.files(file.path(dir, nm), pattern = "\\.csv$", full.names = TRUE)
    if (length(files) == 0) return(NULL)
    df <- do.call(rbind, lapply(files, utils::read.csv, stringsAsFactors = FALSE))
    df$date <- as.Date(df$date)
    df[order(df$date), ]
  })
  stats::setNames(out, SUMMARY_TABLES)
}
