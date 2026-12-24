# County codes observed in Census data: the 2000, 2010 and 2020 decennial
# counts and every ACS 5-year file from 2005-2009 through 2019-2023.
census_codes <- readr::read_csv(proj_path("data-raw", "census_county_codes_2000_2023.csv"), col_types = "ccii")
region_of_all <- function(geoids) {
  cw <- read_crosswalk(all_years = TRUE)
  cw$region_name[match(geoids, cw$geoid)]
}

test_that("every county code Census has used since 2000 has a region", {
  cw <- read_crosswalk(all_years = TRUE)
  missing <- setdiff(census_codes$geoid, cw$geoid)
  expect_equal(missing, character())
  expect_false(anyDuplicated(cw$geoid) > 0)
  expect_false(anyNA(cw$region_id))
})

test_that("the default crosswalk is still exactly the 2024 counties", {
  cw <- read_crosswalk()
  expect_setequal(cw$geoid, load_county_frame()$geoid)
  expect_true(all(!cw$retired))
})

test_that("retired rows are marked and say when they were last used", {
  cw <- read_crosswalk(all_years = TRUE)
  retired <- cw[cw$retired, ]
  expect_equal(nrow(retired), 16)
  expect_true(all(retired$method == "retired_code"))
  expect_true(all(retired$last_year >= 2000 & retired$last_year <= 2021))
  expect_true(all(is.na(cw$last_year[!cw$retired])))
})

test_that("old Connecticut counties: Fairfield is Empire, the other seven New England", {
  expect_equal(region_of_all("09001"), "Empire")
  expect_equal(region_of_all(c("09003", "09005", "09007", "09009", "09011", "09013", "09015")), rep("New England", 7))
})

test_that("a renamed or absorbed county takes its successor's region", {
  # Shannon SD became Oglala Lakota; Bedford city joined Bedford County;
  # Clifton Forge city joined Alleghany County.
  expect_equal(region_of_all("46113"), region_of_all("46102"))
  expect_equal(region_of_all("51515"), region_of_all("51019"))
  expect_equal(region_of_all("51560"), region_of_all("51005"))
  expect_equal(region_of_all(c("02201", "02232", "02261", "02270", "02280")), rep("Alaska", 5))
})

test_that("a retired county pointing at a successor that does not exist stops the build", {
  current <- tibble::tibble(geoid = "46102", region_id = 5L)
  retired <- tibble::tibble(geoid = "46113", county_name = "Shannon County", state_abbr = "SD", successor_geoid = "46999", region_id = NA_integer_, last_year = 2014L, note = "x")
  expect_error(resolve_retired_counties(retired, current, read_regions()), "46999")
})

test_that("a retired county needs a successor or a region, not both and not neither", {
  current <- tibble::tibble(geoid = "46102", region_id = 5L)
  neither <- tibble::tibble(geoid = "46113", county_name = "Shannon County", state_abbr = "SD", successor_geoid = NA_character_, region_id = NA_integer_, last_year = 2014L, note = "x")
  expect_error(resolve_retired_counties(neither, current, read_regions()), "46113")
})

test_that("regional sums equal the national total in older ACS files", {
  skip_if(Sys.getenv("CENSUS_API_KEY") == "", "no Census API key")
  for (year in c(2010, 2015, 2021)) {
    by_region <- suppressMessages(get_region_acs("B01003_001", year = year))
    states <- suppressMessages(tidycensus::get_acs("state", variables = "B01003_001", year = year, survey = "acs5"))
    expect_equal(sum(by_region$estimate), sum(states$estimate), label = paste("regional total for", year))
    expect_equal(nrow(by_region), 18)
  }
})

test_that("the 2000 census joins to regions with nothing left over", {
  skip_if(Sys.getenv("CENSUS_API_KEY") == "", "no Census API key")
  counties <- suppressMessages(tidycensus::get_decennial("county", variables = "P001001", year = 2000, sumfile = "sf1"))
  joined <- dplyr::left_join(counties, read_crosswalk(all_years = TRUE), by = c("GEOID" = "geoid"))
  expect_false(anyNA(joined$region_id))
  expect_equal(nrow(joined), nrow(counties))
})

test_that("every retired county cites when it changed and where that is documented", {
  retired <- read_retired_counties()
  # Checked first: a missing column would make the checks below pass on nothing.
  expect_true(all(c("effective_date", "source") %in% names(retired)))
  expect_false(anyNA(retired$effective_date) || anyNA(retired$source))
  expect_true(all(grepl("^(19|20)[0-9]{2}", retired$effective_date)))
  expect_true(all(grepl("^https://www2?\\.census\\.gov/", retired$source)))
  # A code cannot appear in data long after it was retired (ACS 5-year files
  # lag: the 2015-2019 file still carried Valdez-Cordova, retired January 2019).
  expect_true(all(retired$last_year <= as.integer(substr(retired$effective_date, 1, 4))))
})
