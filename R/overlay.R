# Diagnostics: drawing county lines over Silver's maps.
#
# These pictures are how the georeferencing is checked by eye, and how the
# counties that the color read could not settle were resolved by hand. They
# are not part of the crosswalk itself. Output goes under source/check/.

#' Draw county boundaries over a map image and save it as a PNG.
#'
#' @param georef the image's fit, from fit_georef()
#' @param xlim,ylim pixel window to draw; the whole image by default
#' @param highlight geoids to outline in magenta and, with labels = TRUE, name
#' @param scale output pixels per image pixel; raise it to zoom in
write_overlay <- function(img_path, counties, georef, out_path, xlim = NULL, ylim = NULL,
                          labels = FALSE, highlight = NULL, scale = 1) {
  img <- png::readPNG(img_path)
  if (is.null(xlim)) xlim <- c(1, ncol(img))
  if (is.null(ylim)) ylim <- c(1, nrow(img))

  counties_px <- project_to_pixels(counties, georef)
  window <- sf::st_as_sfc(sf::st_bbox(c(xmin = xlim[1], xmax = xlim[2], ymin = ylim[1], ymax = ylim[2])))
  counties_px <- counties_px[lengths(sf::st_intersects(counties_px, window)) > 0, ]

  grDevices::png(out_path, width = diff(xlim) * scale, height = diff(ylim) * scale)
  on.exit(grDevices::dev.off())
  graphics::par(mar = c(0, 0, 0, 0))
  # ylim is reversed because image rows count downward.
  plot(NA, xlim = xlim, ylim = rev(ylim), asp = 1, xaxs = "i", yaxs = "i", axes = FALSE, xlab = "", ylab = "")
  graphics::rasterImage(img, 0.5, nrow(img) + 0.5, ncol(img) + 0.5, 0.5, interpolate = FALSE)
  plot(sf::st_geometry(counties_px), add = TRUE, border = "#00000066", lwd = 0.6)

  marked <- counties_px[counties_px$geoid %in% highlight, ]
  if (nrow(marked) > 0) {
    plot(sf::st_geometry(marked), add = TRUE, border = "#FF00FF", lwd = 2)
  }
  if (labels) {
    to_label <- if (nrow(marked) > 0) marked else counties_px
    at <- sf::st_coordinates(suppressWarnings(sf::st_point_on_surface(sf::st_geometry(to_label))))
    short_name <- sub(" (County|Parish|Planning Region)$", "", to_label$county_name)
    graphics::text(at[, 1], at[, 2], short_name, cex = 0.3 * scale, col = "#FF00FF", font = 2)
  }
  invisible(out_path)
}

#' Zoom in on particular counties on one of the maps.
#'
#' @param geoids counties to frame and outline
#' @param group_id which group map to use (1 to 6), or NA for the combined map
#' @param margin image pixels of surrounding context to include
#' @param scale output pixels per image pixel
write_county_zoom <- function(geoids, group_id, out_path, counties = load_county_frame(), margin = 20, scale = 12) {
  maps <- map_images()
  path <- maps$path[if (is.na(group_id)) is.na(maps$group_id) else maps$group_id %in% group_id]
  lower48 <- counties[counties$state_fips %in% lower48_fips(), ]
  georef <- fit_georef(path, counties)
  box <- sf::st_bbox(project_to_pixels(lower48[lower48$geoid %in% geoids, ], georef))
  write_overlay(
    path, lower48, georef, out_path,
    xlim = c(box[["xmin"]] - margin, box[["xmax"]] + margin),
    ylim = c(box[["ymin"]] - margin, box[["ymax"]] + margin),
    labels = TRUE, highlight = geoids, scale = scale
  )
}
