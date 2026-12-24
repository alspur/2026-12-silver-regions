# Map of the Connecticut towns whose region changes when Census data moves
# from the eight old counties to the nine planning regions (2022).
# Run from the project root: Rscript R/ct_shift_map.R
# Writes output/ct_region_shift.png.

suppressPackageStartupMessages({
  library(dplyr)
  library(sf)
  library(ggplot2)
})
for (f in setdiff(list.files("R", pattern = "\\.R$", full.names = TRUE), c("R/build_crosswalk.R", "R/ct_shift_map.R"))) source(f)
options(tigris_use_cache = TRUE)

# Town codes (COUSUBFP) are stable across the switch; only the county part of
# each town's GEOID changed, which is what lets the two vintages be joined.
towns_old <- tigris::county_subdivisions("CT", year = 2021, cb = TRUE, progress_bar = FALSE) |>
  st_drop_geometry() |>
  transmute(cousub = COUSUBFP, old_geoid = paste0("09", COUNTYFP))
towns_new <- tigris::county_subdivisions("CT", year = 2024, cb = TRUE, progress_bar = FALSE) |>
  transmute(cousub = COUSUBFP, town = NAME, new_geoid = paste0("09", COUNTYFP))
crosswalk <- read_crosswalk(all_years = TRUE) |> select(geoid, region_name)

status_levels <- c("Stayed Empire", "Stayed New England", "New England to Empire", "Empire to New England")
towns <- towns_new |>
  inner_join(towns_old, by = "cousub") |>
  left_join(rename(crosswalk, old_region = region_name), by = c("old_geoid" = "geoid")) |>
  left_join(rename(crosswalk, new_region = region_name), by = c("new_geoid" = "geoid")) |>
  mutate(
    status = case_when(
      old_region == new_region ~ paste("Stayed", new_region),
      .default = paste(old_region, "to", new_region)
    ),
    status = factor(status, levels = status_levels),
    shifted = old_region != new_region
  ) |>
  st_transform(26956) # NAD83 / Connecticut state plane
stopifnot(nrow(towns) == 169, !anyNA(towns$status))

old_counties <- towns |> summarise(geometry = st_union(geometry), .by = old_geoid)
planning_regions <- towns |> summarise(geometry = st_union(geometry), .by = new_geoid)

# Frame: every town that is Empire in either vintage, plus a margin.
focus <- st_bbox(st_buffer(st_union(towns[towns$old_region == "Empire" | towns$new_region == "Empire", ]), 9000))
in_view <- towns[lengths(st_intersects(towns, st_as_sfc(focus))) > 0, ]
label_pts <- in_view |>
  mutate(geometry = st_point_on_surface(geometry)) |>
  suppressWarnings()

fills <- c(
  "Stayed Empire" = "#E8A33D", "Stayed New England" = "#5BB98B",
  "New England to Empire" = "#C2185B", "Empire to New England" = "#1D5FA8"
)

map <- ggplot() +
  geom_sf(data = towns, aes(fill = status), color = "white", linewidth = 0.5) +
  geom_sf(data = planning_regions, fill = NA, color = "#1A1A1A", linewidth = 0.9) +
  geom_sf(data = old_counties, fill = NA, color = "#1A1A1A", linewidth = 0.7, linetype = "22") +
  geom_sf_text(data = label_pts[!label_pts$shifted, ], aes(label = town), size = 2.6, color = "#333333") +
  geom_sf_label(
    data = label_pts[label_pts$shifted, ], aes(label = town),
    size = 3.6, fontface = "bold", color = "#1A1A1A", fill = "white",
    linewidth = 0, label.padding = unit(0.18, "lines")
  ) +
  scale_fill_manual(values = fills, name = NULL, drop = FALSE) +
  coord_sf(xlim = focus[c("xmin", "xmax")], ylim = focus[c("ymin", "ymax")], expand = FALSE, datum = NA) +
  labs(
    title = "Three Connecticut towns change region when the data switches geography",
    subtitle = paste(
      "Region of each town under the old counties (data through 2021) and the planning regions (2022 on).",
      "Solid lines: planning regions. Dashed lines: old counties.",
      sep = "\n"
    ),
    caption = paste(
      "Regions: reconstruction of Nate Silver's 18 regions (Silver Bulletin, Dec. 23, 2026). Old Fairfield County is assigned to Empire.",
      "Boundaries: Census Bureau cartographic boundary files, county subdivisions, 2021 and 2024 vintages.",
      sep = "\n"
    )
  ) +
  theme_void(base_size = 11) +
  theme(
    legend.position = "top", legend.justification = "left", legend.text = element_text(size = 10),
    plot.title = element_text(face = "bold", size = 14, margin = margin(b = 4)),
    plot.subtitle = element_text(size = 10, color = "#333333", margin = margin(b = 6)),
    plot.caption = element_text(size = 8, color = "#555555", hjust = 0, margin = margin(t = 8)),
    plot.margin = margin(12, 12, 10, 12), plot.background = element_rect(fill = "white", color = NA)
  )

dir.create("output", showWarnings = FALSE)
aspect <- unname((focus["ymax"] - focus["ymin"]) / (focus["xmax"] - focus["xmin"]))
ggsave("output/ct_region_shift.png", map, width = 9, height = 9 * aspect + 0.2, dpi = 200)
message("Wrote output/ct_region_shift.png")
