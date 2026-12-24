# Georeferencing Silver's map images to county boundaries.
#
# The maps are plain PNGs with no coordinate metadata. We recover the mapping
# from projected map coordinates to pixel (column, row) by fitting an affine
# transform that makes the lower-48 outline line up with the image's land mask.

project_root <- function() {
  root <- getOption("silver_regions.root")
  if (!is.null(root)) {
    return(root)
  }
  dir <- normalizePath(getwd())
  while (!file.exists(file.path(dir, "data-raw", "regions.csv"))) {
    parent <- dirname(dir)
    if (identical(parent, dir)) {
      stop("Could not find the project root (no data-raw/regions.csv above ", getwd(), ").")
    }
    dir <- parent
  }
  dir
}

lower48_fips <- function() {
  setdiff(sprintf("%02d", 1:56), c("02", "15", "03", "07", "14", "43", "52"))
}

#' The six group maps plus the combined map, with the pixel rows that hold
#' the lower-48 map (everything else is title, legend, insets and table).
map_images <- function(dir = file.path(project_root(), "source", "img")) {
  tibble::tibble(
    path = file.path(dir, sprintf("m-%03d.png", c(3:9))),
    group_id = c(1:6, NA_integer_),
    width = c(704L, 1408L, 1408L, 1408L, 1408L, 704L, 1408L),
    row_min = c(150L, 300L, 300L, 300L, 300L, 150L, 150L),
    row_max = c(600L, 1200L, 1200L, 1200L, 1200L, 600L, 1060L)
  )
}

#' 2024 county equivalents for all states, DC, Puerto Rico and island areas.
load_county_frame <- function(cache_dir = file.path(project_root(), "source", "cache")) {
  cache_file <- file.path(cache_dir, "counties_2024.rds")
  if (file.exists(cache_file)) {
    return(readRDS(cache_file))
  }
  options(tigris_use_cache = TRUE)
  counties <- tigris::counties(year = 2024, cb = TRUE, progress_bar = FALSE) |>
    dplyr::transmute(
      geoid = GEOID,
      county_name = NAMELSAD,
      state_abbr = STUSPS,
      state_fips = STATEFP
    ) |>
    sf::st_transform(4326) |>
    dplyr::arrange(geoid)
  dir.create(cache_dir, recursive = TRUE, showWarnings = FALSE)
  saveRDS(counties, cache_file)
  counties
}

#' TRUE where a pixel is map land: a saturated region fill or the neutral
#' gray used for regions outside the map's group. White background, black
#' labels and the Great Lakes are FALSE.
land_mask <- function(img, row_min, row_max) {
  r <- img[, , 1]
  g <- img[, , 2]
  b <- img[, , 3]
  saturated <- (pmax(r, g, b) - pmin(r, g, b)) > 0.12
  gray <- abs(r - 0.918) < 0.02 & abs(g - 0.918) < 0.02 & abs(b - 0.925) < 0.02
  mask <- saturated | gray
  mask[-(row_min:row_max), ] <- FALSE
  mask
}

#' Morphological closing: fills the thin white state borders and the black
#' label text that sit on top of land, so they do not count against the fit.
close_holes <- function(mask, radius = 4) {
  grid <- terra::rast(matrix(as.integer(mask), nrow = nrow(mask)))
  window <- matrix(1, 2 * radius + 1, 2 * radius + 1)
  dilated <- terra::focal(grid, window, fun = "max", na.rm = TRUE, fillvalue = 0)
  eroded <- terra::focal(dilated, window, fun = "min", na.rm = TRUE, fillvalue = 0)
  matrix(terra::values(eroded) > 0, nrow = nrow(mask), byrow = TRUE)
}

apply_affine <- function(xy, affine) {
  cbind(
    X = affine[1] * xy[, 1] + affine[2] * xy[, 2] + affine[3],
    Y = affine[4] * xy[, 1] + affine[5] * xy[, 2] + affine[6]
  )
}

mask_lookup <- function(mask, px) {
  col <- round(px[, 1])
  row <- round(px[, 2])
  inside <- col >= 1 & col <= ncol(mask) & row >= 1 & row <= nrow(mask)
  out <- rep(FALSE, nrow(px))
  out[inside] <- mask[cbind(row[inside], col[inside])]
  out
}

#' Fit projected-coordinates-to-pixels for one map image.
#'
#' @return list(crs, affine, iou). `affine` is c(a, b, c, d, e, f) with
#'   col = a * x + b * y + c and row = d * x + e * y + f.
fit_georef <- function(img_path, counties, crs = "ESRI:102003", use_cache = TRUE) {
  # Fits take ~20 seconds each, so they are cached on disk, keyed by the
  # image's contents. Delete source/cache/georef_*.rds to force a refit.
  cache_file <- file.path(
    project_root(), "source", "cache",
    sprintf("georef_%s_%s.rds", unname(tools::md5sum(img_path)), gsub("[^A-Za-z0-9]", "", crs))
  )
  if (use_cache && file.exists(cache_file)) {
    return(readRDS(cache_file))
  }

  maps <- map_images(dirname(img_path))
  info <- maps[basename(maps$path) == basename(img_path), ]
  img <- png::readPNG(img_path)
  mask <- land_mask(img, info$row_min, info$row_max)

  outline <- counties |>
    dplyr::filter(state_fips %in% lower48_fips()) |>
    sf::st_transform(crs) |>
    sf::st_union() |>
    sf::st_make_valid()

  # Starting point: match the outline's bounding box to the mask's.
  bb <- sf::st_bbox(outline)
  mask_cols <- range(which(colSums(mask) > 2))
  mask_rows <- range(which(rowSums(mask) > 2))
  sx <- diff(mask_cols) / (bb[["xmax"]] - bb[["xmin"]])
  sy <- diff(mask_rows) / (bb[["ymax"]] - bb[["ymin"]])
  start <- c(sx, 0, mask_cols[1] - sx * bb[["xmin"]], 0, -sy, mask_rows[1] + sy * bb[["ymax"]])

  # Score a candidate by how well it separates points known to be inside the
  # outline (should hit land) from points just outside it (should miss).
  set.seed(18)
  inside_pts <- sf::st_coordinates(sf::st_sample(outline, 6000))[, 1:2]
  ring <- sf::st_difference(sf::st_buffer(outline, 150000), outline)
  outside_pts <- sf::st_coordinates(sf::st_sample(ring, 6000))[, 1:2]

  # Optimise in units where every parameter is near 1 so Nelder-Mead steps sensibly.
  scale <- c(start[1], start[1], 100, start[1], start[1], 100)
  loss <- function(par) {
    affine <- par * scale
    hit <- mean(mask_lookup(mask, apply_affine(inside_pts, affine)))
    miss <- mean(!mask_lookup(mask, apply_affine(outside_pts, affine)))
    -(hit + miss) / 2
  }
  par <- start / scale
  for (i in 1:3) {
    fit <- stats::optim(par, loss, method = "Nelder-Mead", control = list(maxit = 3000, reltol = 1e-10))
    par <- fit$par
  }
  affine <- par * scale

  georef <- list(crs = crs, affine = affine, iou = NA_real_)
  georef$iou <- georef_iou(outline, mask, georef, info$row_min, info$row_max)
  if (use_cache) saveRDS(georef, cache_file)
  georef
}

#' Intersection over union of the projected outline and the land mask.
georef_iou <- function(outline, mask, georef, row_min, row_max) {
  outline_px <- project_to_pixels(sf::st_sf(geometry = sf::st_sfc(outline, crs = georef$crs)), georef)
  # terra wants y increasing upward, so rows are negated.
  flipped <- sf::st_geometry(outline_px) * matrix(c(1, 0, 0, -1), 2)
  grid <- terra::rast(
    nrows = nrow(mask), ncols = ncol(mask),
    xmin = 0.5, xmax = ncol(mask) + 0.5, ymin = -nrow(mask) - 0.5, ymax = -0.5
  )
  drawn <- terra::rasterize(terra::vect(sf::st_sf(geometry = flipped)), grid, background = 0)
  drawn <- matrix(terra::values(drawn) > 0, nrow = nrow(mask), byrow = TRUE)
  drawn[-(row_min:row_max), ] <- FALSE
  closed <- close_holes(mask)
  sum(drawn & closed) / sum(drawn | closed)
}

#' Move an sf object into pixel coordinates (X = column, Y = row, downward).
project_to_pixels <- function(sf_obj, georef) {
  a <- georef$affine
  projected <- sf::st_transform(sf_obj, georef$crs)
  geom <- sf::st_geometry(projected) * matrix(c(a[1], a[2], a[4], a[5]), 2) + c(a[3], a[6])
  sf::st_set_geometry(projected, sf::st_set_crs(geom, sf::NA_crs_))
}
