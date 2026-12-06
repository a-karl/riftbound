# Daily entry point: refresh catalog + prices (at most one check each per day),
# build the price tables, and save today's summary CSVs.
# Safe to re-run any number of times; designed for Task Scheduler / cron:
#   Rscript scripts/run_daily.R
# Works from any directory when run with Rscript (it moves to the project root).
# Non-interactive runs append all output, messages and errors to
# logs/run_daily.log and exit with status 1 on failure.

local({
  script <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  if (length(script) == 1) setwd(file.path(dirname(normalizePath(script)), ".."))

  log_con <- NULL
  stamp <- function() format(Sys.time(), "[%Y-%m-%d %H:%M:%S]")
  if (!interactive()) {
    dir.create("logs", showWarnings = FALSE)
    log_con <- file(file.path("logs", "run_daily.log"), open = "a")
    sink(log_con, type = "output")
    sink(log_con, type = "message")
    message(stamp(), " run started")
  }

  result <- tryCatch({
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
    NULL
  }, error = function(e) {
    message("ERROR: ", conditionMessage(e))
    e
  })

  if (!is.null(log_con)) {
    message(stamp(), if (is.null(result)) " run finished OK\n" else " run FAILED\n")
    sink(type = "message")
    sink(type = "output")
    close(log_con)
    if (!is.null(result)) quit(status = 1)
  } else if (!is.null(result)) {
    stop(result)
  }
})
