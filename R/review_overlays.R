# Zoomed overlays of the counties in data-raw/review.csv, one per cluster of
# states, for resolving them by eye. Run after R/build_crosswalk.R.
write_review_overlays <- function(review, counties, clusters, group_ids, out_dir = file.path(project_root(), "source", "check"),
                                  margin = 25, scale = 6) {
  maps <- map_images()
  lower48 <- counties[counties$state_fips %in% lower48_fips(), ]
  for (name in names(clusters)) {
    flagged <- review$geoid[review$state_abbr %in% clusters[[name]]]
    if (length(flagged) == 0) next
    for (group_id in group_ids[[name]]) {
      path <- maps$path[match(group_id, maps$group_id)]
      if (is.na(group_id)) path <- maps$path[is.na(maps$group_id)]
      georef <- fit_georef(path, counties)
      box <- sf::st_bbox(project_to_pixels(lower48[lower48$geoid %in% flagged, ], georef))
      m <- margin * maps$width[maps$path == path] / 1408
      write_overlay(path, lower48, georef,
        file.path(out_dir, sprintf("review_%s_g%s.png", name, ifelse(is.na(group_id), "all", group_id))),
        xlim = c(box[["xmin"]] - m, box[["xmax"]] + m), ylim = c(box[["ymin"]] - m, box[["ymax"]] + m),
        labels = TRUE, highlight = flagged, scale = scale * 1408 / maps$width[maps$path == path]
      )
    }
  }
}
