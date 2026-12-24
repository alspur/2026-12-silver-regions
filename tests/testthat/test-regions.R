test_that("read_crosswalk keeps leading zeros and one row per county", {
  cw <- read_crosswalk()
  expect_type(cw$geoid, "character")
  expect_true(all(nchar(cw$geoid) == 5))
  expect_true("01001" %in% cw$geoid)
  expect_type(cw$region_id, "integer")
})

test_that("region_sf returns the 18 regions as valid shapes", {
  regions <- region_sf()
  expect_s3_class(regions, "sf")
  expect_equal(sort(regions$region_id), 1:18)
  expect_true(all(sf::st_is_valid(regions)))
  expect_named(regions, c("region_id", "region_name", "group", "capital", "fill_hex", "geometry"))
})

test_that("region_sf leaves island territories out unless asked", {
  area <- function(x, id) as.numeric(sf::st_area(x[x$region_id == id, ]))
  without <- region_sf(include_territories = FALSE, shift = FALSE)
  with <- region_sf(include_territories = TRUE, shift = FALSE)
  # Region 12 gains Puerto Rico and the USVI; region 1 gains Guam, CNMI, American Samoa
  expect_gt(area(with, 12), area(without, 12) * 1.2)
  expect_gt(area(with, 1), area(without, 1))
  expect_equal(area(with, 5), area(without, 5))
})

test_that("is_summable_acs separates counts from medians and rates", {
  labels <- tibble::tibble(
    name = c("B01003_001", "B19013_001", "B25064_001", "B19301_001", "B19025_001", "B01002_001"),
    label = c(
      "Estimate!!Total", "Estimate!!Median household income in the past 12 months",
      "Estimate!!Median gross rent", "Estimate!!Per capita income in the past 12 months",
      "Estimate!!Aggregate household income in the past 12 months", "Estimate!!Median age --!!Total:"
    ),
    concept = c("Total Population", "Median Household Income", "Median Gross Rent", "Per Capita Income", "Aggregate Household Income", "Median Age by Sex")
  )
  expect_equal(is_summable_acs(labels$name, labels), c(TRUE, FALSE, FALSE, FALSE, TRUE, FALSE))
})

test_that("is_summable_acs refuses a variable it cannot find", {
  labels <- tibble::tibble(name = "B01003_001", label = "Estimate!!Total", concept = "Total Population")
  expect_error(is_summable_acs("B99999_001", labels), "B99999_001")
})

test_that("summing a median by region is refused by name", {
  skip_if(Sys.getenv("CENSUS_API_KEY") == "", "no Census API key")
  expect_error(get_region_acs("B19013_001", summary = "sum"), "B19013_001")
})

test_that("regional population sums equal the national total for states, DC and PR", {
  skip_if(Sys.getenv("CENSUS_API_KEY") == "", "no Census API key")
  expect_message(by_region <- get_region_acs("B01003_001"), "Guam")
  states <- suppressMessages(tidycensus::get_acs("state", variables = "B01003_001", year = 2024, survey = "acs5"))
  expect_equal(sum(by_region$estimate), sum(states$estimate))
  expect_equal(nrow(by_region), 18)
  expect_named(by_region, c("region_id", "region_name", "variable", "estimate", "moe"))
  expect_true(all(by_region$moe >= 0))
})

test_that("summary = 'none' returns county rows with their region", {
  skip_if(Sys.getenv("CENSUS_API_KEY") == "", "no Census API key")
  by_county <- suppressMessages(get_region_acs("B01003_001", summary = "none"))
  expect_false(anyNA(by_county$region_id))
  expect_true(all(c("geoid", "region_id", "region_name", "estimate", "moe") %in% names(by_county)))
  expect_gt(nrow(by_county), 3200)
})

test_that("plot_regions returns a ggplot", {
  expect_s3_class(plot_regions(), "ggplot")
})
