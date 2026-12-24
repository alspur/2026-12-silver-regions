# Step 3 of the build: rules the article states outright.
#
# Silver names some assignments in the text ("literally all of Minnesota",
# Malheur County, El Paso). Those are kept in data-raw/text_rules.csv, each
# with a citation, and come in two strengths:
#
#   override: the text is authoritative. If a trusted color read disagrees,
#     that is recorded as a conflict, because it usually means the image was
#     georeferenced or sampled wrongly.
#   default: the image decides. The rule only fills in counties that have no
#     color read at all.
#
# A rule covers either one county (scope "county") or a whole state.

read_text_rules <- function(path = file.path(project_root(), "data-raw", "text_rules.csv")) {
  readr::read_csv(path, col_types = "ccdicc") |>
    # County codes are read as numbers; restore the five-digit text form.
    dplyr::mutate(geoid = dplyr::if_else(is.na(geoid), NA_character_, sprintf("%05d", as.integer(geoid))))
}

#' Combine the image read with the text rules.
#'
#' Precedence: county override, state override, image, state default.
#' @param image_result tibble(geoid, region_id, confidence, needs_review) from classify_county()
#' @param counties anything with geoid and state_abbr columns
#' @return tibble(geoid, state_abbr, region_id, method, confidence, needs_review, conflict)
apply_text_rules <- function(image_result, counties, rules) {
  county_rules <- rules |>
    dplyr::filter(scope == "county") |>
    dplyr::select(geoid, county_region = region_id)
  state_overrides <- rules |>
    dplyr::filter(scope == "state", strength == "override") |>
    dplyr::select(state_abbr, state_region = region_id)
  state_defaults <- rules |>
    dplyr::filter(scope == "state", strength == "default") |>
    dplyr::select(state_abbr, default_region = region_id)

  tibble::as_tibble(sf::st_drop_geometry(counties)) |>
    dplyr::select(geoid, state_abbr) |>
    dplyr::left_join(dplyr::rename(image_result, image_region = region_id), by = "geoid") |>
    dplyr::left_join(county_rules, by = "geoid") |>
    dplyr::left_join(state_overrides, by = "state_abbr") |>
    dplyr::left_join(state_defaults, by = "state_abbr") |>
    dplyr::mutate(
      text_region = dplyr::coalesce(county_region, state_region),
      region_id = dplyr::coalesce(text_region, image_region, default_region),
      method = dplyr::case_when(
        !is.na(text_region) ~ "text_rule",
        !is.na(image_region) ~ "image",
        !is.na(default_region) ~ "text_default",
        .default = NA_character_
      ),
      # Only a trusted image read can contradict the text; a handful of
      # noise pixels under a star or label is not evidence of anything.
      conflict = !is.na(text_region) & !is.na(image_region) & text_region != image_region &
        !dplyr::coalesce(needs_review, TRUE),
      # A text override settles the county. Otherwise keep the image's flag;
      # a county with no image read at all always needs a look.
      needs_review = dplyr::case_when(
        method == "text_rule" ~ FALSE,
        .default = dplyr::coalesce(needs_review, TRUE)
      ),
      confidence = dplyr::if_else(method == "text_rule", 1, confidence, missing = confidence)
    ) |>
    dplyr::select(geoid, state_abbr, region_id, method, confidence, needs_review, conflict)
}
