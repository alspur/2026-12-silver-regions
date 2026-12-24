# Working with the finished crosswalk: read it, get region shapes, pull ACS
# data by region, and draw the map. Nothing here needs the article's images.

#' Read the county-to-region crosswalk.
#'
#' @param all_years FALSE (default) returns the 2024 counties only, one row
#'   per place, which is what you want for mapping or counting counties.
#'   TRUE adds county codes that Census used in earlier years (old
#'   Connecticut counties, Shannon County SD and so on), which is what you
#'   want for joining data from any year back to 2000. Those rows have
#'   `retired = TRUE` and `last_year`, the last data year the code appeared in.
read_crosswalk <- function(path = NULL, all_years = FALSE) {
  if (is.null(path)) {
    file <- if (all_years) "county_region_crosswalk_all_years.csv" else "county_region_crosswalk.csv"
    path <- file.path(project_root(), "data", file)
  }
  # Only the all-years file has `retired` and `last_year`; naming a column
  # the file lacks makes readr warn, so the types are set per file.
  types <- list(geoid = "c", region_id = "i", confidence = "d", needs_confirmation = "l", retired = "l", last_year = "i")
  header <- names(readr::read_csv(path, n_max = 0, show_col_types = FALSE))
  crosswalk <- readr::read_csv(
    path,
    col_types = do.call(readr::cols, c(types[intersect(names(types), header)], list(.default = "c")))
  )
  if (!"retired" %in% names(crosswalk)) {
    crosswalk$retired <- FALSE
    crosswalk$last_year <- NA_integer_
  }
  crosswalk
}

ISLAND_AREA_FIPS <- c("60", "66", "69", "78") # American Samoa, Guam, CNMI, USVI
TERRITORY_FIPS <- c(ISLAND_AREA_FIPS, "72") # plus Puerto Rico

#' Counties with their region attached, optionally moved for display.
#'
#' With `shift = TRUE`, Alaska, Hawaii and Puerto Rico are moved and rescaled
#' to sit below the lower 48 (tigris::shift_geometry). The island areas cannot
#' be placed that way, so they are dropped from shifted output with a message.
region_counties <- function(include_territories = FALSE, shift = TRUE) {
  counties <- load_county_frame() |>
    dplyr::inner_join(read_crosswalk() |> dplyr::select(geoid, region_id), by = "geoid")
  if (!include_territories) {
    counties <- counties[!counties$state_fips %in% TERRITORY_FIPS, ]
  }
  if (shift) {
    if (any(counties$state_fips %in% ISLAND_AREA_FIPS)) {
      message(
        "shift = TRUE cannot place Guam, the Northern Mariana Islands, American Samoa ",
        "or the U.S. Virgin Islands; they are left out. Use shift = FALSE for true coordinates."
      )
      counties <- counties[!counties$state_fips %in% ISLAND_AREA_FIPS, ]
    }
    counties <- suppressMessages(tigris::shift_geometry(counties, geoid_column = "geoid"))
  }
  counties
}

#' One polygon per region.
#' @return sf with region_id, region_name, group, capital, fill_hex, geometry
region_sf <- function(include_territories = FALSE, shift = TRUE) {
  region_counties(include_territories, shift) |>
    sf::st_make_valid() |>
    dplyr::summarise(geometry = sf::st_union(geometry), .by = region_id) |>
    sf::st_make_valid() |>
    dplyr::left_join(
      read_regions() |> dplyr::select(region_id, region_name, group, capital, fill_hex),
      by = "region_id"
    ) |>
    dplyr::arrange(region_id) |>
    dplyr::select(region_id, region_name, group, capital, fill_hex, geometry)
}

#' Can each ACS variable be added up across counties?
#'
#' Counts and aggregates can. Medians, means, rates, ratios and per capita
#' figures cannot: a region's median is not recoverable from county medians.
#' @param labels variable metadata from tidycensus::load_variables()
is_summable_acs <- function(variables, labels) {
  found <- match(variables, labels$name)
  if (anyNA(found)) {
    stop("Not found in the ACS variable list: ", paste(variables[is.na(found)], collapse = ", "))
  }
  # Whole words only, so "Means of Transportation" and "Separated" are not
  # caught. "ratio" and "percent" are deliberately absent: in the detailed
  # tables they name count buckets ("Ratio of Income to Poverty Level",
  # "50.0 percent or more"), while true ratios are published as medians.
  statistic <- "\\b(median|mean|average|per capita|gini|quintiles?|rates?)\\b"
  text <- paste(labels$label[found], labels$concept[found])
  !grepl(statistic, text, ignore.case = TRUE)
}

#' ACS 5-year estimates by region.
#'
#' @param variables ACS detailed-table variable ids, e.g. "B01003_001".
#' @param year end year of the 5-year file; 2024 is the 2020-2024 ACS. Any
#'   year from 2009 (the first 5-year file) works: county codes since retired
#'   are mapped to their region.
#' @param summary "sum" adds counties up to regions (count variables only,
#'   margins of error combined with tidycensus::moe_sum()); "none" returns
#'   county rows with region columns so you can build your own ratios.
#' @param allow_sum variables to sum even though the check below reads them
#'   as a median, mean or rate. Use it when you know the check is wrong.
#' @param ... passed to tidycensus::get_acs()
get_region_acs <- function(variables, year = 2024, summary = c("sum", "none"), allow_sum = character(), ...) {
  summary <- match.arg(summary)

  if (summary == "sum") {
    labels <- tidycensus::load_variables(year, "acs5", cache = TRUE)
    summable <- is_summable_acs(variables, labels) | variables %in% allow_sum
    if (!all(summable)) {
      stop(
        "These variables are medians, means or rates and cannot be summed across counties: ",
        paste(variables[!summable], collapse = ", "),
        ". Use summary = \"none\" and build the figure from count variables, ",
        "or pass allow_sum if the check has misread a count."
      )
    }
  }

  message(
    "ACS covers the 50 states, DC and Puerto Rico. Guam, the Northern Mariana Islands, ",
    "American Samoa and the U.S. Virgin Islands are in the crosswalk but not in these estimates."
  )
  # All years, so county codes since retired still find their region.
  crosswalk <- read_crosswalk(all_years = TRUE) |> dplyr::select(geoid, region_id, region_name)
  county <- suppressMessages(
    tidycensus::get_acs(geography = "county", variables = variables, year = year, survey = "acs5", ...)
  ) |>
    dplyr::rename(geoid = GEOID, county_name = NAME) |>
    dplyr::left_join(crosswalk, by = "geoid")

  unmatched <- unique(county$geoid[is.na(county$region_id)])
  if (length(unmatched) > 0) {
    stop(
      length(unmatched), " ACS counties are not in the crosswalk (first: ", unmatched[1],
      "). It covers county codes used from 2000 through 2024; add any others to data-raw/retired_counties.csv."
    )
  }
  if (summary == "none") {
    return(county)
  }

  county |>
    dplyr::summarise(
      estimate = sum(estimate),
      # A missing MOE on a present estimate means the figure is controlled to
      # population estimates (total population, for one) and has no sampling
      # error, so it contributes zero.
      moe = tidycensus::moe_sum(dplyr::if_else(is.na(moe) & !is.na(estimate), 0, moe), estimate),
      .by = c(region_id, region_name, variable)
    ) |>
    dplyr::arrange(variable, region_id)
}

#' Check map in Silver's palette, with a star on each capital's county.
plot_regions <- function(include_territories = FALSE, shift = TRUE) {
  counties <- region_counties(include_territories, shift)
  regions <- region_sf(include_territories, shift)
  capitals <- counties[counties$geoid %in% read_regions()$capital_geoid, ] |>
    sf::st_point_on_surface() |>
    suppressWarnings()

  ggplot2::ggplot() +
    ggplot2::geom_sf(data = counties, ggplot2::aes(fill = factor(region_id)), color = NA) +
    ggplot2::geom_sf(data = regions, fill = NA, color = "white", linewidth = 0.4) +
    ggplot2::geom_sf(data = capitals, shape = 8, size = 2, stroke = 1) +
    ggplot2::scale_fill_manual(
      values = stats::setNames(regions$fill_hex, regions$region_id),
      labels = stats::setNames(paste(regions$region_id, regions$region_name), regions$region_id),
      name = NULL
    ) +
    ggplot2::theme_void() +
    ggplot2::theme(legend.position = "right")
}
