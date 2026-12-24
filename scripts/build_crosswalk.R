# Build the crosswalk files in data/. Run from the project root:
#
#   Rscript scripts/build_crosswalk.R              reuse cached pixel votes
#   Rscript scripts/build_crosswalk.R --resample   re-read the map images
#
# Reading the images needs the article's maps under source/img/, which are
# not in this repository. Without --resample the build only needs the cached
# votes, so editing a rule or an override and rebuilding takes a few seconds.
#
# Writes:
#   data/county_region_crosswalk.csv            2024 counties
#   data/county_region_crosswalk_all_years.csv  plus county codes retired since 2000
#   data-raw/review.csv                         counties still needing a decision

suppressPackageStartupMessages({
  library(dplyr)
  library(sf)
})
source("load.R")

crosswalk_columns <- c(
  "geoid", "county_name", "state_abbr", "region_id", "region_name", "group",
  "capital", "method", "confidence"
)

counties <- load_county_frame()
regions <- read_regions()

# Steps 1 and 2: georeference the maps and read every county's color.
votes_cache <- file.path("source", "cache", "votes.rds")
resample <- "--resample" %in% commandArgs(trailingOnly = TRUE)
if (resample || !file.exists(votes_cache)) {
  votes <- sample_all_maps(counties, regions)
  saveRDS(votes, votes_cache)
} else {
  votes <- readRDS(votes_cache)
}

# Steps 3 to 5: apply the text rules, settle weak reads, apply overrides.
assembled <- assemble_crosswalk(votes, counties, regions, read_text_rules(), read_manual_overrides())

# Anything still unsettled is listed for a person to resolve. A county with
# no region at all stops the build, so an incomplete crosswalk is never written.
review <- review_list(assembled, votes, regions)
readr::write_csv(review, file.path("data-raw", "review.csv"))
unconfirmed <- assembled$geoid[assembled$needs_confirmation]
if (length(unconfirmed) > 0) {
  message(
    "Low-confidence manual calls not yet confirmed by a person: ", paste(unconfirmed, collapse = ", "),
    ". Mark them reviewed in data-raw/manual_overrides.csv once checked."
  )
}
if (anyNA(assembled$region_id)) {
  stop(
    sum(is.na(assembled$region_id)), " counties have no region. See data-raw/review.csv, ",
    "add a row for each to data-raw/manual_overrides.csv, and rebuild."
  )
}

crosswalk <- assembled |>
  select(all_of(crosswalk_columns)) |>
  mutate(confidence = round(confidence, 3))
readr::write_csv(crosswalk, file.path("data", "county_region_crosswalk.csv"))

# Step 6: add the county codes used in earlier years.
retired <- resolve_retired_counties(read_retired_counties(), crosswalk, regions) |>
  left_join(select(regions, region_id, region_name, group, capital), by = "region_id") |>
  mutate(method = "retired_code", confidence = NA_real_, retired = TRUE)
crosswalk |>
  mutate(retired = FALSE, last_year = NA_integer_) |>
  bind_rows(retired) |>
  arrange(geoid) |>
  readr::write_csv(file.path("data", "county_region_crosswalk_all_years.csv"))

method_counts <- table(crosswalk$method)
message(
  nrow(crosswalk), " counties written. By method: ",
  paste(names(method_counts), method_counts, collapse = ", "), ". ",
  "Still to review: ", nrow(review), ". Retired codes in the all-years file: ", nrow(retired), "."
)
