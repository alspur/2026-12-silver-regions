# Load every function in this project. Run from the project root:
#   source("load.R")
#
# Most people only need the data files in data/ (see README). This is for
# using the R helpers or rebuilding the crosswalk.
for (file in sort(list.files("R", pattern = "\\.R$", full.names = TRUE))) source(file)
rm(file)
