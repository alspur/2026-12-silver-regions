# Step 2 of the build: reading each county's region off the maps.
#
# With the images georeferenced, every pixel inside a county is a vote for
# the region whose fill color it shows. Each county is read on all seven maps
# and the votes are pooled.

# How a pixel is recorded in the vote tallies when it is not a region color.
PIXEL_GRAY <- NA_integer_ # neutral gray: the region is not shown on this map
PIXEL_OTHER <- -1L # anything else: borders, labels, stars, antialiased edges

# A county's color read is trusted, without anyone looking at it, when:
MIN_TOP_SHARE <- 0.9 # its top color holds at least 90% of its colored pixels,
MIN_COLORED_PIXELS <- 10 # it has at least 10 colored pixels, and
MAX_OTHER_SHARE <- 0.5 # labels and borders hide no more than half of it.

is_region_color <- function(region_id) !is.na(region_id) & region_id > 0

#' Classify every pixel of an image.
#'
#' @param palette tibble(region_id, fill_hex): the regions this map colors
#' @param tolerance how far (in 0-255 RGB distance) a pixel may sit from a
#'   fill color and still count as it; absorbs image compression noise
#' @return integer matrix the size of the image: a region id, 0 for the
#'   neutral gray, or -1 for anything else
classify_pixels <- function(img, palette, tolerance = 30) {
  r <- img[, , 1] * 255
  g <- img[, , 2] * 255
  b <- img[, , 3] * 255

  # Nearest palette color to each pixel, and how far away it is.
  best_dist <- matrix(Inf, nrow(r), ncol(r))
  best_id <- matrix(-1L, nrow(r), ncol(r))
  fills <- grDevices::col2rgb(palette$fill_hex)
  for (i in seq_len(nrow(palette))) {
    dist <- sqrt((r - fills[1, i])^2 + (g - fills[2, i])^2 + (b - fills[3, i])^2)
    closer <- dist < best_dist
    best_dist[closer] <- dist[closer]
    best_id[closer] <- palette$region_id[i]
  }

  pixel_class <- ifelse(best_dist <= tolerance, best_id, -1L)
  gray <- abs(r - 234) < 6 & abs(g - 234) < 6 & abs(b - 236) < 6
  pixel_class[gray] <- 0L
  pixel_class
}

#' The regions whose fill colors can appear in the lower 48 of a given map.
#'
#' A group map colors only its own group; the combined map colors everything.
#' Hawaii and Alaska are dropped because only the lower 48 is sampled, and
#' Alaska's gray-blue would otherwise match antialiased coastline.
map_palette <- function(group_id, regions) {
  palette <- if (is.na(group_id)) regions else regions[regions$group_id == group_id, ]
  palette[!palette$region_id %in% c(1L, 2L), ]
}

#' Which county owns each pixel of an image.
#'
#' Counties are first shrunk inward by `erode_px` so that the blended pixels
#' along their borders are left out.
#' @return matrix the size of the image holding a row number of `counties_px`,
#'   or NA where no county owns the pixel
county_pixel_owner <- function(counties_px, n_rows, n_cols, erode_px) {
  shapes <- sf::st_geometry(counties_px)
  shrunk <- sf::st_buffer(shapes, -erode_px)
  vanished <- sf::st_is_empty(shrunk) # too small to survive shrinking
  shrunk[vanished] <- shapes[vanished]

  owner <- rasterize_pixels(shrunk, seq_along(shrunk), n_rows, n_cols)

  # A county smaller than a pixel covers no pixel centre. Give it the pixel
  # under one of its interior points, if nobody else has it, so that it still
  # gets a vote.
  unseen <- setdiff(seq_along(shrunk), unique(as.vector(owner)))
  if (length(unseen) > 0) {
    interior <- sf::st_coordinates(sf::st_point_on_surface(shapes[unseen]))
    rows <- pmin(pmax(round(interior[, "Y"]), 1), n_rows)
    cols <- pmin(pmax(round(interior[, "X"]), 1), n_cols)
    free <- is.na(owner[cbind(rows, cols)])
    owner[cbind(rows[free], cols[free])] <- unseen[free]
  }
  owner
}

#' Tally pixel classes inside each county on one map.
#'
#' @param counties_px counties in pixel coordinates, from project_to_pixels()
#' @param regions the full regions table
#' @param erode_px see county_pixel_owner()
#' @return tibble(geoid, region_id, n, map), one row per county and pixel
#'   class. region_id is NA for gray and -1 for other.
sample_county_votes <- function(img_path, counties_px, regions, erode_px = 2) {
  img <- png::readPNG(img_path)
  pixel_class <- classify_pixels(img, map_palette(map_info(img_path)$group_id, regions))
  owner <- county_pixel_owner(counties_px, nrow(img), ncol(img), erode_px)

  owned <- !is.na(owner)
  tibble::tibble(county = owner[owned], class = pixel_class[owned]) |>
    dplyr::count(county, class, name = "n") |>
    dplyr::transmute(
      geoid = counties_px$geoid[county],
      region_id = dplyr::if_else(class == 0L, PIXEL_GRAY, class),
      n = n,
      map = basename(img_path)
    )
}

#' Read every lower-48 county on every map and stack the votes.
sample_all_maps <- function(counties, regions, maps = map_images()) {
  lower48 <- counties[counties$state_fips %in% lower48_fips(), ]
  purrr::pmap(maps, function(path, width, ...) {
    counties_px <- project_to_pixels(lower48, fit_georef(path, counties))
    # The two half-size maps have half as many pixels per county to spare.
    sample_county_votes(path, counties_px, regions, erode_px = if (width >= 1408) 2 else 1)
  }) |>
    purrr::list_rbind()
}

#' Boil each county's votes down to the numbers the trust rule needs.
#'
#' A county shows its color on two maps (its group map and the combined map)
#' and is gray on the other five. Only the maps where it shows color are
#' counted, so that label pixels on the gray maps do not count against it.
#' A county that shows no color anywhere keeps all its pixels.
#' @return tibble(geoid, top_region, n_top, n_second, n_colored, n_other);
#'   top_region is NA when the county has no colored pixels
tally_votes <- function(votes) {
  if (!"map" %in% names(votes)) votes$map <- "all" # votes from a single map
  votes <- votes |>
    dplyr::mutate(map_has_color = any(is_region_color(region_id)), .by = c(geoid, map)) |>
    dplyr::mutate(county_has_color = any(map_has_color), .by = geoid) |>
    dplyr::filter(map_has_color | !county_has_color)

  colored <- votes |>
    dplyr::filter(is_region_color(region_id)) |>
    dplyr::summarise(n = sum(n), .by = c(geoid, region_id)) |>
    dplyr::arrange(geoid, dplyr::desc(n)) |>
    dplyr::summarise(
      top_region = region_id[1],
      n_top = n[1],
      n_second = if (dplyr::n() > 1) n[2] else 0L,
      n_colored = sum(n),
      .by = geoid
    )
  other <- votes |>
    dplyr::summarise(n_other = sum(n[region_id %in% PIXEL_OTHER]), .by = geoid)

  dplyr::distinct(votes, geoid) |>
    dplyr::left_join(colored, by = "geoid") |>
    dplyr::left_join(other, by = "geoid") |>
    dplyr::mutate(dplyr::across(c(n_top, n_second, n_colored, n_other), \(x) tidyr::replace_na(as.integer(x), 0L)))
}

#' Turn stacked votes into one region per county, with a review flag.
#'
#' The region is the county's most common fill color. `needs_review` is TRUE
#' whenever the read falls short of the trust cutoffs at the top of this file,
#' so that a weak read is looked at instead of entering the crosswalk quietly.
#' @return tibble(geoid, region_id, confidence, needs_review), where
#'   confidence is the top color's share of the county's colored pixels
classify_county <- function(votes) {
  tally_votes(votes) |>
    dplyr::mutate(
      region_id = top_region,
      confidence = dplyr::if_else(n_colored > 0, n_top / n_colored, 0),
      needs_review = is.na(top_region) |
        confidence < MIN_TOP_SHARE |
        n_colored < MIN_COLORED_PIXELS |
        n_other / pmax(n_colored + n_other, 1) > MAX_OTHER_SHARE
    ) |>
    dplyr::select(geoid, region_id, confidence, needs_review)
}
