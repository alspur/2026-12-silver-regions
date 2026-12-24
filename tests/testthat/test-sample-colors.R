votes_for <- function(group_id) {
  counties <- load_county_frame()
  maps <- map_images()
  path <- maps$path[match(group_id, maps$group_id)]
  regions <- read_regions()
  counties_px <- project_to_pixels(counties[counties$state_fips %in% lower48_fips(), ], fit_georef(path, counties))
  sample_county_votes(path, counties_px, regions)
}

test_that("Fresno County reads as California on the Group 1 map", {
  # Fresno (06019) rather than Los Angeles, which sits under its own city label.
  votes <- votes_for(1)
  fresno <- votes[votes$geoid == "06019", ]
  expect_equal(fresno$region_id[which.max(fresno$n)], 3L)
  expect_gt(max(fresno$n) / sum(fresno$n), 0.9)
})

test_that("a county outside the map's group reads as gray only", {
  votes <- votes_for(1)
  cook <- votes[votes$geoid == "17031", ]
  expect_true(all(is.na(cook$region_id) | cook$region_id == -1L))
  expect_gt(sum(cook$n[is.na(cook$region_id)]) / sum(cook$n), 0.9)
})

# classify_county() takes votes stacked across maps. region_id NA = gray
# (region not shown on that map), -1 = other (borders, labels, stars).
synthetic <- function(geoid, region_id, n) {
  tibble::tibble(geoid = geoid, region_id = as.integer(region_id), n = as.integer(n))
}

test_that("a unanimous county is classified without review", {
  out <- classify_county(synthetic("A", c(5, NA), c(100, 500)))
  expect_equal(out$region_id, 5L)
  expect_false(out$needs_review)
  expect_gt(out$confidence, 0.95)
})

test_that("a county split 55/45 between two regions needs review", {
  out <- classify_county(synthetic("A", c(15, 18), c(55, 45)))
  expect_equal(out$region_id, 15L)
  expect_true(out$needs_review)
})

test_that("a county with no colored pixels is NA and needs review", {
  out <- classify_county(synthetic("A", NA, 300))
  expect_true(is.na(out$region_id))
  expect_true(out$needs_review)
})

test_that("a county with only a handful of pixels needs review", {
  out <- classify_county(synthetic("A", 9, 4))
  expect_equal(out$region_id, 9L)
  expect_true(out$needs_review)
})

test_that("a county mostly covered by a label needs review", {
  out <- classify_county(synthetic("A", c(9, -1), c(30, 70)))
  expect_equal(out$region_id, 9L)
  expect_true(out$needs_review)
})

test_that("classify_county returns one row per county", {
  votes <- dplyr::bind_rows(synthetic("A", 5, 100), synthetic("B", c(15, 18), c(55, 45)))
  out <- classify_county(votes)
  expect_equal(sort(out$geoid), c("A", "B"))
  expect_named(out, c("geoid", "region_id", "confidence", "needs_review"))
})

test_that("label pixels on maps where the county is gray do not count against it", {
  votes <- tibble::tibble(
    geoid = "A",
    region_id = c(5L, -1L, NA, -1L),
    n = c(100L, 5L, 100L, 400L),
    map = c("own_group.png", "own_group.png", "other_group.png", "other_group.png")
  )
  tallies <- tally_votes(votes)
  expect_equal(tallies$n_colored, 100L)
  expect_equal(tallies$n_other, 5L)
  expect_false(classify_county(votes)$needs_review)
})

test_that("a county gray on every map keeps all its pixels in the tally", {
  votes <- tibble::tibble(geoid = "A", region_id = c(NA, -1L), n = c(50L, 7L), map = c("a.png", "b.png"))
  tallies <- tally_votes(votes)
  expect_true(is.na(tallies$top_region))
  expect_equal(tallies$n_other, 7L)
})
