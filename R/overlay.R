# Diagnostic overlays: county lines drawn over a map image, for checking the
# georeferencing by eye. Writes PNGs under source/check/.

write_overlay <- function(img_path, counties, georef, out_path, xlim = NULL, ylim = NULL,
                          labels = FALSE, highlight = NULL, scale = 1) {
  img <- png::readPNG(img_path)
  if (is.null(xlim)) xlim <- c(1, ncol(img))
  if (is.null(ylim)) ylim <- c(1, nrow(img))
  counties_px <- project_to_pixels(counties, georef)
  box <- sf::st_bbox(c(xmin = xlim[1], xmax = xlim[2], ymin = ylim[1], ymax = ylim[2]))
  keep <- lengths(sf::st_intersects(counties_px, sf::st_as_sfc(box))) > 0
  counties_px <- counties_px[keep, ]

  grDevices::png(out_path, width = diff(xlim) * scale, height = diff(ylim) * scale)
  on.exit(grDevices::dev.off())
  graphics::par(mar = c(0, 0, 0, 0))
  plot(NA, xlim = xlim, ylim = rev(ylim), asp = 1, xaxs = "i", yaxs = "i", axes = FALSE, xlab = "", ylab = "")
  graphics::rasterImage(img, 0.5, nrow(img) + 0.5, ncol(img) + 0.5, 0.5, interpolate = FALSE)
  plot(sf::st_geometry(counties_px), add = TRUE, border = "#00000066", lwd = 0.6)
  if (!is.null(highlight)) {
    hl <- counties_px[counties_px$geoid %in% highlight, ]
    plot(sf::st_geometry(hl), add = TRUE, border = "#FF00FF", lwd = 2)
  }
  if (labels) {
    # Label only the highlighted counties when there are any, else all.
    to_label <- if (is.null(highlight)) counties_px else counties_px[counties_px$geoid %in% highlight, ]
    pts <- sf::st_coordinates(suppressWarnings(sf::st_point_on_surface(sf::st_geometry(to_label))))
    graphics::text(pts[, 1], pts[, 2], sub(" (County|Parish|Planning Region)$", "", to_label$county_name),
      cex = 0.3 * scale, col = "#FF00FF", font = 2
    )
  }
  invisible(out_path)
}
