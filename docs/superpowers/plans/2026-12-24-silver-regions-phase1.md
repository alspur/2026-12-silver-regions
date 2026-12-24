# Silver Regions Phase 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build an auditable county-to-region crosswalk for Nate Silver's 18 regions, plus helpers to pull ACS data and map by region.

**Architecture:** A one-time build script georeferences Silver's six group maps to 2024 county boundaries and samples fill colors per county. Text rules from the article override the image. Ambiguous counties go to a review file resolved by manual overrides. The committed CSV is the artifact; analysis helpers only read it.

**Tech Stack:** R, tidyverse, sf, tigris, tidycensus, magick, testthat. Base pipe `|>`, `<-`, double quotes.

**Spec:** `docs/superpowers/specs/2026-12-24-silver-regions-design.md`

## Global Constraints

- County vintage 2024 (`tigris::counties(year = 2024, cb = TRUE)`); ACS 5-year 2020-2024 (`year = 2024`).
- No county is ever split. Every county equivalent appears exactly once.
- Region ids 1 to 18, names, groups and capitals exactly as in the article's table (spec, "How it works").
- Every crosswalk row records `method`: `text_rule`, `image`, or `manual`.
- `source/` (the article PDF and extracted images) is git-ignored.
- Tidyverse style; no `%>%`; TRUE/FALSE.
- Commit messages explain why. No em dashes in any prose.
- Phase 2 (edfinr join) is out of scope for this plan.

## Review Focus

1. A county whose interior is mostly covered by a city label or star: expect it flagged for review, not classified from label pixels. (Task 3)
2. Tiny counties and independent cities (VA cities, NYC boroughs) with few or zero sampled pixels: expect a review flag, never NA in the final CSV. (Tasks 3, 5)
3. `get_region_acs()` given a median or rate variable with `summary = "sum"`: expect an error naming the variable. (Task 6)
4. Island territories in `get_region_acs()`: expect a message that GU, MP, AS, VI are absent from ACS, and no silent NA rows. (Task 6)
5. A manual override naming a GEOID that does not exist in the county frame: expect the build to stop with that GEOID in the error. (Task 5)

---

## File Structure

| File | Responsibility |
|---|---|
| `data-raw/regions.csv` | The 18 regions: id, name, group, capital, capital county GEOID, hex fill |
| `data-raw/text_rules.csv` | State defaults and county overrides from the article, each cited |
| `data-raw/manual_overrides.csv` | Alex's by-eye resolutions |
| `data-raw/review.csv` | Generated list of counties needing review |
| `R/georef.R` | Image loading and pixel-to-map georeferencing |
| `R/sample_colors.R` | Per-county color sampling and classification |
| `R/build_crosswalk.R` | Orchestrates the build; writes crosswalk and review file |
| `R/regions.R` | `read_crosswalk()`, `region_sf()`, `get_region_acs()`, `plot_regions()` |
| `data/county_region_crosswalk.csv` | The artifact |
| `tests/testthat/` | One test file per R file, plus `test-crosswalk.R` for known answers |

---

### Task 1: Scaffold and region table

**Files:**
- Create: `.gitignore`, `data-raw/regions.csv`, `tests/testthat.R`, `tests/testthat/test-regions-table.R`
- Create: `source/` (copy the PDF in; run `pdfimages -png` to `source/img/`)

**Interfaces:**
- Produces: `data-raw/regions.csv` with columns `region_id` (int), `region_name`, `group`, `capital`, `capital_geoid` (chr, 5 digits), `fill_hex`.

- [ ] **Step 1: Write the failing test** `test-regions-table.R`: 18 rows; `region_id` is `1:18`; names equal the article's table in order (Hawaii & Pacific Islands, Alaska, California, Pacific Northwest, Mountain West, Southwest, Texas, New England, Empire, Mid-Atlantic, Appalachia, South Florida & Puerto Rico, Gulf & Delta, Southeast, Rust Belt, Upper Midwest, Prairie, Crossroads); capitals equal Honolulu, Anchorage, Sacramento, Seattle, Denver, Phoenix, Austin, Boston, New York, Baltimore, Charleston, Miami, New Orleans, Atlanta, Detroit, Minneapolis, Kansas City, Louisville; six distinct groups; `fill_hex` unique and matching `^#[0-9A-F]{6}$`.
- [ ] **Step 2: Run** `Rscript -e 'testthat::test_dir("tests/testthat")'`. Expected: FAIL, file not found.
- [ ] **Step 3: Create the CSV.** `fill_hex` values are sampled from the legend swatches in the extracted group map PNGs, not guessed. `capital_geoid`: Honolulu 15003, Anchorage 02020, Sacramento 06067, King 53033, Denver 08031, Maricopa 04013, Travis 48453, Suffolk MA 25025, New York 36061, Baltimore city 24510, Kanawha 54039, Miami-Dade 12086, Orleans 22071, Fulton 13121, Wayne 26163, Hennepin 27053, Jackson MO 29095, Jefferson KY 21111. `.gitignore` covers `source/`, `.Rhistory`, `.DS_Store`, tigris cache.
- [ ] **Step 4: Run tests.** Expected: PASS.
- [ ] **Step 5: Commit.**

### Task 2: Georeference the maps

**Files:**
- Create: `R/georef.R`, `tests/testthat/test-georef.R`

**Interfaces:**
- Produces:
  - `load_county_frame() -> sf` (2024 counties, all states and territories, columns `geoid`, `county_name`, `state_abbr`, `state_fips`, geometry in EPSG:4326)
  - `fit_georef(img_path, counties) -> list(crs, affine, iou)` where `affine` maps projected x/y to pixel col/row
  - `project_to_pixels(sf_obj, georef) -> sf` with geometry in pixel coordinates

- [ ] **Step 1: Write the failing tests.** (a) `load_county_frame()` has unique `geoid`, includes `09` planning regions (9 rows for CT), and state FIPS 60, 66, 69, 72, 78. (b) For each of the four full-size group maps, `fit_georef()$iou >= 0.97` between the image land mask (non-background pixels above the inset divider) and the projected lower-48 outline. (c) Known points land on the right color: the Denver County centroid is Mountain West purple on the Group 2 map; the Fulton GA centroid is Southeast green on Group 4.
- [ ] **Step 2: Run.** Expected: FAIL, functions not defined.
- [ ] **Step 3: Implement.** The maps look like a standard Albers USA lower-48 view. Start from `ESRI:102003`; fit scale and translation by matching bounding boxes of the land mask and the projected lower-48 union, then refine scale x, scale y, shift x, shift y (and a rotation term if needed) with `optim()` maximizing IoU on a rasterized outline. If IoU stays below 0.97, try other Albers parameters (EPSG:5070, d3 `geoAlbersUsa` constants) before anything else. Write an overlay PNG (county lines drawn over the map) to `source/check/` for each map and look at it.
- [ ] **Step 4: Run tests.** Expected: PASS. Open the overlays and confirm state lines coincide in the Northeast and Florida, the two places a bad fit shows first.
- [ ] **Step 5: Commit.**

### Task 3: Sample and classify county colors

**Files:**
- Create: `R/sample_colors.R`, `tests/testthat/test-sample-colors.R`

**Interfaces:**
- Consumes: `project_to_pixels()`, `data-raw/regions.csv`
- Produces:
  - `sample_county_votes(img_path, counties_px, regions, erode_px = 2) -> tibble(geoid, region_id, n)` where `region_id` is NA for gray (not in this map's group) and pixels matching no palette color within tolerance are counted under `region_id = -1` ("other": borders, labels, stars)
  - `classify_county(votes) -> tibble(geoid, region_id, confidence, needs_review)` taking the stacked votes from all group maps

- [ ] **Step 1: Write the failing tests.** `sample_county_votes()` on the Group 1 map gives Los Angeles County (06037) California as the top vote with share above 0.9, and gives Cook IL (17031) only gray. `classify_county()` on synthetic votes: 100 pixels region 5 gives region 5, `needs_review = FALSE`; 55 region 15 and 45 region 18 gives `needs_review = TRUE`; zero colored pixels gives NA and `needs_review = TRUE`; 4 total pixels all one region gives `needs_review = TRUE`; 30 region 9 plus 70 "other" (label covering the county) gives `needs_review = TRUE`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement `sample_county_votes()`.** Shrink each county polygon inward by `erode_px` so border antialiasing is excluded; classify each interior pixel by nearest palette color in RGB with a distance tolerance; gray and white are their own classes.
- [ ] **Step 4: `classify_county()` decision rule is a TODO(human).** Scaffold the function with the vote tallies computed and leave the rule (how vote share, pixel count and "other" share combine into `region_id`, `confidence`, `needs_review`) for Alex.
- [ ] **Step 5: Run tests.** Expected: PASS.
- [ ] **Step 6: Commit.**

### Task 4: Text rules

**Files:**
- Create: `data-raw/text_rules.csv`, `R/text_rules.R`, `tests/testthat/test-text-rules.R`

**Interfaces:**
- Produces:
  - CSV columns: `scope` (`state` or `county`), `state_abbr`, `geoid` (NA for state scope), `region_id`, `strength` (`override` or `default`), `citation`
  - `apply_text_rules(image_result, counties, rules) -> tibble(geoid, region_id, method, confidence, needs_review, conflict)`

- [ ] **Step 1: Write the failing tests.** An `override` county rule beats a disagreeing image result, sets `method = "text_rule"`, and sets `conflict = TRUE`. A `default` state rule fills a county only when the image result is NA. A state-scope `override` (for example CA, WV, MN) assigns every county in the state. Territories and AK/HI (never sampled) come out non-NA.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Write the CSV and function.** State overrides: HI, GU, MP, AS to 1; AK 2; CA 3; WA 4; MT, WY, CO 5; AZ, NM 6; ME, NH, VT, MA, RI 8; DC, DE 10; WV 11; PR, VI 12; MN 16; IA 17. County overrides: Malheur OR 41045 to 5 (fn. 6); Clark NV 32003 to 6; El Paso TX 48141 and Hudspeth TX 48229 to 6; Union SD 46127 to 17 (fn. 16). State defaults (image decides, default fills gaps): OR 4, ID 5, NV 5, UT 5, TX 7, CT 8, OK 17, NE 17, KS 17, ND 16, SD 16, WI 16, LA 13, AR 13, MS 13, SC 14, GA 14, NJ per image only (no default). Each row carries a short citation (section or footnote). Any state added as an override beyond this list needs a sentence in the article supporting it.
- [ ] **Step 4: Run tests.** Expected: PASS.
- [ ] **Step 5: Commit.**

### Task 5: Assemble the crosswalk, review, known-answer tests

**Files:**
- Create: `R/build_crosswalk.R`, `data-raw/manual_overrides.csv`, `tests/testthat/test-crosswalk.R`
- Generated: `data-raw/review.csv`, `data/county_region_crosswalk.csv`, `source/check/review_*.png`

**Interfaces:**
- Consumes: everything above
- Produces: `data/county_region_crosswalk.csv` with `geoid`, `county_name`, `state_abbr`, `region_id`, `region_name`, `group`, `capital`, `method`, `confidence`

- [ ] **Step 1: Write the failing known-answer tests** (all from the spec's Testing section): every 2024 county equivalent exactly once, no NA region; 18 regions; Malheur 41045 is Mountain West; 32003, 48141, 48229 are Southwest; 46127 is Prairie; every `54xxx` is Appalachia; no `36xxx` is Appalachia; every `06xxx` is California; exactly seven `55xxx` counties are Rust Belt; 17031, 26163, 42003, 36029 are Rust Belt; 47037, 21111, 18097, 39049, 39061, 29510 are Crossroads; 12086 is region 12; 12033, 47157, 17003 are Gulf & Delta; each `capital_geoid` sits in its own region; each lower-48 region dissolves to a single polygon after dropping pieces under 1 percent of the region's area (islands); a manual override with an unknown GEOID makes the build stop with that GEOID in the message.
- [ ] **Step 2: Run.** Expected: FAIL, crosswalk missing.
- [ ] **Step 3: Implement `build_crosswalk.R`.** Order of precedence: manual override, text override, image, text default. Write `review.csv` (geoid, name, state, top two candidate regions with shares, reason) and one zoomed overlay PNG per state that has review rows. Validate override GEOIDs against the frame before applying.
- [ ] **Step 4: Run the build and triage.** Claude reads each zoomed overlay and proposes a resolution per review row with a one-line reason; rows Claude cannot call confidently are listed for Alex. Resolutions go in `manual_overrides.csv` with a `note` and `decided_by` column.
- [ ] **Step 5: Rebuild and run tests.** Expected: PASS. A failing known-answer test means a georeferencing or rule error: find the cause; do not patch the county with a manual override.
- [ ] **Step 6: Commit** the crosswalk, overrides and build script.

### Task 6: Analysis helpers

**Files:**
- Create: `R/regions.R`, `tests/testthat/test-regions.R`, `README.md`

**Interfaces:**
- Produces:
  - `read_crosswalk(path = "data/county_region_crosswalk.csv") -> tibble` (geoid as character)
  - `region_sf(include_territories = FALSE, shift = TRUE) -> sf` one row per region (`tigris::shift_geometry()` when `shift`)
  - `get_region_acs(variables, year = 2024, summary = c("sum", "none"), ...) -> tibble`; `"none"` returns county rows with region columns; `"sum"` returns `region_id`, `region_name`, `variable`, `estimate`, `moe`
  - `plot_regions(regions = region_sf()) -> ggplot`

- [ ] **Step 1: Write the failing tests.** `read_crosswalk()` keeps leading zeros. `region_sf()` returns 18 rows with valid geometries; with `include_territories = FALSE` the union of GEOIDs behind it excludes state FIPS 60, 66, 69, 72 and 78. `get_region_acs("B01003_001")` regional sums equal the sum of `get_acs("state")` for 50 states, DC and PR (skip if no API key). `get_region_acs("B19013_001", summary = "sum")` errors naming `B19013_001`. The call emits a message naming Guam, the Northern Mariana Islands, American Samoa and the U.S. Virgin Islands as not covered by ACS. `plot_regions()` returns a ggplot.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** Detect non-summable variables from `tidycensus::load_variables(year, "acs5")` concept/label text (median, mean, average, rate, ratio, percent, index, per capita, aggregate is allowed). MOE via `tidycensus::moe_sum(moe, estimate)`. `plot_regions()` uses `fill_hex` and stars at capital county centroids.
- [ ] **Step 4: Run tests.** Expected: PASS.
- [ ] **Step 5: Render `plot_regions()` to `output/regions_check.png`** and compare side by side with Silver's whole-map image. Differences go back to Task 5 Step 4.
- [ ] **Step 6: Write `README.md`** (what this is, how the crosswalk was built, vintage, the ACS territory caveat, a usage example) and commit.
