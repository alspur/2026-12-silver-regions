test_that("county frame covers 2024 county equivalents and territories", {
  counties <- load_county_frame()

  expect_false(anyDuplicated(counties$geoid) > 0)
  expect_equal(sum(counties$state_fips == "09"), 9)
  expect_true(all(c("60", "66", "69", "72", "78") %in% counties$state_fips))
  expect_true(any(grepl("Planning Region", counties$county_name)))
  expect_equal(sf::st_crs(counties)$epsg, 4326L)
})

test_that("each full-size map georeferences to the lower 48 with IoU >= 0.97", {
  counties <- load_county_frame()
  maps <- map_images()
  big <- maps[maps$width == 1408, ]

  for (i in seq_len(nrow(big))) {
    georef <- fit_georef(big$path[i], counties)
    expect_gte(georef$iou, 0.97, label = paste("IoU for", basename(big$path[i])))
  }
})

test_that("known county centroids land on the right fill color", {
  counties <- load_county_frame()
  maps <- map_images()

  pixel_hex_at <- function(group_id, geoid) {
    path <- maps$path[match(group_id, maps$group_id)]
    georef <- fit_georef(path, counties)
    pt <- suppressWarnings(sf::st_point_on_surface(sf::st_geometry(counties[counties$geoid == geoid, ])))
    px <- sf::st_coordinates(project_to_pixels(sf::st_sf(geometry = pt), georef))
    img <- png::readPNG(path)
    rgb_px <- img[round(px[, "Y"]), round(px[, "X"]), 1:3] * 255
    rgb_px
  }
  near <- function(rgb_px, hex) sqrt(sum((rgb_px - grDevices::col2rgb(hex)[, 1])^2)) < 30

  # Adams County, CO (08001) stands in for Denver, whose own county sits under the star
  expect_true(near(pixel_hex_at(2, "08001"), "#A18ADF"))
  # Laurens County, GA (13175): central Georgia, clear of the Atlanta label
  expect_true(near(pixel_hex_at(4, "13175"), "#CCE970"))
})

test_that("a fresh fit, bypassing the cache, still clears the overlap bar", {
  counties <- load_county_frame()
  maps <- map_images()
  georef <- fit_georef(maps$path[maps$group_id %in% 4], counties, use_cache = FALSE)
  expect_gte(georef$iou, 0.97)
})
