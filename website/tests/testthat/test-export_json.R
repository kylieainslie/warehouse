# test-export_json.R
# Tests for curated collections in export_json.R

library(DBI)
library(RSQLite)

# export_json.R defines its own %||%, so load it into its own environment
# rather than over the one the other pipeline files use
ej <- new.env()
suppressMessages(sys.source(file.path(WEBSITE_DIR, "R", "export_json.R"), envir = ej))

collection_fixture <- function() {
  data.frame(
    id = paste0("id-", 1:6),
    package_name = c("ozcrime", "cassowaryr", "epiparameter", "cfr", "numbatsfan", "dplyr"),
    title = c("Crime", "Scagnostics", "Parameters", "CFR", "Not numbats", "Grammar"),
    description = "",
    version = "1.0.0",
    maintainer = "",
    url = c("https://github.com/numbats/ozcrime", "https://numbats.github.io/cassowaryr/",
            "", NA, "https://github.com/numbatsfan/numbatsfan", "https://dplyr.tidyverse.org"),
    repository = c(NA, "https://github.com/numbats/cassowaryr", NA, NA, NA, NA),
    bug_reports = c(NA, NA, NA, "https://github.com/epiverse-trace/cfr/issues", NA, NA),
    source_universe = c("github:numbats", "cran-direct", "epiverse-trace", "cran-direct",
                        "github:numbatsfan", "tidyverse"),
    primary_category = c("github", "general", "epidemiology", "general", "github", "tidyverse"),
    exports = "[]",
    topics = '["visualisation"]',
    score = c(NA, 8.4, 9, 7, NA, 10),
    stars = 0,
    stringsAsFactors = FALSE
  )
}

test_that("collection members are found by universe or GitHub org link", {
  pkgs <- collection_fixture()
  numbats <- pkgs$package_name[ej$collection_members(pkgs, ej$COLLECTIONS$numbats)]
  epiverse <- pkgs$package_name[ej$collection_members(pkgs, ej$COLLECTIONS[["epiverse-trace"]])]

  # cassowaryr was scraped from CRAN but its repository is in the numbats org;
  # numbatsfan's org name only starts with "numbats"
  expect_setequal(numbats, c("ozcrime", "cassowaryr"))
  # cfr is found from its bug-report link
  expect_setequal(epiverse, c("epiparameter", "cfr"))
})

test_that("collection files are written whatever the packages' categories", {
  db_path <- create_test_db()
  on.exit(cleanup_test_db(db_path))
  con <- dbConnect(RSQLite::SQLite(), db_path)
  dbWriteTable(con, "packages", collection_fixture())
  dbDisconnect(con)
  out_dir <- withr::local_tempdir()

  suppressMessages(ej$export_collection_json(db_path, out_dir))

  numbats <- jsonlite::fromJSON(file.path(out_dir, "numbats.json"))
  # Highest score first; unscored packages last
  expect_equal(numbats$package_name, c("cassowaryr", "ozcrime"))
  expect_equal(numbats$topics[[1]], "visualisation")
  expect_true(file.exists(file.path(out_dir, "epiverse-trace.json")))
})

test_that("a collection named like a primary category is skipped", {
  db_path <- create_test_db()
  on.exit(cleanup_test_db(db_path))
  con <- dbConnect(RSQLite::SQLite(), db_path)
  dbWriteTable(con, "packages", collection_fixture())
  dbDisconnect(con)
  out_dir <- withr::local_tempdir()

  clash <- list(tidyverse = list(universes = "tidyverse", github_orgs = "tidyverse"))
  expect_warning(
    suppressMessages(ej$export_collection_json(db_path, out_dir, collections = clash)),
    "clashes"
  )
  expect_false(file.exists(file.path(out_dir, "tidyverse.json")))
})

test_that("every collection has a page and a browse entry", {
  meta <- jsonlite::fromJSON(file.path(WEBSITE_DIR, "data", "categories-meta.json"),
                             simplifyVector = FALSE)
  curated <- Filter(function(s) s$id == "curated-collections", meta$sections)[[1]]
  curated_ids <- vapply(curated$categories, function(c) c$id, character(1))

  for (id in names(ej$COLLECTIONS)) {
    expect_true(file.exists(file.path(WEBSITE_DIR, "categories", paste0(id, ".qmd"))), label = id)
    expect_true(id %in% curated_ids, label = id)
  }
})
