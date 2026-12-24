# Step 4 of the build: settling weak color reads from their surroundings.
#
# Silver's regions are contiguous blocks of whole counties. A county whose
# every neighbor is in one region, and whose own pixels do not say otherwise,
# cannot be anything else. That settles tiny counties and counties sitting
# under a label or star without anyone having to look at them.
#
# A neighbor with no color read could be hiding a region line, so a county
# is only settled past an unreadable neighbor when its own pixels agree.

#' Pairs of counties that share a border.
#' @return tibble(geoid, neighbor), both directions.
county_neighbors <- function(counties) {
  projected <- sf::st_transform(counties, 5070)
  touching <- sf::st_intersects(projected)
  tibble::tibble(
    geoid = rep(counties$geoid, lengths(touching)),
    neighbor = counties$geoid[unlist(touching)]
  ) |>
    dplyr::filter(geoid != neighbor)
}

#' @param result output of apply_text_rules()
#' @param tallies output of tally_votes(), for each county's own top color
#' @param neighbors output of county_neighbors()
resolve_by_neighbors <- function(result, tallies, neighbors) {
  status <- result |>
    dplyr::left_join(dplyr::select(tallies, geoid, top_region), by = "geoid") |>
    dplyr::mutate(
      settled = !needs_review & !is.na(region_id),
      # What a county says about its surroundings: its region if settled,
      # otherwise whatever color its own pixels lean toward.
      vote = dplyr::if_else(settled, region_id, top_region)
    )

  surroundings <- neighbors |>
    dplyr::inner_join(dplyr::select(status, neighbor = geoid, settled, vote), by = "neighbor") |>
    dplyr::summarise(
      n_settled = sum(settled),
      n_regions = dplyr::n_distinct(vote[!is.na(vote)]),
      n_unreadable = sum(is.na(vote)),
      neighbor_region = if (any(settled)) vote[settled][1] else NA_integer_,
      .by = geoid
    )

  status |>
    dplyr::left_join(surroundings, by = "geoid") |>
    dplyr::mutate(
      resolvable = needs_review &
        !is.na(n_settled) & n_settled >= 1 & n_regions == 1 &
        (is.na(top_region) | top_region == neighbor_region) &
        (n_unreadable == 0 | !is.na(top_region)),
      resolvable = dplyr::coalesce(resolvable, FALSE),
      region_id = dplyr::if_else(resolvable, neighbor_region, region_id),
      method = dplyr::if_else(resolvable, "image_neighbors", method),
      needs_review = needs_review & !resolvable
    ) |>
    dplyr::select(dplyr::all_of(names(result)))
}
