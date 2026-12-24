# Run from the project root: Rscript tests/testthat.R
library(testthat)
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) {
  if (basename(f) != "build_crosswalk.R") source(f)
}
test_dir("tests/testthat", stop_on_failure = TRUE)
