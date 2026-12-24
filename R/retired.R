# County codes that Census used in earlier years but that no longer exist.
#
# The crosswalk is built on 2024 counties. Data from earlier years carries a
# few codes that have since been renamed, merged or replaced (16 between the
# 2000 census and the 2019-2023 ACS). Each gets a region here so that older
# data joins with nothing left over.
#
# Effective dates and the nature of each change come from the Census Bureau's
# "Substantial Changes to Counties and County Equivalent Entities: 1970-Present"
# pages and, for Connecticut, its "Final Change to County Equivalents in
# Connecticut" notice. Each row carries its source URL.
#
# One lookup serves every year because no code in this period moved to a
# different region. One code was reused: 02195 was Petersburg Census Area from
# 2008 and Petersburg Borough, with different boundaries, from 2013. Both are
# in Alaska, so the region is the same.

read_retired_counties <- function(path = file.path(project_root(), "data-raw", "retired_counties.csv")) {
  readr::read_csv(path, col_types = "cccciiccc")
}

#' Give each retired county a region.
#'
#' A county that was renamed or absorbed names its successor and inherits
#' that region, so it can never drift from the current crosswalk. A county
#' that was split or replaced by several units states its region outright.
#' @param retired from read_retired_counties()
#' @param current tibble(geoid, region_id): the current crosswalk
#' @return tibble(geoid, county_name, state_abbr, region_id, last_year)
resolve_retired_counties <- function(retired, current, regions) {
  has_successor <- !is.na(retired$successor_geoid)
  has_region <- !is.na(retired$region_id)
  unclear <- retired$geoid[has_successor == has_region]
  if (length(unclear) > 0) {
    stop("retired_counties.csv rows need a successor_geoid or a region_id, not both and not neither: ", paste(unclear, collapse = ", "))
  }
  unknown <- setdiff(retired$successor_geoid[has_successor], current$geoid)
  if (length(unknown) > 0) {
    stop("retired_counties.csv names successors that are not in the crosswalk: ", paste(unknown, collapse = ", "))
  }
  bad_region <- setdiff(retired$region_id[has_region], regions$region_id)
  if (length(bad_region) > 0) {
    stop("retired_counties.csv names region ids that do not exist: ", paste(bad_region, collapse = ", "))
  }
  still_current <- intersect(retired$geoid, current$geoid)
  if (length(still_current) > 0) {
    stop("retired_counties.csv lists codes that are still current: ", paste(still_current, collapse = ", "))
  }

  retired |>
    dplyr::left_join(dplyr::select(current, successor_geoid = geoid, successor_region = region_id), by = "successor_geoid") |>
    dplyr::mutate(region_id = dplyr::coalesce(region_id, successor_region)) |>
    dplyr::select(geoid, county_name, state_abbr, region_id, last_year)
}
