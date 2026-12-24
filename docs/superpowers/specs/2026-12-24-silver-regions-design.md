# Silver's 18 regions in R: design

Date: 2026-12-24
Source: Nate Silver, "The 18 regions of the United States," Silver Bulletin, 2026-12-23
(https://www.natesilver.net/p/the-18-regions-of-the-united-states). A PDF copy lives in `source/`.

## Intent

Reproduce Silver's county-based 18-region map as data, so any county-level
(and later district-level) dataset can be summarized and mapped by region.
Silver publishes no county list, so the crosswalk is our reconstruction of
his map. It must be auditable: every county records how it was assigned.

## Goals

- A county-to-region crosswalk CSV covering all 50 states, DC, Puerto Rico,
  and the four island territories.
- Helpers to pull ACS data by region and to get dissolved region polygons.
- A check map to compare by eye against Silver's.
- Phase 2: a function joining edfinr school districts to regions.

## Non-goals

- Not an R package (scripts project; can be promoted later).
- No county splitting, matching Silver's own rule.
- No attempt to improve on or second-guess his lines.

## Anti-goals

- A crosswalk whose border-county errors are silent. Ambiguous counties must
  be flagged, not guessed quietly.
- ACS summaries that silently drop or silently include territories.

## Approaches considered

1. **Hybrid (chosen by Alex).** Text rules are authoritative where the article
   states one. Everything else comes from sampling fill colors on his maps.
   Reproducible, auditable, and faithful to his actual lines.
2. Hand-code border counties from the map. Simpler, but errors are silent.
3. Proxy with official definitions (ARC counties, CBSAs). Reproducible, but
   he departs from those on purpose, so it would not be his map.

## How it works

### Crosswalk build (`R/build_crosswalk.R`, run once, output committed)

1. **County frame.** `tigris::counties(year = 2024, cb = TRUE)`: 2024 county
   equivalents, including Connecticut's nine planning regions and all
   territories. Matches ACS 5-year 2020-2024, which the API serves today.
2. **Image pass.** Extract the six group maps from the PDF (1408 px, flat
   fills, other regions gray). Georeference each to the county frame with an
   affine fit on control points taken from the lower-48 outline, then sample
   pixels inside each county and classify by nearest legend color. Each
   county gets a region and a confidence score (share of sampled pixels that
   agree). Insets (AK, HI, territories) are not sampled.
3. **Text rules.** Encoded in `data-raw/text_rules.csv` (state defaults plus
   county overrides, each with a quote or footnote reference). These override
   the image pass. Disagreements between text and image are reported, since
   they signal either a georeferencing problem or a misread rule.
4. **Review.** Counties with low confidence, no color hit, or a text/image
   disagreement go to `data-raw/review.csv`. Alex resolves them by eye;
   resolutions live in `data-raw/manual_overrides.csv`.
5. **Output.** `data/county_region_crosswalk.csv`: `geoid`, `county_name`,
   `state_abbr`, `region_id` (1 to 18), `region_name`, `group`, `capital`,
   `method` (`text_rule`, `image`, `manual`), `confidence`.

### Text rules taken from the article

- Whole units: HI + GU, MP, AS (region 1); AK (2); CA (3); PR + VI (12).
- Pacific Northwest: WA; OR except Malheur (fn. 6); Idaho Panhandle.
- Mountain West: MT, WY, CO, ID remainder, Malheur OR, NV except Clark, UT
  except "a few" southern counties, Mountain-time counties of ND, SD, NE, KS.
- Southwest: AZ, NM, Clark NV, El Paso and Hudspeth TX, southern UT counties.
- Texas: remainder of TX.
- New England: six states minus the CT portion of the NY-Newark CSA.
- Upper Midwest: MN; Central-time ND and SD except Union SD (Prairie, fn. 16);
  WI except seven southeastern counties; MI Upper Peninsula.
- Appalachia: all of WV. Nothing in NY.
- Prairie: IA; OK (per map); most of NE and KS; northwest MO.

Where a rule names a set without listing it ("a few" UT counties, the seven
WI counties, the time-zone lines, CT), the image decides and the text rule is
used as a cross-check on count and location.

### Analysis helpers (`R/regions.R`)

- `read_crosswalk()`: typed read of the CSV.
- `region_sf()`: dissolved region polygons (`sf`), territories optional.
- `get_region_acs(variables, year = 2024, summary = c("sum", "none"))`:
  county ACS pull via tidycensus joined to regions. Sums count variables
  only and combines MOEs with `tidycensus::moe_sum()`. Medians and rates are
  refused under `"sum"`; callers build ratios from summed numerators and
  denominators. Island territories are absent from ACS and the function says
  so in a message.
- `plot_regions()`: check map in Silver's palette with capitals.

### Phase 2: edfinr join

`add_silver_region(districts)`: join by the district's county code. Districts
spanning a region line get the region of their primary county (the NCES
county assignment), with a flag column. Design details settled when Phase 1
is done.

## Testing (testthat)

- Every 2024 county equivalent appears exactly once; no NA regions.
- Exactly 18 regions; names and capitals match the article's table.
- Known answers from the text: Malheur OR is Mountain West; Clark NV, El Paso
  TX and Hudspeth TX are Southwest; Union SD is Prairie; all WV is
  Appalachia; no NY county is Appalachia; all CA is California; exactly seven
  WI counties are Rust Belt; Cook IL, Wayne MI, Allegheny PA, Erie NY are
  Rust Belt; Davidson TN, Jefferson KY, Marion IN, Franklin OH, Hamilton OH,
  St. Louis city are Crossroads; Miami-Dade is South Florida & Puerto Rico;
  Escambia FL, Shelby TN, Alexander IL are Gulf & Delta.
- Each capital city's county falls in its own region.
- Each region in the lower 48 is one contiguous piece (islands aside).
- `get_region_acs()` regional population sums equal the national ACS total
  for states + DC + PR.

## Calls made by Claude (correct any of these)

- 2024 county vintage and ACS 5-year 2020-2024.
- Connecticut and Idaho County, ID follow the map color.
- Scripts project, not a package; crosswalk CSV committed as the artifact.
- `magick` gets installed for image reading (not currently installed).
- The PDF is copied into `source/` and kept out of git, since it is
  subscriber content.

## Left to the builder

Control-point selection, color-distance threshold, confidence cutoff for the
review list, and file layout within the structure above.
