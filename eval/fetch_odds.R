#### Daily NHL moneyline snapshot from the Odds API ####
## Run by .github/workflows/fetch-odds.yml once a day (16:00 UTC), or locally:
##   Rscript eval/fetch_odds.R
## Needs ODDS_API_KEY in the environment (a GitHub secret in CI). One call =
## 1 credit (1 market x 1 region) and returns every US book; the free tier
## has 500 credits a month.
##
## Appends one row per game per bookmaker to eval/data/market_odds_<season>.csv,
## with raw American odds. De-vigging and averaging happen in the report
## (eval/model_vs_market.Rmd), so the method can change without refetching.

suppressPackageStartupMessages({
  library(oddsapiR)
  library(dplyr)
  library(tidyr)
  library(readr)
})

if (!nzchar(Sys.getenv("ODDS_API_KEY"))) stop("ODDS_API_KEY is not set.")

snapshot <- Sys.time()
raw <- toa_sports_odds("icehockey_nhl", regions = "us", markets = "h2h",
                       odds_format = "american")

if (is.null(raw) || nrow(raw) == 0) {
  message("No NHL odds returned (off day?). Nothing to save.")
  quit(save = "no")
}

odds <- raw %>%
  filter(market_key == "h2h") %>%
  mutate(commence_time = as.POSIXct(commence_time, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")) %>%
  # Pre-game lines only: games already underway carry in-play odds.
  filter(commence_time > snapshot) %>%
  mutate(side = case_when(outcomes_name == home_team ~ "home_price",
                          outcomes_name == away_team ~ "away_price")) %>%
  filter(!is.na(side)) %>%
  select(event_id = id, commence_time, home_team, away_team,
         bookmaker = bookmaker_key, side, outcomes_price) %>%
  distinct(event_id, bookmaker, side, .keep_all = TRUE) %>%
  pivot_wider(names_from = side, values_from = outcomes_price) %>%
  filter(!is.na(home_price), !is.na(away_price)) %>%
  mutate(snapshot_utc = format(snapshot, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
         commence_time = format(commence_time, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")) %>%
  # Fixed column order: appends write no header, and pivot_wider orders the
  # price columns by whichever side it meets first.
  select(snapshot_utc, event_id, commence_time, home_team, away_team,
         bookmaker, home_price, away_price)

# Season = the year the season ends (2026-27 = 2027): Jul-Dec belongs to next year.
d <- as.POSIXlt(snapshot, tz = "UTC")
season <- d$year + 1900 + (d$mon + 1 >= 7)
path <- sprintf("eval/data/market_odds_%d.csv", season)
dir.create(dirname(path), showWarnings = FALSE, recursive = TRUE)
write_csv(odds, path, append = file.exists(path))

message(sprintf("Saved %d lines (%d games, %d books) to %s",
                nrow(odds), n_distinct(odds$event_id), n_distinct(odds$bookmaker), path))
