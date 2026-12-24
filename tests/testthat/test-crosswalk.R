crosswalk_path <- proj_path("data", "county_region_crosswalk.csv")
read_cw <- function() read_crosswalk(crosswalk_path)
region_of <- function(cw, geoids) cw$region_name[match(geoids, cw$geoid)]

test_that("every 2024 county equivalent appears exactly once with a region", {
  cw <- read_cw()
  counties <- load_county_frame()
  expect_setequal(cw$geoid, counties$geoid)
  expect_false(anyDuplicated(cw$geoid) > 0)
  expect_false(anyNA(cw$region_id))
  expect_setequal(unique(cw$region_id), 1:18)
  expect_true(all(cw$method %in% c("text_rule", "image", "image_neighbors", "manual", "text_default")))
})

test_that("counties the article names land where it says", {
  cw <- read_cw()
  expect_equal(region_of(cw, "41045"), "Mountain West")
  expect_equal(region_of(cw, c("32003", "48141", "48229")), rep("Southwest", 3))
  expect_equal(region_of(cw, "46127"), "Prairie")
  expect_true(all(cw$region_name[substr(cw$geoid, 1, 2) == "54"] == "Appalachia"))
  expect_false(any(cw$region_name[substr(cw$geoid, 1, 2) == "36"] == "Appalachia"))
  expect_true(all(cw$region_name[substr(cw$geoid, 1, 2) == "06"] == "California"))
  expect_true(all(cw$region_name[substr(cw$geoid, 1, 2) == "27"] == "Upper Midwest"))
  expect_equal(sum(cw$region_name[substr(cw$geoid, 1, 2) == "55"] == "Rust Belt"), 7)
  expect_true(all(cw$region_name[substr(cw$geoid, 1, 2) == "55"] %in% c("Rust Belt", "Upper Midwest")))
})

test_that("anchor cities land in the regions the article gives them", {
  cw <- read_cw()
  # Chicago, Detroit, Pittsburgh, Buffalo, Cleveland, Milwaukee
  expect_equal(region_of(cw, c("17031", "26163", "42003", "36029", "39035", "55079")), rep("Rust Belt", 6))
  # Nashville, Louisville, Indianapolis, Columbus, Cincinnati, St. Louis city
  expect_equal(region_of(cw, c("47037", "21111", "18097", "39049", "39061", "29510")), rep("Crossroads", 6))
  expect_equal(region_of(cw, "12086"), "South Florida & Puerto Rico")
  # Pensacola, Memphis, Cairo IL, Little Rock
  expect_equal(region_of(cw, c("12033", "47157", "17003", "05119")), rep("Gulf & Delta", 4))
  # Traverse City, Marquette (Upper Peninsula)
  expect_equal(region_of(cw, c("26055", "26103")), rep("Upper Midwest", 2))
  # Philadelphia, Richmond, D.C.
  expect_equal(region_of(cw, c("42101", "51760", "11001")), rep("Mid-Atlantic", 3))
  # Albany, Knoxville, Charlotte, Orlando, Oklahoma City, Omaha, Boise, Spokane
  expect_equal(region_of(cw, "36001"), "Empire")
  expect_equal(region_of(cw, "47093"), "Appalachia")
  expect_equal(region_of(cw, c("37119", "12095")), rep("Southeast", 2))
  expect_equal(region_of(cw, c("40109", "31055")), rep("Prairie", 2))
  expect_equal(region_of(cw, "16001"), "Mountain West")
  expect_equal(region_of(cw, "53063"), "Pacific Northwest")
})

test_that("each capital sits in its own region", {
  cw <- read_cw()
  regions <- read_regions()
  expect_equal(cw$region_id[match(regions$capital_geoid, cw$geoid)], regions$region_id)
})

test_that("each lower-48 region is one contiguous piece", {
  cw <- read_cw()
  counties <- load_county_frame()
  lower48 <- counties[counties$state_fips %in% lower48_fips(), ] |>
    dplyr::left_join(cw[, c("geoid", "region_id")], by = "geoid") |>
    sf::st_transform(5070)
  for (id in sort(unique(lower48$region_id))) {
    # A 5 km buffer bridges rivers and narrow straits. Contiguity is judged
    # county by county: a county with offshore islands (Monroe, FL and the
    # Keys) is one unit, so its islands are not a break in the region.
    members <- lower48[lower48$region_id == id, ]
    buffered <- sf::st_buffer(members, 5000)
    pieces <- sf::st_cast(sf::st_union(buffered), "POLYGON")
    main <- pieces[which.max(sf::st_area(pieces))]
    stranded <- lengths(sf::st_intersects(buffered, main)) == 0
    stranded_share <- sum(as.numeric(sf::st_area(members))[stranded]) / sum(as.numeric(sf::st_area(members)))
    expect_lt(stranded_share, 0.01, label = paste("share of region", id, "cut off from its main body"))
  }
})

test_that("a manual override naming an unknown county stops the build", {
  counties <- tibble::tibble(geoid = c("06001", "06003"), state_abbr = "CA", county_name = c("A", "B"))
  overrides <- tibble::tibble(geoid = "99999", region_id = 3L, note = "typo", reviewed = FALSE, low_confidence = FALSE)
  expect_error(validate_overrides(overrides, counties, read_regions()), "99999")
})

test_that("a manual override naming an unknown region stops the build", {
  counties <- tibble::tibble(geoid = "06001", state_abbr = "CA", county_name = "A")
  overrides <- tibble::tibble(geoid = "06001", region_id = 19L, note = "typo", reviewed = FALSE, low_confidence = FALSE)
  expect_error(validate_overrides(overrides, counties, read_regions()), "19")
})

test_that("the committed crosswalk is what the build produces from its inputs", {
  votes_cache <- proj_path("source", "cache", "votes.rds")
  skip_if_not(file.exists(votes_cache), "no cached pixel votes")
  rebuilt <- assemble_crosswalk(readRDS(votes_cache), load_county_frame(), read_regions(), read_text_rules(), read_manual_overrides())
  cw <- read_cw()
  expect_equal(rebuilt$region_id, cw$region_id[match(rebuilt$geoid, cw$geoid)])
  expect_equal(rebuilt$method, cw$method[match(rebuilt$geoid, cw$geoid)])
})

test_that("confidence is the image read's share and is blank where the image did not decide", {
  cw <- read_cw()
  expect_true(all(is.na(cw$confidence[cw$method != "image"])))
  expect_true(all(cw$confidence[cw$method == "image"] >= 0.9))
})

test_that("the four region-line judgment calls are as confirmed on review", {
  cw <- read_cw()
  expect_equal(region_of(cw, "34023"), "Empire") # Middlesex NJ
  expect_equal(region_of(cw, "21075"), "Gulf & Delta") # Fulton KY
  expect_equal(region_of(cw, "21079"), "Appalachia") # Garrard KY
  expect_equal(region_of(cw, "47153"), "Crossroads") # Sequatchie TN
  expect_equal(region_of(cw, "09120"), "Empire") # Greater Bridgeport CT
})

test_that("no low-confidence manual call ships without a person confirming it", {
  overrides <- read_manual_overrides()
  expect_false(any(overrides$low_confidence & !overrides$reviewed))
  expect_false("needs_confirmation" %in% names(read_cw()))
})
