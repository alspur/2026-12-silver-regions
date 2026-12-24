# Step 1 of the build: georeferencing Silver's map images.
#
# The maps are plain PNGs with no coordinate information. To read a county's
# color we first need to know which pixels the county covers. We find that by
# fitting an affine transform (scale, shift and a little rotation) that makes
# the outline of the lower 48 states line up with the land drawn in the image.
#
# Pixel coordinates throughout: X is the column, Y is the row, and Y grows
# downward, as in the image.

#' The seven map images in the article and where the lower-48 map sits in each.
#'
#' The file names are the order `pdfimages` extracts them from the article PDF:
#' six group maps (one per group of regions, everything else drawn gray) and
#' the combined map. Rows outside row_min:row_max hold the title, legend,
#' insets and table, and are ignored.
map_images <- function(dir = file.path(project_root(), "source", "img")) {
  tibble::tibble(
    path = file.path(dir, sprintf("m-%03d.png", 3:9)),
    group_id = c(1:6, NA_integer_), # NA marks the combined map
    width = c(704L, 1408L, 1408L, 1408L, 1408L, 704L, 1408L),
    row_min = c(150L, 300L, 300L, 300L, 300L, 150L, 150L),
    row_max = c(600L, 1200L, 1200L, 1200L, 1200L, 600L, 1060L)
  )
}

#' One row of map_images() for a given image file.
map_info <- function(img_path) {
  maps <- map_images(dirname(img_path))
  maps[basename(maps$path) == basename(img_path), ]
}

# ---- the land mask ----------------------------------------------------------

#' TRUE where a pixel is map land: a saturated region fill, or the neutral
#' gray used for regions outside the map's group. The white background, black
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

#' Fill small holes in a mask (a morphological closing).
#'
#' Thin white state borders and black label text sit on top of land. They are
#' not land-colored, but they are not evidence of a bad fit either, so they
#' are filled before the fit is scored.
close_holes <- function(mask, radius = 4) {
  grid <- terra::rast(matrix(as.integer(mask), nrow = nrow(mask)))
  window <- matrix(1, 2 * radius + 1, 2 * radius + 1)
  dilated <- terra::focal(grid, window, fun = "max", na.rm = TRUE, fillvalue = 0)
  eroded <- terra::focal(dilated, window, fun = "min", na.rm = TRUE, fillvalue = 0)
  matrix(terra::values(eroded) > 0, nrow = nrow(mask), byrow = TRUE)
}

# ---- moving between map coordinates and pixels ------------------------------

#' Apply an affine transform to a two-column matrix of x/y coordinates.
#' `affine` is c(a, b, c, d, e, f): col = a*x + b*y + c, row = d*x + e*y + f.
apply_affine <- function(xy, affine) {
  cbind(
    X = affine[1] * xy[, 1] + affine[2] * xy[, 2] + affine[3],
    Y = affine[4] * xy[, 1] + affine[5] * xy[, 2] + affine[6]
  )
}

#' Move an sf object into an image's pixel coordinates.
#' @param georef a fit from fit_georef()
project_to_pixels <- function(sf_obj, georef) {
  a <- georef$affine
  projected <- sf::st_transform(sf_obj, georef$crs)
  # sf multiplies coordinates as a row vector times the matrix, so the
  # matrix is the transpose of the usual [a b; d e] layout.
  linear <- matrix(c(a[1], a[2], a[4], a[5]), 2)
  geom <- sf::st_geometry(projected) * linear + c(a[3], a[6])
  sf::st_set_geometry(projected, sf::st_set_crs(geom, sf::NA_crs_))
}

#' Burn pixel-coordinate shapes onto an image-sized grid.
#'
#' terra expects y to grow upward, so rows are negated on the way in. The
#' extent is set so that pixel centres fall on whole row and column numbers.
#' @param shapes_px sf geometries in pixel coordinates
#' @param values one number per shape, written into the cells it covers
#' @return numeric matrix the size of the image; NA where no shape covers
rasterize_pixels <- function(shapes_px, values, n_rows, n_cols) {
  flip_rows <- matrix(c(1, 0, 0, -1), 2)
  shapes <- sf::st_sf(value = values, geometry = sf::st_geometry(shapes_px) * flip_rows)
  grid <- terra::rast(
    nrows = n_rows, ncols = n_cols,
    xmin = 0.5, xmax = n_cols + 0.5, ymin = -n_rows - 0.5, ymax = -0.5
  )
  burned <- terra::rasterize(terra::vect(shapes), grid, field = "value")
  matrix(terra::values(burned), nrow = n_rows, byrow = TRUE)
}

#' Look up a logical mask at (possibly fractional) pixel positions.
#' Positions outside the image count as FALSE.
mask_lookup <- function(mask, px) {
  col <- round(px[, 1])
  row <- round(px[, 2])
  inside <- col >= 1 & col <= ncol(mask) & row >= 1 & row <= nrow(mask)
  out <- rep(FALSE, nrow(px))
  out[inside] <- mask[cbind(row[inside], col[inside])]
  out
}

# ---- the fit ----------------------------------------------------------------

#' The lower-48 outline as a single shape in a projected coordinate system.
lower48_outline <- function(counties, crs) {
  counties |>
    dplyr::filter(state_fips %in% lower48_fips()) |>
    sf::st_transform(crs) |>
    sf::st_union() |>
    sf::st_make_valid()
}

#' A first guess at the transform: stretch the outline's bounding box onto
#' the bounding box of the land in the image.
bounding_box_affine <- function(outline, mask) {
  bb <- sf::st_bbox(outline)
  mask_cols <- range(which(colSums(mask) > 2))
  mask_rows <- range(which(rowSums(mask) > 2))
  sx <- diff(mask_cols) / (bb[["xmax"]] - bb[["xmin"]])
  sy <- diff(mask_rows) / (bb[["ymax"]] - bb[["ymin"]])
  c(sx, 0, mask_cols[1] - sx * bb[["xmin"]], 0, -sy, mask_rows[1] + sy * bb[["ymax"]])
}

#' Refine a transform so the outline sits on the land.
#'
#' A candidate is scored on sample points: points inside the outline should
#' land on land, and points in a band just outside it should not. This is far
#' cheaper than redrawing the outline for every candidate.
refine_affine <- function(start, outline, mask, n_points = 6000) {
  # A fixed seed makes the fit repeatable without disturbing the caller's
  # random number stream.
  points <- withr::with_seed(18, {
    inside <- sf::st_coordinates(sf::st_sample(outline, n_points))[, 1:2]
    band <- sf::st_difference(sf::st_buffer(outline, 150000), outline)
    outside <- sf::st_coordinates(sf::st_sample(band, n_points))[, 1:2]
    list(inside = inside, outside = outside)
  })

  # Search in units where every parameter is near 1, so the optimiser's steps
  # are sensible for the tiny scale terms and the large shift terms alike.
  units <- c(start[1], start[1], 100, start[1], start[1], 100)
  loss <- function(par) {
    affine <- par * units
    hit <- mean(mask_lookup(mask, apply_affine(points$inside, affine)))
    miss <- mean(!mask_lookup(mask, apply_affine(points$outside, affine)))
    -(hit + miss) / 2
  }
  par <- start / units
  for (restart in 1:3) { # Nelder-Mead benefits from restarting where it stopped
    par <- stats::optim(par, loss, method = "Nelder-Mead", control = list(maxit = 3000, reltol = 1e-10))$par
  }
  par * units
}

#' How well the fitted outline covers the image's land: intersection over
#' union, from 0 (no overlap) to 1 (identical).
georef_iou <- function(outline, mask, georef, row_min, row_max) {
  outline_px <- project_to_pixels(sf::st_sf(geometry = sf::st_sfc(outline, crs = georef$crs)), georef)
  drawn <- rasterize_pixels(outline_px, 1, nrow(mask), ncol(mask))
  drawn <- !is.na(drawn)
  drawn[-(row_min:row_max), ] <- FALSE
  land <- close_holes(mask)
  sum(drawn & land) / sum(drawn | land)
}

#' Fit the transform from map coordinates to pixels for one image.
#'
#' Silver's maps use an Albers equal-area view of the lower 48, so the outline
#' is projected to USA Contiguous Albers (ESRI:102003) before fitting.
#'
#' A fit takes about 20 seconds, so results are cached under source/cache/,
#' keyed by the image's contents. Delete source/cache/georef_*.rds, or pass
#' use_cache = FALSE, to refit.
#' @return list(crs, affine, iou); see apply_affine() for `affine`
fit_georef <- function(img_path, counties, crs = "ESRI:102003", use_cache = TRUE) {
  cache_file <- file.path(
    project_root(), "source", "cache",
    sprintf("georef_%s_%s.rds", unname(tools::md5sum(img_path)), gsub("[^A-Za-z0-9]", "", crs))
  )
  if (use_cache && file.exists(cache_file)) {
    return(readRDS(cache_file))
  }

  info <- map_info(img_path)
  mask <- land_mask(png::readPNG(img_path), info$row_min, info$row_max)
  outline <- lower48_outline(counties, crs)

  affine <- refine_affine(bounding_box_affine(outline, mask), outline, mask)
  georef <- list(crs = crs, affine = affine, iou = NA_real_)
  georef$iou <- georef_iou(outline, mask, georef, info$row_min, info$row_max)

  if (use_cache) saveRDS(georef, cache_file)
  georef
}
