# Silver's 18 regions of the United States, as data

A county-to-region crosswalk reconstructing the map in Nate Silver's
"The 18 regions of the United States" (Silver Bulletin, 2026-12-23,
https://www.natesilver.net/p/the-18-regions-of-the-united-states), plus R
helpers for pulling Census data and mapping by region.

Silver published the map and his reasoning but no county list. This crosswalk
is a reconstruction, not his data. Where it and his map disagree, his map wins.

## Use it

```r
for (f in setdiff(list.files("R", full.names = TRUE), "R/build_crosswalk.R")) source(f)

crosswalk <- read_crosswalk()           # one row per county
regions <- region_sf()                  # one polygon per region (sf)
plot_regions()                          # check map in Silver's colors

# Population by region, ACS 5-year 2020-2024
get_region_acs("B01003_001")

# Medians, means and rates are refused under the default summary = "sum".
# Pull counties and build your own ratio from counts:
get_region_acs(c("B19025_001", "B11001_001"), summary = "none")
```

`data/county_region_crosswalk.csv` works on its own in any tool. Columns:
`geoid`, `county_name`, `state_abbr`, `region_id` (1 to 18), `region_name`,
`group`, `capital`, `method`, `confidence`, `needs_confirmation`.

- `confidence` is the share of a county's colored map pixels that agree with
  its region. It is filled only where `method` is `image`, and blank elsewhere.
  It is not a general quality score, so do not filter on it across methods.
- `needs_confirmation` is TRUE for four by-eye calls made on almost no pixel
  evidence (listed below).

## Vintage and coverage

- Counties are 2024 definitions (3,235 county equivalents), including
  Connecticut's nine planning regions. Data on pre-2022 Connecticut counties
  will not join.
- `get_region_acs()` defaults to the ACS 5-year 2020-2024 file (`year = 2024`).
- The crosswalk covers the 50 states, DC, Puerto Rico, Guam, the Northern
  Mariana Islands, American Samoa and the U.S. Virgin Islands. ACS covers only
  the states, DC and Puerto Rico, and `get_region_acs()` says so each time.

## How each county was decided

The `method` column records which of these settled a county:

| method | counties | meaning |
|---|---|---|
| `text_rule` | 719 | The article states it (whole states, Malheur OR, Clark NV, El Paso and Hudspeth TX, Union SD). Rules and citations are in `data-raw/text_rules.csv`. |
| `image` | 2,228 | Fill color read off Silver's maps after fitting them to county boundaries. Trusted when the top color holds at least 90 percent of colored pixels, with at least 10 pixels, and labels hide no more than half the county. |
| `image_neighbors` | 191 | A weak read (usually a tiny county) where every readable neighbor is one region and the county's own pixels do not disagree. A county with no pixels of its own is only settled this way when all its neighbors are readable. |
| `manual` | 97 | Resolved by eye from zoomed overlays. Reasons are in `data-raw/manual_overrides.csv`. |

Of the 97 manual calls, 96 were made by Claude and have not been checked by a
person; Alex confirmed Greater Bridgeport CT as Empire. Four are flagged
`needs_confirmation` because the maps show almost nothing there: Middlesex NJ,
Fulton KY, Garrard KY and Sequatchie TN. Confirm those before using the
crosswalk in published work.

Checks that the reconstruction matches the article: exactly seven Wisconsin
counties are Rust Belt, the Kansas counties in the Mountain West are the four
on Mountain time, and about 40 named cities and counties land where the text
puts them (`tests/testthat/test-crosswalk.R`).

## Rebuild the crosswalk

The build reads the article's map images, which are subscriber content and
are not in this repository. Save the article as a PDF to
`source/silver-18-regions.pdf`, then:

```bash
pdfimages -png source/silver-18-regions.pdf source/img/m
```

```bash
Rscript R/build_crosswalk.R --resample
```

To change a county, add a row to `data-raw/manual_overrides.csv` and rerun
`Rscript R/build_crosswalk.R`. Run the tests with `Rscript tests/testthat.R`
(some need the images and a Census API key).
