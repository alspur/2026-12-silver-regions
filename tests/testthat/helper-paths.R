# testthat runs with tests/testthat as the working directory; resolve
# project files from the root so tests and scripts share the same paths.
proj_path <- function(...) {
  file.path(normalizePath(file.path(testthat::test_path(), "..", "..")), ...)
}
