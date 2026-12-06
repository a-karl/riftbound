# source() this to get `history`: all saved daily summaries stacked, as
#   history$price_summary, history$price_totals, history$card_prices
# Each has a `date` column. Run from the project root.

history <- local({
  env <- new.env()
  for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) sys.source(f, envir = env)
  env$load_price_history()
})
