test_that("regions table matches the article's table", {
  regions <- readr::read_csv(proj_path("data-raw", "regions.csv"), col_types = "iccccci")

  expect_equal(regions$region_id, 1:18)
  expect_equal(regions$region_name, c(
    "Hawaii & Pacific Islands", "Alaska", "California", "Pacific Northwest",
    "Mountain West", "Southwest", "Texas", "New England", "Empire",
    "Mid-Atlantic", "Appalachia", "South Florida & Puerto Rico",
    "Gulf & Delta", "Southeast", "Rust Belt", "Upper Midwest", "Prairie",
    "Crossroads"
  ))
  expect_equal(regions$capital, c(
    "Honolulu", "Anchorage", "Sacramento", "Seattle", "Denver", "Phoenix",
    "Austin", "Boston", "New York", "Baltimore", "Charleston", "Miami",
    "New Orleans", "Atlanta", "Detroit", "Minneapolis", "Kansas City",
    "Louisville"
  ))
  expect_equal(dplyr::n_distinct(regions$group), 6)
  expect_equal(dplyr::n_distinct(regions$fill_hex), 18)
  expect_true(all(grepl("^#[0-9A-F]{6}$", regions$fill_hex)))
  expect_true(all(grepl("^[0-9]{5}$", regions$capital_geoid)))
})
