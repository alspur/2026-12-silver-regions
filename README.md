# Nate Silver's 18 regions of the United States, as a county crosswalk

In ["The 18 regions of the United States"](https://www.natesilver.net/p/the-18-regions-of-the-united-states)
(Silver Bulletin, December 23, 2026), Nate Silver divides the country into 18
regions built from whole counties. He published the map and his reasoning but
not a list of which county is in which region.

This repository is that list: every U.S. county matched to one of the 18
regions, as a CSV you can join to any county-level data.

**This is an unofficial reconstruction, not Silver's own data.** It is not
affiliated with or endorsed by Nate Silver or Silver Bulletin. It was read off
his published maps and checked against his text. Where it and his map
disagree, his map is right, and if he publishes his own county list, use that
instead. See [How reliable is it?](#how-reliable-is-it) before using
it in published work.

Built by Alex Spurrier with [Claude](https://claude.com/claude-code),
Anthropic's AI model. Claude wrote the code and made the first pass at every
county assignment; the judgment calls were reviewed by a person. The regional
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

| If your data is... | Use | Rows |
|---|---|---|
| From 2022 or later, or you are mapping or counting counties | [`county_region_crosswalk.csv`](data/county_region_crosswalk.csv) | 3,235 |
| From any year back to 2000, or a mix of years | [`county_region_crosswalk_all_years.csv`](data/county_region_crosswalk_all_years.csv) | 3,251 |

The second file is the first plus 16 county codes that existed in earlier
years and have since been retired (see [Older data](#older-data)). If you are
unsure, use the all-years file for joining and the first file for anything
that counts or draws counties, so no place appears twice.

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
your_data |>
  left_join(select(crosswalk, geoid, region_id, region_name), by = c("county_fips" = "geoid")) |>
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
    left_on="county_fips", right_on="geoid", how="left",
)
by_region = merged.groupby(["region_id", "region_name"])["value"].sum()
```

### Excel or Google Sheets

Do not open the CSV by double-clicking it, because that drops the leading
zeros. Import it instead (Excel: Data > From Text/CSV, then set the `geoid`
column type to Text; Sheets: File > Import, and untick "Convert text to
numbers"). Then use `XLOOKUP` or `VLOOKUP` on the county code. If your own
county codes have already lost their zeros, rebuild them with
`=TEXT(A2, "00000")`.

### Check your join

After joining, look for rows with no region. There should be none for any
county-level Census data from 2000 on. If some are missing, the usual causes
are county codes stored as numbers, or state and county codes held in separate
columns that need to be combined (two digits for the state, three for the
county).

### Adding things up by region

Counts (people, households, dollars) can be summed across a region's counties.
Medians, averages and rates cannot: a region's median household income is not
the average of its counties' medians. Build those from counts instead, such as
total income divided by total households.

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
| `confidence` | For `method = image` only: the share of the county's colored map pixels that match its region, from 0.9 to 1. Blank for every other method. It is not a general quality score, so do not filter on it across methods. |
| `retired` | All-years file only. TRUE for a county code that no longer exists. |
| `last_year` | All-years file only. For a retired code, the last year it appears in Census data. |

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

- **The 97 manual decisions were made with AI assistance, and a person has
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

If you find a county that looks wrong against his map, the fix is one row in
`data-raw/manual_overrides.csv`.

## Older data

The crosswalk is built on 2024 county definitions. A few county codes have
changed since 2000, and the all-years file adds the 16 that were retired:

- **Connecticut (2022).** The Census Bureau replaced the state's eight
  counties with nine planning regions. The old Fairfield County is Empire and
  the other seven are New England.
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

Every county code in the 2000, 2010 and 2020 censuses and in every American
Community Survey 5-year file from 2005-2009 through 2020-2024 is in the
all-years file.

Two limits:

- **One real break, in Connecticut.** Old counties and planning regions do not
  line up exactly, so three towns change region when data switches from one to
  the other: Shelton moves from Empire to New England, and New Milford and
  Bridgewater move from New England to Empire. The net effect is about 12,000
  people leaving Empire, around 0.05 percent of its population.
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

For R users who want more than the CSV, `source("load.R")` from the project
folder loads a few functions (needs `dplyr`, `readr`, `sf`, `tigris`,
`tidycensus` and `ggplot2`; the Census functions need a free
[Census API key](https://api.census.gov/data/key_signup.html)).

```r
source("load.R")

read_crosswalk()                   # 2024 counties
read_crosswalk(all_years = TRUE)   # plus retired county codes

region_sf()       # one polygon per region, as an sf object
plot_regions()    # the map, in Silver's colors

# Population by region from the American Community Survey
get_region_acs("B01003_001")                 # 2020-2024 file
get_region_acs("B01003_001", year = 2012)    # 2008-2012 file

# Medians and rates are refused under the default summing. Pull county rows
# and build the figure from counts:
get_region_acs(c("B19025_001", "B11001_001"), summary = "none")
```

## Rebuilding it

Most people will never need this. The build reads the map images from the
article, which is subscriber content and is not included here.

1. Save the article as a PDF to `source/silver-18-regions.pdf`.
2. Extract its images (needs [poppler](https://poppler.freedesktop.org/)):

   ```bash
   pdfimages -png source/silver-18-regions.pdf source/img/m
   ```

3. Build:

   ```bash
   Rscript scripts/build_crosswalk.R --resample
   ```

To change one county, add a row to `data-raw/manual_overrides.csv` and run
`Rscript scripts/build_crosswalk.R` (without `--resample`, it reuses the
earlier read of the images and takes a few seconds).

How the build works, in the order the code runs:

| Step | File | What it does |
|---|---|---|
| 1 | `R/georef.R` | Lines each map image up with real county boundaries. |
| 2 | `R/sample_colors.R` | Reads the fill color inside every county and decides whether the read can be trusted. |
| 3 | `R/text_rules.R` | Applies the rules the article states outright (`data-raw/text_rules.csv`). |
| 4 | `R/neighbors.R` | Settles weak reads that are surrounded by a single region. |
| 5 | `R/assemble.R` | Applies manual decisions and assembles the crosswalk. |
| 6 | `R/retired.R` | Adds county codes from earlier years. |

`R/regions.R` holds the helpers above, `R/overlay.R` draws county lines over
the maps for checking by eye, and `R/project.R` holds shared basics.

Tests: `Rscript tests/testthat.R`. They check the crosswalk against the
article's stated rules, confirm the committed files match what the build
produces, and confirm every Census county code since 2000 joins. Some need the
map images and a Census API key.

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
