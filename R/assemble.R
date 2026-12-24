# Step 5 of the build: putting the pieces together.
#
# Each county's region comes from the first of these that applies:
#   1. a manual override (data-raw/manual_overrides.csv), for counties the
#      maps cannot settle;
#   2. a rule the article states outright (R/text_rules.R);
#   3. the color read off the maps (R/sample_colors.R), including weak reads
#      settled by their neighbors (R/neighbors.R);
#   4. a state-wide default from the article, for counties with no read.
# The `method` column of the crosswalk records which one it was.

#' By-eye decisions for counties the maps cannot settle.
#'
#' Columns: geoid, region_id, note (the evidence for the call), reviewed
#' (TRUE once a person has confirmed it) and low_confidence (TRUE when the
#' maps show almost nothing there, so the call is closer to a guess).
read_manual_overrides <- function(path = file.path(project_root(), "data-raw", "manual_overrides.csv")) {
  if (!file.exists(path)) {
    return(tibble::tibble(
      geoid = character(), region_id = integer(), note = character(),
      reviewed = logical(), low_confidence = logical()
    ))
  }
  readr::read_csv(path, col_types = "cicll")
}

#' Stop if an override names a county or region that does not exist, or
#' names the same county twice. A typo here would otherwise be dropped silently.
validate_overrides <- function(overrides, counties, regions) {
  unknown <- setdiff(overrides$geoid, counties$geoid)
  if (length(unknown) > 0) {
    stop("manual_overrides.csv names GEOIDs not in the 2024 county frame: ", paste(unknown, collapse = ", "))
  }
  bad_region <- setdiff(overrides$region_id, regions$region_id)
  if (length(bad_region) > 0) {
    stop("manual_overrides.csv names region ids that do not exist: ", paste(bad_region, collapse = ", "))
  }
  dupes <- overrides$geoid[duplicated(overrides$geoid)]
  if (length(dupes) > 0) {
    stop("manual_overrides.csv lists these GEOIDs more than once: ", paste(unique(dupes), collapse = ", "))
  }
  invisible(overrides)
}

#' Build the crosswalk from the pixel votes and the three rule files.
#'
#' @param votes stacked pixel votes from sample_all_maps()
#' @return tibble with one row per county. Besides the crosswalk columns it
#'   carries needs_review (TRUE while a county is still unsettled), conflict
#'   (TRUE when a trusted color read contradicts a text rule) and
#'   needs_confirmation (TRUE for a low-confidence manual call that nobody
#'   has confirmed yet). The build reports all three; none is published.
assemble_crosswalk <- function(votes, counties, regions, rules, overrides) {
  validate_overrides(overrides, counties, regions)
  frame <- tibble::as_tibble(sf::st_drop_geometry(counties))

  apply_text_rules(classify_county(votes), frame, rules) |>
    resolve_by_neighbors(tally_votes(votes), county_neighbors(counties)) |>
    dplyr::left_join(
      dplyr::select(overrides, geoid, manual_region = region_id, reviewed, low_confidence),
      by = "geoid"
    ) |>
    dplyr::mutate(
      region_id = dplyr::coalesce(manual_region, region_id),
      method = dplyr::if_else(!is.na(manual_region), "manual", method),
      needs_review = needs_review & is.na(manual_region),
      # confidence is the share of the county's colored pixels that agree
      # with its region. It only means something where those pixels decided.
      confidence = dplyr::if_else(method == "image", confidence, NA_real_),
      # A by-eye call made on almost no evidence that nobody has confirmed.
      needs_confirmation = dplyr::coalesce(low_confidence & !reviewed, FALSE)
    ) |>
    dplyr::left_join(dplyr::select(frame, geoid, county_name), by = "geoid") |>
    dplyr::left_join(dplyr::select(regions, region_id, region_name, group, capital), by = "region_id") |>
    dplyr::arrange(geoid)
}

#' Counties that still need a human look, with the evidence for each:
#' the two leading colors, the pixel counts, and why the county was flagged.
#' Written to data-raw/review.csv by the build; empty when all are settled.
review_list <- function(assembled, votes, regions) {
  tallies <- tally_votes(votes)
  second <- votes |>
    dplyr::filter(is_region_color(region_id)) |>
    dplyr::summarise(n = sum(n), .by = c(geoid, region_id)) |>
    dplyr::arrange(geoid, dplyr::desc(n)) |>
    dplyr::summarise(second_region = if (dplyr::n() > 1) region_id[2] else NA_integer_, .by = geoid)
  name_of <- function(id) regions$region_name[match(id, regions$region_id)]

  assembled |>
    dplyr::filter(needs_review | conflict | is.na(region_id)) |>
    dplyr::left_join(tallies, by = "geoid") |>
    dplyr::left_join(second, by = "geoid") |>
    dplyr::transmute(
      geoid, county_name, state_abbr,
      assigned = name_of(region_id), method,
      image_top = name_of(top_region), image_second = name_of(second_region),
      n_top, n_second, n_colored, n_other,
      reason = dplyr::case_when(
        conflict ~ "text rule disagrees with image",
        is.na(top_region) ~ "no colored pixels",
        n_colored < MIN_COLORED_PIXELS ~ "too few pixels",
        n_top / pmax(n_colored, 1) < MIN_TOP_SHARE ~ "split between two colors",
        .default = "mostly hidden by a label or border"
      )
    )
}
