# Nate Silver's 18 regions of the United States, as a county crosswalk

In ["The 18 regions of the United States"](https://www.natesilver.net/p/the-18-regions-of-the-united-states)
(Silver Bulletin, December 23, 2026), Nate Silver divides the country into 18
regions built from whole counties. He published the map and his reasoning but
not a list of which county is in which region.

This repository is that list: every U.S. county matched to one of the 18
regions, as a CSV you can join to any county-level data.

**This is an unofficial reconstruction, not Silver's own data.** It is not
affiliated with or endorsed by Nate Silver or Silver Bulletin. It was read off
his published maps and checked against the text in his piece. Where it and his map
disagree, his map is right, and if he publishes his own county list, use that
instead. See [How reliable is it?](#how-reliable-is-it) before using
it in published work.

This was built by Alex Spurrier with [Claude](https://claude.com/claude-code),
Anthropic's AI model. Claude wrote the code and made the first pass at every
county assignment; the judgment calls were reviewed by Alex. The regional
scheme itself is Nate Silver's.

## The 18 regions

| # | Region | Group | Proposed capital | Counties |
|---|---|---|---|---|
| 1 | Hawaii & Pacific Islands | The West Coast | Honolulu | 15 |
| 2 | Alaska | The West Coast | Anchorage | 30 |
| 3 | California | The West Coast | Sacramento | 58 |
| 4 | Pacific Northwest | The West Coast | Seattle | 84 |
| 5 | Mountain West | The Interior West | Denver | 266 |
| 6 | Southwest | The Interior West | Phoenix | 54 |
| 7 | Texas | The Interior West | Austin | 252 |
| 8 | New England | The East | Boston | 66 |
| 9 | Empire | The East | New York | 49 |
| 10 | Mid-Atlantic | The East | Baltimore | 137 |
| 11 | Appalachia | The South | Charleston | 251 |
| 12 | South Florida & Puerto Rico | The South | Miami | 85 |
| 13 | Gulf & Delta | The South | New Orleans | 261 |
| 14 | Southeast | The South | Atlanta | 435 |
| 15 | Rust Belt | The Great Lakes | Detroit | 189 |
| 16 | Upper Midwest | The Great Lakes | Minneapolis | 294 |
| 17 | Prairie | The Midwest/South Boundary Zone | Kansas City | 473 |
| 18 | Crossroads | The Midwest/South Boundary Zone | Louisville | 236 |

Counts are 2024 county equivalents. Alaska and California are the only
regions that match a single state exactly; 29 states are split between two or
more regions.

## Which file do I want?

Both files are in [`data/`](data/). You do not need to run any code to use them.

| Task | Use | Rows |
|---|---|---|
| Join county data from 2000 onward, including recent data | [`county_region_crosswalk_all_years.csv`](data/county_region_crosswalk_all_years.csv) | 3,251 |
| Draw a map or count counties using 2024 boundaries | [`county_region_crosswalk.csv`](data/county_region_crosswalk.csv) | 3,235 |

**Use the all-years file for joins.** It has one row per code and includes
16 [retired codes](#older-data). Data sources can switch to new boundaries
at different times. Counting rows in this file would count some places twice.

## How to use it

Join on the five-digit county FIPS code, which is the `geoid` column.

**Keep the county code as text.** Codes for Alabama through Connecticut start
with a zero (Autauga County, Alabama is `01001`). Software that reads the
column as a number turns that into `1001`, and those counties then fail to
match. This is the most common way a join on this file goes wrong.

### R

```r
library(readr)
library(dplyr)

crosswalk <- read_csv(
  "data/county_region_crosswalk_all_years.csv",
  col_types = cols(geoid = col_character())
)

# your_data needs a five-character county FIPS column, here called county_fips
joined <- your_data |>
  left_join(select(crosswalk, geoid, region_id, region_name), by = c("county_fips" = "geoid"))
stopifnot(!anyNA(joined$region_id))

joined |>
  summarise(total = sum(value), .by = c(region_id, region_name)) |>
  arrange(region_id)
```

### Python

```python
import pandas as pd

crosswalk = pd.read_csv("data/county_region_crosswalk_all_years.csv", dtype={"geoid": str})

# your_data needs a five-character county FIPS column, here called county_fips
merged = your_data.merge(
    crosswalk[["geoid", "region_id", "region_name"]],
    left_on="county_fips", right_on="geoid", how="left", validate="many_to_one",
)
if merged["region_id"].isna().any():
    raise ValueError("Check unmatched county FIPS codes before summing.")
by_region = merged.groupby(["region_id", "region_name"])["value"].sum()
```

### Adding things up by region

Sum counts and totals across counties within each year. If your data span
multiple years, include the year in the grouping columns in the examples above.

For a mean or rate, sum the numerator and denominator separately and then
divide. For example, total household income divided by the number of
households gives **mean** household income. Regional medians and quartiles
require information about the underlying distribution. County medians and
quartiles alone are insufficient.

## What the columns mean

| Column | Meaning |
|---|---|
| `geoid` | Five-digit county FIPS code: two digits for the state, three for the county. Text, with leading zeros. |
| `county_name` | County name as the Census Bureau writes it, such as "Cook County" or "Baltimore city". |
| `state_abbr` | Two-letter postal abbreviation. Includes DC, PR, GU, MP, AS and VI. |
| `region_id` | Region number, 1 to 18, in the order Silver presents them. |
| `region_name` | Region name. |
| `group` | Which of Silver's six groups the region belongs to. |
| `capital` | Silver's proposed capital city for the region. |
| `method` | How this county's region was decided. See the next section. |
| `confidence` | For `method = image` only, the share of the county's colored map pixels that match its region, from 0.9 to 1. Recorded as `NA` for every other method. It is not a general quality score, so do not filter on it across methods. |
| `retired` | All-years file only. TRUE for a county code that no longer exists. |
| `last_year` | All-years file only. The last year a retired code appears in the [Census extracts checked here](data-raw/census_county_codes_2000_2023.csv). Current codes have `NA`. |

## How reliable is it?

Silver's maps were lined up with real county boundaries, and each county's
region was read from the color of the pixels inside it. The rules he states
in the text were then applied on top. The `method` column says which of these
settled each county:

| `method` | Counties | What it means |
|---|---|---|
| `text_rule` | 719 | The article says so directly: whole states such as California, Minnesota and West Virginia, and named counties such as El Paso County, Texas. |
| `image` | 2,228 | Read from the map color, with at least 90 percent of the county's colored pixels agreeing. |
| `image_neighbors` | 191 | Too small or too hidden to read with confidence, but surrounded by a single region and not contradicted by its own pixels. |
| `manual` | 97 | Decided by looking closely at the maps, usually because a city label or capital star covers the county. |
| `retired_code` | 16 | All-years file only. A county code from an earlier year, given the region of the place it covered. |

Reasons to trust it:

- The color read alone, with no help from the text, puts exactly seven
  Wisconsin counties in the Rust Belt, which is the number Silver gives. The
  Kansas counties it puts in the Mountain West are exactly the four on
  Mountain time, the rule he describes.
- About 40 cities and counties he names land in the regions he names for them.
- Every region comes out as one connected piece, apart from offshore islands.

Reasons for caution:

- **The 97 manual decisions were made with AI assistance, and a person (Alex) has
  confirmed only five of them.** Most of the rest are not close calls: they
  are counties under the star marking a region's own capital, such as the five
  boroughs of New York. The reasoning for each is in
  [`data-raw/manual_overrides.csv`](data-raw/manual_overrides.csv), where the
  `reviewed` column marks the confirmed ones.
- **Five were real judgment calls**, on region lines where the maps are hard
  to read. All five have been reviewed against close-ups of the maps: Greater
  Bridgeport, Connecticut (Empire); Middlesex County, New Jersey (Empire);
  Garrard County, Kentucky (Appalachia); Sequatchie County, Tennessee
  (Crossroads); and Fulton County, Kentucky (Gulf & Delta). Fulton is the
  least certain, because a state-border line covers most of it on every map.
- Counties along region lines carry the most risk generally. Silver's maps
  are about 3.4 km per pixel, so a small border county may be judged on a
  handful of pixels.

## Older data

The crosswalk is built on 2024 county definitions. A few county codes have
changed since 2000, and the all-years file adds the 16 that were retired:

- **Connecticut (2022).** The Census Bureau replaced the state's eight
  counties with nine planning regions. The old Fairfield County is Empire and
  the other seven are New England. Some [2022 ACS tables combining metro
  areas and counties](https://www.census.gov/programs-surveys/acs/technical-documentation/user-notes/2023-01.html)
  still used the eight old counties.
- **Alaska.** Five census areas were split or renamed between 2007 and 2019.
  All of Alaska is one region, so nothing moves.
- **South Dakota (2015).** Shannon County became Oglala Lakota County.
- **Virginia.** The cities of Clifton Forge (2001) and Bedford (2013) became
  towns inside their surrounding counties.

Dates and sources for each are in
[`data-raw/retired_counties.csv`](data-raw/retired_counties.csv). They come
from the Census Bureau's
["Substantial Changes to Counties and County Equivalent Entities: 1970-Present"](https://www.census.gov/programs-surveys/geography/technical-documentation/county-changes.html)
and its notice on the
[Connecticut change](https://www2.census.gov/geo/pdfs/reference/ct_county_equiv_change.pdf).

The [county code inventory](data-raw/census_county_codes_2000_2023.csv)
covers the 2000, 2010 and 2020 censuses and every American Community Survey
(ACS) 5-year release from 2005–2009 through 2019–2023. All its codes are in
the all-years file, along with every county equivalent in the 2024 boundary
file. The inventory skips 2001–2008. An Alaska code with `last_year = 2000`
may therefore have remained in use for several more years. For the date a
code changed, see `effective_date` in the retired counties file.

Two limits:

- **One real break, in Connecticut.** Old counties and planning regions do not
  line up exactly, so three towns change region when data switches from one to
  the other: Shelton moves from Empire to New England, and New Milford and
  Bridgewater move from New England to Empire. The net effect is about 12,000
  fewer people counted in Empire, around 0.05 percent of its population,
  solely from the change in boundaries.
  `scripts/ct_shift_map.R` draws a map of it.
- **Nothing before 2000.** Codes retired in the 1990s are not included: Dade
  County, Florida (12025, renumbered as Miami-Dade 12086 in 1997); South
  Boston city, Virginia (51780); Yellowstone National Park, Montana (30113);
  and Skagway-Yakutat-Angoon, Alaska (02231).

## Territories

The crosswalk covers the 50 states, DC, Puerto Rico, Guam, the Northern
Mariana Islands, American Samoa and the U.S. Virgin Islands, because Silver
places all of them. Many federal datasets do not. The American Community
Survey covers the states, DC and Puerto Rico only, so a regional total built
from it leaves out the island areas in Hawaii & Pacific Islands and the Virgin
Islands in South Florida & Puerto Rico.

## R helpers

Run `source("load.R")` from the project folder. The helpers use `dplyr`
(1.1.0 or later), `readr`, `sf`, `tigris`, `tidycensus` and `ggplot2`.
The map functions download public Census boundaries on first use.
`get_region_acs()` needs a free [Census API key](https://api.census.gov/data/key_signup.html).

```r
source("load.R")

read_crosswalk()                   # 2024 counties
read_crosswalk(all_years = TRUE)   # plus retired county codes

region_sf()       # one polygon per region, as an sf object
plot_regions()    # the map, in Silver's colors

# Population by region from the American Community Survey
get_region_acs("B01003_001")                 # 2020-2024 file
get_region_acs("B01003_001", year = 2012)    # 2008-2012 file

# Get county rows for aggregate household income and number of households.
get_region_acs(c("B19025_001", "B11001_001"), summary = "none")
```

By default, `get_region_acs()` sums county estimates and combines their
margins of error with `tidycensus::moe_sum()`. It checks variable labels
and rejects common statistics such as medians, quartiles, means and rates.
Use `summary = "none"` to inspect county estimates without summing them.

## Rebuilding the crosswalk

The CSVs and R helpers work without Silver's maps. To reproduce the county
assignments, you'll also need `png`, `purrr`, `terra`, `tibble`, `tidyr` and
`withr`. Install `testthat` to run the tests.

1. Open [Silver's article](https://www.natesilver.net/p/the-18-regions-of-the-united-states)
   and save a PDF with all seven maps loaded. The original build used
   Safari's print-to-PDF output. The article and images are excluded from
   this repository.
2. Save the PDF as `source/silver-18-regions.pdf`. From the project root,
   extract the embedded images with Poppler's `pdfimages` utility.

   ```sh
   mkdir -p source/img
   pdfimages -png source/silver-18-regions.pdf source/img/m
   ```

3. Check the extracted PNGs. Image numbering can vary across PDFs. The
   six group maps in article order must be named `m-003.png` through
   `m-008.png`, followed by the combined map as `m-009.png`. Groups 1 and 6
   are 704 × 893 pixels, groups 2–5 are 1408 × 1786, and the combined map
   is 1408 × 2499. If the dimensions differ, check the image settings in
   [`R/georef.R`](R/georef.R) before proceeding.
4. Rebuild and test from the project root. The build overwrites both CSVs
   in `data/` and the review list in `data-raw/review.csv`.

   ```sh
   Rscript scripts/build_crosswalk.R --resample
   Rscript tests/testthat.R
   ```

The first run downloads county boundaries and caches the map fits and pixel
counts in `source/cache/`. Later builds can reuse the counts if you omit
`--resample`. Live Census tests run when `CENSUS_API_KEY` is set.

## How to cite

Please cite both the source of the regions and the source of the county
assignments.

For the regions:

> Nate Silver, "The 18 regions of the United States," Silver Bulletin,
> December 23, 2026. https://www.natesilver.net/p/the-18-regions-of-the-united-states

For the county crosswalk:

> Alex Spurrier, "County crosswalk for Nate Silver's 18 regions of the United
> States" (unofficial reconstruction), 2026.
> https://github.com/alspur/2026-12-silver-regions

## License

- **Code** (everything in `R/`, `scripts/`, `tests/` and `load.R`) is released
  under the [MIT License](LICENSE).
- **Data and documentation** (the files in `data/` and `data-raw/`, and this
  README) are released under
  [Creative Commons Attribution 4.0 International](LICENSE-DATA) (CC BY 4.0).
  Use and adapt them for anything, with credit (see
  [How to cite](#how-to-cite)).

Both licenses cover this repository's own work. Neither makes any claim on
Nate Silver's article, his maps, or the regional scheme itself, which are his.
Please credit him for the regions.
