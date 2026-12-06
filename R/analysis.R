# Price analysis for main-set cards, in TCGplayer USD.
# Scope:
#   sets      - set_type == "main"
#   printings - English; rarity common/uncommon/rare/epic; finish normal/foil;
#               not signed, not overnumbered
# Printings are collapsed to the card within each set: a card's price is the
# cheapest price across its in-scope printings on that marketplace.
#
# Fallback: cards with no TCGplayer price are estimated from the single
# marketplace that best predicts TCGplayer on cards priced in both (lowest
# residual error of log(tcgplayer) ~ log(other)). The fitted regression also
# does the currency conversion. Estimates are flagged in `price_source`.

library(dplyr)
library(tidyr)

# Returns list(card_prices, price_summary, price_totals,
#              fallback_comparison, fallback_fit)
build_price_tables <- function(catalog, target = "tcgplayer") {
  main_sets <- catalog$sets |>
    filter(set_type == "main") |>
    select(setId, set_slug)

  printings <- catalog$printings |>
    semi_join(main_sets, by = "setId") |>
    filter(
      rarity %in% c("common", "uncommon", "rare", "epic"),
      finish %in% c("normal", "foil"),
      language == "EN",
      !isSigned,
      !isOvernumbered
    ) |>
    select(printingId, cardId, card_name, set_slug, rarity)

  marketplace_names <- unique(catalog$prices$marketplace)

  # One row per card x set; cheapest price per marketplace (NA if none)
  card_wide <- printings |>
    left_join(
      pivot_wider(catalog$prices, id_cols = printingId,
                  names_from = marketplace, values_from = price),
      by = "printingId"
    ) |>
    summarise(
      .by = c(set_slug, cardId, card_name, rarity),
      n_printings = n(),
      across(all_of(marketplace_names),
             \(p) if (all(is.na(p))) NA_real_ else min(p, na.rm = TRUE))
    )

  # How well does each other marketplace predict the target? (paired cards only)
  fallback_comparison <- lapply(setdiff(marketplace_names, target), \(m) {
    d <- card_wide |> filter(.data[[target]] > 0, .data[[m]] > 0)
    fit <- lm(log(d[[target]]) ~ log(d[[m]]))
    tibble(
      marketplace = m,
      n_pairs = nrow(d),
      spearman = cor(d[[target]], d[[m]], method = "spearman"),
      r2_log = summary(fit)$r.squared,
      rmse_log = sqrt(mean(resid(fit)^2))
    )
  }) |>
    bind_rows() |>
    arrange(rmse_log)

  fallback_market <- fallback_comparison$marketplace[1]

  fit_data <- card_wide |>
    filter(.data[[target]] > 0, .data[[fallback_market]] > 0)
  fallback_fit <- lm(
    as.formula(sprintf("log(%s) ~ log(%s)", target, fallback_market)),
    data = fit_data
  )
  message(sprintf(
    "Fallback market for %s: %s (R2 on log scale = %.2f, n = %d)",
    target, fallback_market, summary(fallback_fit)$r.squared, nrow(fit_data)
  ))

  card_prices <- card_wide |>
    mutate(
      marketplace = target,
      currency = "USD",
      price_observed = .data[[target]],
      fallback_input = .data[[fallback_market]],
      price_fallback = if_else(
        is.na(price_observed) & fallback_input > 0,
        round(exp(predict(
          fallback_fit,
          newdata = tibble(!!fallback_market := fallback_input)
        )), 2),
        NA_real_
      ),
      price = coalesce(price_observed, price_fallback),
      price_source = case_when(
        !is.na(price_observed) ~ "observed",
        !is.na(price_fallback) ~ paste("estimated from", fallback_market),
        .default = "missing"
      )
    ) |>
    select(set_slug, cardId, card_name, rarity, n_printings, marketplace,
           currency, price, price_source, price_observed, fallback_input)

  summarise_prices <- function(df, ...) {
    df |>
      summarise(
        .by = c(..., marketplace, currency),
        n_cards = n(),
        n_observed = sum(price_source == "observed"),
        n_estimated = sum(startsWith(price_source, "estimated")),
        n_missing = sum(is.na(price)),
        total_price = sum(price, na.rm = TRUE),
        total_observed = sum(price_observed, na.rm = TRUE),
        mean_price = mean(price, na.rm = TRUE),
        median_price = median(price, na.rm = TRUE),
        max_price = if (n_missing < n_cards) max(price, na.rm = TRUE) else NA_real_,
        sd_price = sd(price, na.rm = TRUE)
      )
  }

  rarity_levels <- c("common", "uncommon", "rare", "epic")

  list(
    card_prices = card_prices,
    price_summary = card_prices |>
      summarise_prices(set_slug, rarity) |>
      arrange(set_slug, factor(rarity, rarity_levels)),
    price_totals = card_prices |>
      summarise_prices(set_slug) |>
      arrange(set_slug),
    fallback_comparison = fallback_comparison,
    fallback_fit = fallback_fit
  )
}
