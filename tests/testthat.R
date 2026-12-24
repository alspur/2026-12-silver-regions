# Run all tests from the project root: Rscript tests/testthat.R
#
# Tests that read the map images need them under source/img/, which is not in
# this repository; tests that call the Census API need a CENSUS_API_KEY and
# are skipped without one.
library(testthat)
source("load.R")
test_dir("tests/testthat", stop_on_failure = TRUE)
