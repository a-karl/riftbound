# source() this to get `catalog`, a list of tidy tibbles, in your session:
#   catalog$printings, $cards, $sets, $errata, $bans, $tags, $prices
# Refreshes the raw data first (at most one check per day). Only `catalog` is
# left in the global environment. Run from the project root.

catalog <- local({
  env <- new.env()
  for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) sys.source(f, envir = env)
  files <- env$update_data()
  env$read_catalog(files$catalog, files$prices)
})
