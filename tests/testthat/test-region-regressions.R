test_that("regional margins of error use the individual county estimates", {
  labels <- tibble::tibble(
    name = c("B01001_003", "B01003_001"),
    label = c("Estimate!!Total:!!Male:!!Under 5 years", "Estimate!!Total"),
    concept = c("Sex by Age", "Total Population")
  )
  counties <- tibble::tibble(
    GEOID = rep(c("01001", "01005", "01007"), 2),
    NAME = rep(c("Autauga", "Barbour", "Bibb"), 2),
    variable = rep(labels$name, each = 3),
    estimate = c(0, 0, 10, 100, 200, 300),
    moe = c(5, 5, 12, NA, NA, NA)
  )
  local_mocked_bindings(
    load_variables = function(...) labels,
    get_acs = function(...) counties,
    .package = "tidycensus"
  )

  out <- suppressMessages(get_region_acs(labels$name))
  expect_named(out, c("region_id", "region_name", "variable", "estimate", "moe"))
  expect_equal(out$variable, labels$name)
  expect_equal(out$estimate, c(10, 600))
  # The repeated MOE for zero estimates counts once. Controlled totals have no MOE.
  expect_equal(out$moe, c(sqrt(5^2 + 12^2), 0))
})

test_that("housing quartiles are refused for sums but available as county rows", {
  labels <- tibble::tibble(
    name = c("B25057_001", "B25059_001", "B25076_001", "B25078_001", "B25138_001", "B25139_001"),
    label = "Estimate",
    concept = c(
      "Lower Contract Rent Quartile (Dollars)", "Upper Contract Rent Quartile (Dollars)",
      "Lower Value Quartile (Dollars)", "Upper Value Quartile (Dollars)",
      "Lower Gross Rent Quartile (Dollars)", "Upper Gross Rent Quartile (Dollars)"
    )
  )
  local_mocked_bindings(
    load_variables = function(...) labels,
    get_acs = function(...) tibble::tibble(
      GEOID = "01001", NAME = "Autauga", variable = "B25076_001", estimate = 100000, moe = 500
    ),
    .package = "tidycensus"
  )

  expect_false(any(is_summable_acs(labels$name, labels)))
  expect_error(suppressMessages(get_region_acs("B25076_001")), "B25076_001")
  county <- suppressMessages(get_region_acs("B25076_001", summary = "none"))
  expect_equal(county$estimate, 100000)
})

test_that("plot_regions works first in a fresh session with cached county geometry", {
  withr::local_dir(proj_path())
  load_county_frame() # Populate the cache before starting the clean session.
  code <- '
    source("load.R")
    stopifnot(!"sf" %in% loadedNamespaces())
    map <- plot_regions(shift = FALSE)
    stopifnot(inherits(map, "ggplot"))
  '
  output <- system2(
    file.path(R.home("bin"), "Rscript"), c("--vanilla", "-e", shQuote(code)),
    stdout = TRUE, stderr = TRUE
  )
  expect_null(attr(output, "status"), info = paste(output, collapse = "\n"))
})
