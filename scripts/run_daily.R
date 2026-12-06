# Daily entry point: refresh catalog + prices (at most one check each per day),
# build the price tables, and save today's summary CSVs.
# Safe to re-run any number of times; designed for Task Scheduler / cron:
#   Rscript scripts/run_daily.R
# Works from any directory when run with Rscript (it moves to the project root).

local({
  script <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  if (length(script) == 1) setwd(file.path(dirname(normalizePath(script)), ".."))

  env <- new.env()
  for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) sys.source(f, envir = env)

  with(env, {
    files <- update_data()

    if (summary_saved()) {
      message("Daily summary for ", Sys.Date(), " already saved; nothing to do.")
    } else {
      catalog <- read_catalog(files$catalog, files$prices)
      results <- build_price_tables(catalog)
      save_daily_summary(results, snapshot_time = max(catalog$prices$snapshot_time))
    }
  })
})
