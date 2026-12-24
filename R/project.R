# Shared basics: where the project lives, the region table, and the county
# boundaries everything else is built on.

#' The project's top folder, found by walking up from the working directory
#' until data-raw/regions.csv appears. Lets scripts and tests share paths.
project_root <- function() {
  root <- getOption("silver_regions.root")
  if (!is.null(root)) {
    return(root)
  }
  dir <- normalizePath(getwd())
  while (!file.exists(file.path(dir, "data-raw", "regions.csv"))) {
    parent <- dirname(dir)
    if (identical(parent, dir)) {
      stop("Could not find the project root (no data-raw/regions.csv above ", getwd(), ").")
    }
    dir <- parent
  }
  dir
}

# State FIPS codes for the places that are not states or DC.
ISLAND_AREA_FIPS <- c("60", "66", "69", "78") # American Samoa, Guam, Northern Marianas, U.S. Virgin Islands
TERRITORY_FIPS <- c(ISLAND_AREA_FIPS, "72") # plus Puerto Rico

#' State FIPS codes of the 48 contiguous states and DC: the part of the
#' country drawn on Silver's main map, as opposed to his insets.
lower48_fips <- function() {
  unused_codes <- c("03", "07", "14", "43", "52")
  setdiff(sprintf("%02d", 1:56), c("02", "15", unused_codes))
}

#' The 18 regions: id, name, group, capital, the capital's county, map fill
#' color, and which of Silver's six group maps shows the region.
read_regions <- function(path = file.path(project_root(), "data-raw", "regions.csv")) {
  readr::read_csv(path, col_types = "iccccci")
}

#' 2024 county equivalents for all states, DC, Puerto Rico and the island
#' areas, as an sf object in longitude/latitude.
#'
#' Downloaded once from the Census Bureau's cartographic boundary files and
#' cached under source/cache/ (which is not in version control).
load_county_frame <- function(cache_dir = file.path(project_root(), "source", "cache")) {
  cache_file <- file.path(cache_dir, "counties_2024.rds")
  if (file.exists(cache_file)) {
    # readRDS restores the classes but doesn't register sf's geometry and join methods.
    loadNamespace("sf")
    return(readRDS(cache_file))
  }
  options(tigris_use_cache = TRUE)
  counties <- tigris::counties(year = 2024, cb = TRUE, progress_bar = FALSE) |>
    dplyr::transmute(
      geoid = GEOID,
      county_name = NAMELSAD,
      state_abbr = STUSPS,
      state_fips = STATEFP
    ) |>
    sf::st_transform(4326) |>
    dplyr::arrange(geoid)
  dir.create(cache_dir, recursive = TRUE, showWarnings = FALSE)
  saveRDS(counties, cache_file)
  counties
}
