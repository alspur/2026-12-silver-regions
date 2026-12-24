# Reading each county's region off a map image by tallying pixel colors.

read_regions <- function(path = file.path(project_root(), "data-raw", "regions.csv")) {
  readr::read_csv(path, col_types = "iccccci")
}

# Pixel classes used in the vote tallies.
PIXEL_GRAY <- NA_integer_ # region not shown on this map
PIXEL_OTHER <- -1L # borders, labels, stars, antialiasing

# When a county's color read is trusted without review.
MIN_TOP_SHARE <- 0.9
MIN_COLORED_PIXELS <- 10
MAX_OTHER_SHARE <- 0.5

#' Classify every pixel of an image as a region id, gray, or other.
#'
#' @param palette tibble(region_id, fill_hex) of the regions this map colors.
#' @return integer matrix the size of the image: region id, 0 for gray, -1 for other.
classify_pixels <- function(img, palette, tolerance = 30) {
  r <- img[, , 1] * 255
  g <- img[, , 2] * 255
  b <- img[, , 3] * 255
  best_dist <- matrix(Inf, nrow(r), ncol(r))
  best_id <- matrix(-1L, nrow(r), ncol(r))
  rgb_palette <- grDevices::col2rgb(palette$fill_hex)
  for (i in seq_len(nrow(palette))) {
    d <- sqrt((r - rgb_palette[1, i])^2 + (g - rgb_palette[2, i])^2 + (b - rgb_palette[3, i])^2)
    closer <- d < best_dist
    best_dist[closer] <- d[closer]
    best_id[closer] <- palette$region_id[i]
  }
  out <- ifelse(best_dist <= tolerance, best_id, -1L)
  gray <- abs(r - 234) < 6 & abs(g - 234) < 6 & abs(b - 236) < 6
  out[gray] <- 0L
  out
}

#' Tally pixel classes inside each county on one map.
#'
#' @param counties_px counties in pixel coordinates, from project_to_pixels().
#' @param regions the full regions table; the map's group decides which
#'   regions it colors (the combined map colors all of them).
#' @param erode_px shrink each county inward by this many pixels first, so
#'   antialiased border pixels are not counted.
#' @return tibble(geoid, region_id, n, map). region_id is NA for gray and -1
#'   for other.
sample_county_votes <- function(img_path, counties_px, regions, erode_px = 2) {
  maps <- map_images(dirname(img_path))
  info <- maps[basename(maps$path) == basename(img_path), ]
  palette <- if (is.na(info$group_id)) regions else regions[regions$group_id == info$group_id, ]
  # Only the lower 48 is sampled, so Hawaii's and Alaska's fills cannot occur
  # there. Leaving them in lets Alaska's gray-blue match antialiased coastline.
  palette <- palette[!palette$region_id %in% c(1L, 2L), ]

  img <- png::readPNG(img_path)
  pixel_class <- classify_pixels(img, palette)

  # Shrink counties; a county too small to survive keeps its original shape.
  shrunk <- sf::st_buffer(sf::st_geometry(counties_px), -erode_px)
  gone <- sf::st_is_empty(shrunk)
  shrunk[gone] <- sf::st_geometry(counties_px)[gone]

  # terra wants y increasing upward, so rows are negated.
  flipped <- sf::st_sf(idx = seq_along(shrunk), geometry = shrunk * matrix(c(1, 0, 0, -1), 2))
  grid <- terra::rast(
    nrows = nrow(img), ncols = ncol(img),
    xmin = 0.5, xmax = ncol(img) + 0.5, ymin = -nrow(img) - 0.5, ymax = -0.5
  )
  county_idx <- terra::rasterize(terra::vect(flipped), grid, field = "idx")
  county_idx <- matrix(terra::values(county_idx), nrow = nrow(img), byrow = TRUE)

  # Counties smaller than a pixel own no pixel centre; give them the pixel
  # under an interior point so they still get one vote.
  missing_idx <- setdiff(seq_along(shrunk), unique(as.vector(county_idx)))
  if (length(missing_idx) > 0) {
    pts <- sf::st_coordinates(sf::st_point_on_surface(sf::st_geometry(counties_px)[missing_idx]))
    rows <- pmin(pmax(round(pts[, "Y"]), 1), nrow(img))
    cols <- pmin(pmax(round(pts[, "X"]), 1), ncol(img))
    free <- is.na(county_idx[cbind(rows, cols)])
    county_idx[cbind(rows[free], cols[free])] <- missing_idx[free]
  }

  owned <- !is.na(county_idx)
  tibble::tibble(idx = county_idx[owned], class = pixel_class[owned]) |>
    dplyr::count(idx, class, name = "n") |>
    dplyr::transmute(
      geoid = counties_px$geoid[idx],
      region_id = dplyr::if_else(class == 0L, PIXEL_GRAY, class),
      n = n,
      map = basename(img_path)
    )
}

#' Sample every map and stack the votes.
sample_all_maps <- function(counties, regions, maps = map_images()) {
  lower48 <- counties[counties$state_fips %in% lower48_fips(), ]
  purrr::pmap(maps, function(path, group_id, width, ...) {
    counties_px <- project_to_pixels(lower48, fit_georef(path, counties))
    sample_county_votes(path, counties_px, regions, erode_px = if (width >= 1408) 2 else 1)
  }) |>
    purrr::list_rbind()
}

#' Per-county tallies that the classification rule works from.
#'
#' Only maps on which the county shows a region color are counted, so that
#' label pixels on the five maps where the county is gray do not dilute it.
#' @return tibble(geoid, top_region, n_top, n_second, n_colored, n_other)
tally_votes <- function(votes) {
  if (!"map" %in% names(votes)) votes$map <- "all"
  is_color <- function(region_id) !is.na(region_id) & region_id > 0
  votes <- votes |>
    dplyr::mutate(map_has_color = any(is_color(region_id)), .by = c(geoid, map)) |>
    dplyr::mutate(county_has_color = any(map_has_color), .by = geoid) |>
    dplyr::filter(map_has_color | !county_has_color)

  colored <- votes |>
    dplyr::filter(!is.na(region_id), region_id > 0) |>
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
    dplyr::summarise(n_other = sum(n[!is.na(region_id) & region_id == -1L]), .by = geoid)

  dplyr::distinct(votes, geoid) |>
    dplyr::left_join(colored, by = "geoid") |>
    dplyr::left_join(other, by = "geoid") |>
    dplyr::mutate(dplyr::across(c(n_top, n_second, n_colored, n_other), \(x) tidyr::replace_na(as.integer(x), 0L)))
}

#' Turn stacked votes into one region per county, with a review flag.
#'
#' @return tibble(geoid, region_id, confidence, needs_review)
classify_county <- function(votes) {
  tallies <- tally_votes(votes)

  # Cutoffs chosen by Alex (2026-12-24): a read is trusted when the top color
  # holds at least 90 percent of the colored pixels, there are at least 10
  # colored pixels, and labels or borders hide no more than half the county.
  tallies |>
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
