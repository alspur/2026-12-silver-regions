frame <- tibble::tibble(
  geoid = c("06001", "06003", "41045", "41001", "02020", "48001"),
  state_abbr = c("CA", "CA", "OR", "OR", "AK", "TX")
)
image <- function(geoid, region_id, confidence = 0.99, needs_review = FALSE) {
  tibble::tibble(geoid = geoid, region_id = as.integer(region_id), confidence = confidence, needs_review = needs_review)
}
rules <- read_text_rules()

test_that("a county override beats a disagreeing image read and records the conflict", {
  out <- apply_text_rules(image("41045", 4), frame, rules)
  malheur <- out[out$geoid == "41045", ]
  expect_equal(malheur$region_id, 5L)
  expect_equal(malheur$method, "text_rule")
  expect_true(malheur$conflict)
})

test_that("an override that agrees with the image is not a conflict", {
  out <- apply_text_rules(image("41045", 5), frame, rules)
  expect_false(out$conflict[out$geoid == "41045"])
})

test_that("a state override assigns every county in the state", {
  out <- apply_text_rules(image(c("06001", "06003"), c(3, 5)), frame, rules)
  ca <- out[out$state_abbr == "CA", ]
  expect_equal(ca$region_id, c(3L, 3L))
  expect_equal(ca$method, c("text_rule", "text_rule"))
  expect_equal(ca$conflict, c(FALSE, TRUE))
})

test_that("a state default fills a county only when the image has no read", {
  out <- apply_text_rules(image(c("41001", "48001"), c(5, NA), needs_review = c(FALSE, TRUE)), frame, rules)
  expect_equal(out$region_id[out$geoid == "41001"], 5L)
  expect_equal(out$method[out$geoid == "41001"], "image")
  expect_equal(out$region_id[out$geoid == "48001"], 7L)
  expect_equal(out$method[out$geoid == "48001"], "text_default")
  expect_true(out$needs_review[out$geoid == "48001"])
})

test_that("counties never sampled from a map still get a region from the text", {
  out <- apply_text_rules(image(character(), integer()), frame, rules)
  expect_equal(out$region_id[out$geoid == "02020"], 2L)
  expect_false(out$needs_review[out$geoid == "02020"])
})

test_that("every rule cites the article and names a real region", {
  expect_true(all(nchar(rules$citation) > 10))
  expect_true(all(rules$region_id %in% 1:18))
  expect_true(all(rules$strength %in% c("override", "default")))
  expect_false(anyDuplicated(rules[rules$scope == "state", ]$state_abbr) > 0)
})

test_that("an override over an untrusted image read is not a conflict", {
  # e.g. Sacramento, where the only colored pixels are noise around the star
  out <- apply_text_rules(image("06001", 17, confidence = 0.6, needs_review = TRUE), frame, rules)
  expect_equal(out$region_id[out$geoid == "06001"], 3L)
  expect_false(out$conflict[out$geoid == "06001"])
})
