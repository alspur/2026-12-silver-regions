# Build data/county_region_crosswalk.csv. Run from the project root:
#   Rscript R/build_crosswalk.R            (reuses cached pixel votes)
#   Rscript R/build_crosswalk.R --resample (re-reads the map images)
#
# Needs the article's map images under source/img/ (see README).

suppressPackageStartupMessages({
  library(dplyr)
  library(sf)
})
for (f in setdiff(list.files("R", pattern = "\\.R$", full.names = TRUE), "R/build_crosswalk.R")) source(f)

counties <- load_county_frame()
regions <- read_regions()
rules <- read_text_rules()
overrides <- read_manual_overrides()

votes_cache <- file.path("source", "cache", "votes.rds")
if (file.exists(votes_cache) && !"--resample" %in% commandArgs(trailingOnly = TRUE)) {
  votes <- readRDS(votes_cache)
} else {
  votes <- sample_all_maps(counties, regions)
  saveRDS(votes, votes_cache)
}

assembled <- assemble_crosswalk(votes, counties, regions, rules, overrides)
review <- review_list(assembled, votes, regions)
readr::write_csv(review, file.path("data-raw", "review.csv"))

if (anyNA(assembled$region_id)) {
  message(sum(is.na(assembled$region_id)), " counties have no region yet; see data-raw/review.csv.")
}

crosswalk <- assembled |>
  select(geoid, county_name, state_abbr, region_id, region_name, group, capital, method, confidence, needs_confirmation) |>
  mutate(confidence = round(confidence, 3))
readr::write_csv(crosswalk, file.path("data", "county_region_crosswalk.csv"))

# The same crosswalk plus county codes used in earlier years, for joining
# data from 2000 onward.
retired <- resolve_retired_counties(read_retired_counties(), crosswalk, regions) |>
  left_join(select(regions, region_id, region_name, group, capital), by = "region_id") |>
  mutate(method = "retired_code", confidence = NA_real_, needs_confirmation = FALSE, retired = TRUE)
crosswalk |>
  mutate(retired = FALSE, last_year = NA_integer_) |>
  bind_rows(retired) |>
  arrange(geoid) |>
  readr::write_csv(file.path("data", "county_region_crosswalk_all_years.csv"))

message(
  nrow(assembled), " counties written. By method: ",
  paste(names(table(assembled$method)), table(assembled$method), sep = " ", collapse = ", "),
  ". Still to review: ", nrow(review), ". Retired codes added to the all-years file: ", nrow(retired), "."
)
