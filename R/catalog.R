# Catalog and price snapshots -> tidy tibbles.

# UUIDv7: the first 48 bits are a unix timestamp in milliseconds
uuid7_time <- function(ids) {
  hex <- substr(gsub("-", "", ids), 1, 12)
  ms <- vapply(hex, function(h) {
    sum(strtoi(strsplit(h, "")[[1]], 16L) * 16^(11:0))
  }, numeric(1))
  as.POSIXct(ms / 1000, origin = "1970-01-01", tz = "UTC")
}

# Catalog version label: date of the newest id (latest added set/card/printing).
# The filename also carries a content hash, which catches edits with no new ids.
catalog_version <- function(raw) {
  cat <- jsonlite::fromJSON(rawToChar(raw), simplifyVector = FALSE)
  ids <- c(
    vapply(cat$sets, \(s) s$id, character(1)),
    names(cat$cards),
    vapply(cat$printings, \(p) p$cardId, character(1))
  )
  format(max(uuid7_time(ids), na.rm = TRUE), "%Y%m%d")
}

# NULL -> NA; vectors/lists -> "a; b"
scalar <- function(x) {
  if (is.null(x) || length(x) == 0) return(NA)
  if (is.list(x)) x <- unlist(x)
  if (length(x) > 1) paste(x, collapse = "; ") else x
}

bind_rows_list <- function(x) purrr::list_rbind(unname(x))

# Returns a list of tibbles: printings, cards, sets, errata, bans, tags, prices
read_catalog <- function(catalog_file, prices_file) {
  catalog <- jsonlite::fromJSON(catalog_file, simplifyVector = FALSE)
  bind <- bind_rows_list

  sets <- purrr::map(catalog$sets, \(s) {
    tibble::tibble(
      setId = scalar(s$id),
      set_slug = scalar(s$slug),
      set_name = scalar(s$name),
      set_type = scalar(s$setType)
    )
  }) |> bind()

  # Cards are keyed by id
  cards <- purrr::imap(catalog$cards, \(card, id) {
    tibble::tibble(
      cardId = id,
      card_slug = scalar(card$slug),
      card_name = scalar(card$name),
      types = scalar(card$types),
      super_types = scalar(card$superTypes),
      domains = scalar(card$domains),
      energy = scalar(card$energy),
      might = scalar(card$might),
      power = scalar(card$power),
      keywords = scalar(card$keywords)
    )
  }) |> bind()

  errata <- purrr::imap(catalog$cards, \(card, id) {
    purrr::map(card$errata, \(e) {
      tibble::tibble(
        cardId = id,
        language = scalar(e$language),
        corrected_rules_text = scalar(e$correctedRulesText),
        corrected_effect_text = scalar(e$correctedEffectText),
        source = scalar(e$source),
        source_url = scalar(e$sourceUrl),
        effective_date = scalar(e$effectiveDate)
      )
    }) |> bind()
  }) |> bind()

  bans <- purrr::imap(catalog$cards, \(card, id) {
    purrr::map(card$bans, \(b) {
      tibble::tibble(
        cardId = id,
        format_id = scalar(b$formatId),
        format_name = scalar(b$formatName),
        banned_at = scalar(b$bannedAt),
        reason = scalar(b$reason)
      )
    }) |> bind()
  }) |> bind()

  tag_categories <- tibble::tibble(
    tag = names(catalog$tagCategoryMap),
    tag_category = unlist(catalog$tagCategoryMap, use.names = FALSE)
  )

  tags <- purrr::imap(catalog$cards, \(card, id) {
    tg <- unlist(card$tags)
    if (length(tg) == 0) return(NULL)
    tibble::tibble(cardId = id, tag = tg)
  }) |>
    bind() |>
    dplyr::left_join(tag_categories, by = "tag")

  # Printings are keyed by id
  printings <- purrr::imap(catalog$printings, \(p, id) {
    tibble::tibble(
      printingId = id,
      shortCode = scalar(p$shortCode),
      publicCode = scalar(p$publicCode),
      cardId = scalar(p$cardId),
      setId = scalar(p$setId),
      rarity = scalar(p$rarity),
      finish = scalar(p$finish),
      artVariant = scalar(p$artVariant),
      isSigned = scalar(p$isSigned),
      isOvernumbered = scalar(p$isOvernumbered),
      markers = scalar(p$markers),
      distribution_channels = scalar(purrr::map(p$distributionChannels, "channel")),
      artist = scalar(p$artist),
      printedName = scalar(p$printedName),
      printedRulesText = scalar(p$printedRulesText),
      printedEffectText = scalar(p$printedEffectText),
      flavorText = scalar(p$flavorText),
      printedYear = scalar(p$printedYear),
      language = scalar(p$language),
      canonicalRank = scalar(p$canonicalRank),
      size = scalar(p$size),
      image_id = scalar(purrr::map(p$images, "imageId")),
      comment = scalar(p$comment)
    )
  }) |>
    bind() |>
    dplyr::left_join(cards, by = "cardId") |>
    dplyr::left_join(sets, by = "setId")

  list(
    printings = printings,
    cards = cards,
    sets = sets,
    errata = errata,
    bans = bans,
    tags = tags,
    prices = read_prices(prices_file)
  )
}

# Long format, one row per printing x marketplace. The API gives integer minor
# units (cents); `price` is in major units. snapshot_time comes from the
# filename (when this content was first downloaded).
read_prices <- function(prices_file) {
  raw <- jsonlite::fromJSON(prices_file, simplifyVector = FALSE)
  snapshot_time <- as.POSIXct(
    sub("^prices_(\\d{8}T\\d{6})_.*$", "\\1", basename(prices_file)),
    format = "%Y%m%dT%H%M%S", tz = "UTC"
  )
  currencies <- tibble::enframe(unlist(raw$currencies), "marketplace", "currency")

  purrr::imap(raw$prices, \(p, id) {
    tibble::tibble(
      printingId = id,
      marketplace = names(p),
      price_minor = as.integer(unlist(p))
    )
  }) |>
    bind_rows_list() |>
    dplyr::left_join(currencies, by = "marketplace") |>
    dplyr::mutate(price = price_minor / 100, snapshot_time = snapshot_time)
}
