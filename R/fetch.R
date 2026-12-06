# Download raw API responses as versioned JSON snapshots.
#
# Each snapshot directory has a manifest.csv with one row per check
# (checked_at in UTC, content hash, file, whether the file was new). The
# manifest is the source of truth for "latest file" and "already checked today",
# so a re-run on the same (local) day makes no network request.
#
# Files are named <prefix>_<version>_<hash>.json. If the downloaded content
# hash matches an existing file, nothing new is written.

utc_stamp <- function(time = Sys.time()) format(time, "%Y%m%dT%H%M%S", tz = "UTC")

read_manifest <- function(path) {
  if (!file.exists(path)) {
    return(data.frame(checked_at = character(), hash = character(),
                      file = character(), is_new = logical()))
  }
  utils::read.csv(path, stringsAsFactors = FALSE)
}

append_manifest <- function(path, file, hash, is_new) {
  row <- data.frame(
    checked_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S", tz = "UTC"),
    hash = hash, file = file, is_new = is_new
  )
  utils::write.table(row, path, sep = ",", row.names = FALSE,
                     col.names = !file.exists(path), append = file.exists(path))
}

# Returns the path of the latest snapshot, downloading only if not yet checked
# today. `version(raw)` supplies the middle part of the filename.
fetch_snapshot <- function(url, dir, prefix, version = function(raw) utc_stamp()) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  manifest_path <- file.path(dir, "manifest.csv")
  manifest <- read_manifest(manifest_path)

  if (nrow(manifest) > 0) {
    latest <- file.path(dir, manifest$file[nrow(manifest)])
    checked_dates <- format(as.POSIXct(manifest$checked_at, tz = "UTC"), "%Y-%m-%d", tz = "")
    if (format(Sys.Date()) %in% checked_dates && file.exists(latest)) {
      message(prefix, ": already checked today; using ", basename(latest))
      return(latest)
    }
  }

  raw <- httr2::request(url) |>
    httr2::req_user_agent("riftbound (R httr2)") |>
    httr2::req_retry(max_tries = 3) |>
    httr2::req_perform() |>
    httr2::resp_body_raw()

  hash <- substr(rlang::hash(raw), 1, 8)
  same <- list.files(dir, pattern = sprintf("^%s_.*_%s\\.json$", prefix, hash))

  if (length(same) > 0) {
    file <- same[1]
    is_new <- FALSE
    message(prefix, ": unchanged (", file, ")")
  } else {
    file <- sprintf("%s_%s_%s.json", prefix, version(raw), hash)
    writeBin(raw, file.path(dir, file))
    is_new <- TRUE
    message(prefix, ": saved new snapshot ", file)
  }

  append_manifest(manifest_path, file, hash, is_new)
  file.path(dir, file)
}

# Refresh both data sources (at most one check per day each); returns paths.
update_data <- function() {
  list(
    catalog = fetch_snapshot(CATALOG_URL, CATALOG_DIR, "catalog", catalog_version),
    prices = fetch_snapshot(PRICES_URL, PRICES_DIR, "prices")
  )
}
