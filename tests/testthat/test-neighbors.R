# A is the county in question; B, C, D are its neighbors.
result <- function(region_id, needs_review, method = "image") {
  tibble::tibble(
    geoid = c("A", "B", "C", "D"), state_abbr = "XX", region_id = as.integer(region_id),
    method = method, confidence = 0.5, needs_review = needs_review, conflict = FALSE
  )
}
tallies <- function(top) tibble::tibble(geoid = c("A", "B", "C", "D"), top_region = as.integer(top))
neighbors <- tibble::tibble(geoid = c("A", "A", "A"), neighbor = c("B", "C", "D"))

test_that("a weak read surrounded by one region is settled as that region", {
  out <- resolve_by_neighbors(result(c(5, 5, 5, 5), c(TRUE, FALSE, FALSE, FALSE)), tallies(c(5, 5, 5, 5)), neighbors)
  a <- out[out$geoid == "A", ]
  expect_equal(a$region_id, 5L)
  expect_false(a$needs_review)
  expect_equal(a$method, "image_neighbors")
})

test_that("a county with no color read takes the region all its neighbors share", {
  out <- resolve_by_neighbors(result(c(NA, 5, 5, 5), c(TRUE, FALSE, FALSE, FALSE)), tallies(c(NA, 5, 5, 5)), neighbors)
  expect_equal(out$region_id[out$geoid == "A"], 5L)
  expect_false(out$needs_review[out$geoid == "A"])
})

test_that("a county on a region line stays in review", {
  out <- resolve_by_neighbors(result(c(5, 5, 5, 17), c(TRUE, FALSE, FALSE, FALSE)), tallies(c(5, 5, 5, 17)), neighbors)
  expect_true(out$needs_review[out$geoid == "A"])
  expect_equal(out$method[out$geoid == "A"], "image")
})

test_that("a county whose own color disagrees with its neighbors stays in review", {
  out <- resolve_by_neighbors(result(c(17, 5, 5, 5), c(TRUE, FALSE, FALSE, FALSE)), tallies(c(17, 5, 5, 5)), neighbors)
  expect_true(out$needs_review[out$geoid == "A"])
  expect_equal(out$region_id[out$geoid == "A"], 17L)
})

test_that("an unsettled neighbor counts by its top color, but one settled neighbor is required", {
  weak_neighbor <- resolve_by_neighbors(result(c(5, 5, 5, 5), c(TRUE, TRUE, FALSE, FALSE)), tallies(c(5, 5, 5, 5)), neighbors)
  expect_false(weak_neighbor$needs_review[weak_neighbor$geoid == "A"])

  none_settled <- resolve_by_neighbors(result(c(5, 5, 5, 5), c(TRUE, TRUE, TRUE, TRUE)), tallies(c(5, 5, 5, 5)), neighbors)
  expect_true(none_settled$needs_review[none_settled$geoid == "A"])
})

test_that("counties already settled are left alone", {
  out <- resolve_by_neighbors(result(c(17, 5, 5, 5), c(FALSE, FALSE, FALSE, FALSE), "text_rule"), tallies(c(5, 5, 5, 5)), neighbors)
  expect_equal(out$region_id[out$geoid == "A"], 17L)
  expect_equal(out$method[out$geoid == "A"], "text_rule")
})

test_that("a county with no read is not settled while any neighbor is unreadable", {
  # D has no color read and is unsettled, so it could sit across a region line.
  out <- resolve_by_neighbors(result(c(NA, 13, 13, NA), c(TRUE, FALSE, FALSE, TRUE)), tallies(c(NA, 13, 13, NA)), neighbors)
  expect_true(out$needs_review[out$geoid == "A"])
  expect_true(is.na(out$region_id[out$geoid == "A"]))
})

test_that("a county with its own agreeing read is settled despite an unreadable neighbor", {
  out <- resolve_by_neighbors(result(c(13, 13, 13, NA), c(TRUE, FALSE, FALSE, TRUE)), tallies(c(13, 13, 13, NA)), neighbors)
  expect_false(out$needs_review[out$geoid == "A"])
  expect_equal(out$region_id[out$geoid == "A"], 13L)
})
