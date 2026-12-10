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

  logos <- c(ozcrime = "https://example.org/jimjam.png")
  fake_logo <- function(owner, repo) if (repo %in% names(logos)) logos[[repo]] else NA
  suppressMessages(ej$export_collection_json(db_path, out_dir, logo_finder = fake_logo))

  numbats <- jsonlite::fromJSON(file.path(out_dir, "numbats.json"))
  # Highest score first; unscored packages last
  expect_equal(numbats$package_name, c("cassowaryr", "ozcrime"))
  expect_equal(numbats$topics[[1]], "visualisation")
  # Logo only where one was found
  expect_equal(numbats$logo, c(NA, "https://example.org/jimjam.png"))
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
    suppressMessages(ej$export_collection_json(db_path, out_dir, collections = clash,
                                               logo_finder = function(...) NA)),
    "clashes"
  )
  expect_false(file.exists(file.path(out_dir, "tidyverse.json")))
})

test_that("collections can match packages by website", {
  pkgs <- data.frame(
    package_name = c("gert", "sodium", "ropensci-fan", "dplyr"),
    url = c("https://docs.ropensci.org/gert/, https://ropensci.r-universe.dev/gert",
            "https://docs.ropensci.org/sodium/ https://github.com/r-lib/sodium",
            "https://notdocs.ropensci.org.example.com/x",
            "https://dplyr.tidyverse.org"),
    repository = NA, bug_reports = NA,
    source_universe = c("r-lib", "r-lib", "cran-direct", "tidyverse")
  )
  members <- ej$collection_members(pkgs, ej$COLLECTIONS$ropensci)
  expect_equal(pkgs$package_name[members], c("gert", "sodium"))
})

test_that("a collection may replace a primary category, and skip logos", {
  db_path <- create_test_db()
  on.exit(cleanup_test_db(db_path))
  con <- dbConnect(RSQLite::SQLite(), db_path)
  dbWriteTable(con, "packages", collection_fixture())
  dbDisconnect(con)
  out_dir <- withr::local_tempdir()

  tidy <- list(tidyverse = list(universes = "tidyverse", github_orgs = "tidyverse",
                                replaces_category = TRUE, logos = FALSE))
  suppressMessages(ej$export_collection_json(
    db_path, out_dir, collections = tidy,
    logo_finder = function(...) stop("logos = FALSE shouldn't look up logos")))
  out <- jsonlite::fromJSON(file.path(out_dir, "tidyverse.json"))
  expect_equal(out$package_name, "dplyr")
  expect_null(out$logo)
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

test_that("the GitHub repo comes from a package's links, or else the org", {
  expect_equal(ej$github_repo_of(list(url = "https://github.com/numbats/chunktime", package_name = "chunktiming")),
               list(owner = "numbats", repo = "chunktime"))
  expect_equal(ej$github_repo_of(list(url = "https://numbats.github.io/woylier/", package_name = "woylier")),
               list(owner = "numbats", repo = "woylier"))
  expect_equal(ej$github_repo_of(list(url = NA, repository = "https://github.com/numbats/olympics.git",
                                      package_name = "olympics")),
               list(owner = "numbats", repo = "olympics"))
  expect_equal(ej$github_repo_of(list(url = "", package_name = "cassowaryr"), "numbats"),
               list(owner = "numbats", repo = "cassowaryr"))
  expect_null(ej$github_repo_of(list(url = "", package_name = "x")))
})

test_that("the logo is the image in the README title", {
  # Single or double quotes, inside a link, any file name
  expect_equal(ej$readme_logo(c("", '# ozcrime <img src="man/figures/jimjam.png" align="right" />')),
               "man/figures/jimjam.png")
  expect_equal(ej$readme_logo("# yowie <a href='x'><img src='man/figures/logo.png' height=\"138\" /></a>"),
               "man/figures/logo.png")
  expect_equal(ej$readme_logo("# pkg ![logo](man/figures/hex.png)"), "man/figures/hex.png")
  # Badges and plots further down aren't logos
  expect_true(is.na(ej$readme_logo(c("# pkg", "[![R-CMD-check](https://x/badge.svg)](y)",
                                      '<img src="man/figures/README-plot-1.png" />'))))
  expect_equal(ej$readme_logo(c("# pkg", '<p><img src="logo.svg" alt="pkg hex sticker"></p>')), "logo.svg")
})

test_that("badges in the README title are skipped", {
  expect_equal(ej$readme_logo(paste0(
    "# pkg [![CRAN](https://www.r-pkg.org/badges/version/pkg)](x) ",
    "[![R-CMD-check](https://github.com/o/pkg/workflows/R-CMD-check/badge.svg)](y) ",
    "<img src='man/figures/logo.png' align='right' />")), "man/figures/logo.png")
  expect_true(is.na(ej$readme_logo("# RCT2 [![Build](https://travis-ci.org/k/RCT2.svg?branch=master)](x)")))
  expect_true(is.na(ej$readme_logo(
    "# pkg ![](https://img.shields.io/badge/lifecycle-experimental-orange.svg)")))
  expect_true(all(ej$is_badge(c(
    "https://codecov.io/gh/o/pkg/graph/badge.svg?token=x",
    "https://o.r-universe.dev/badges/pkg",
    "https://bioconductor.org/shields/build/release/bioc/pkg.svg",
    "man/figures/lifecycle-stable.svg"))))
})

test_that("logos aren't mistaken for badges", {
  # Only the host and file name count, not words elsewhere in the path
  expect_false(any(ej$is_badge(c(
    "man/figures/logo.png",
    "https://github.com/o/badgecreatr/blob/main/man/figures/logo.png?raw=true",
    "https://raw.githubusercontent.com/r-lib/lifecycle/HEAD/man/figures/logo.png",
    "https://o.r-universe.dev/pkg/logo",
    "https://bioconductor.org/images/logo.png"))))
})

test_that("README images are tried in the order they appear", {
  expect_equal(ej$readme_logo("# pkg ![hex](man/figures/hex.png) <img src='photo.png'>"),
               "man/figures/hex.png")
  expect_equal(ej$readme_logo("# pkg <img src='a.png'> ![b](b.png)"), "a.png")
})

test_that("github_logo uses the README image, else logo.png", {
  readme <- function(lines) function(u) lines
  no_call <- function(...) stop("shouldn't be called")
  base <- "https://raw.githubusercontent.com/numbats/ozcrime/HEAD/"
  expect_equal(ej$github_logo("numbats", "ozcrime", readme("# ozcrime <img src='./man/figures/jimjam.png'>"),
                              exists = no_call),
               paste0(base, "man/figures/jimjam.png"))
  expect_equal(ej$github_logo("numbats", "ozcrime", readme("# ozcrime <img src='https://cdn.org/a.png'>"),
                              exists = no_call),
               "https://cdn.org/a.png")
  expect_equal(ej$github_logo("numbats", "ozcrime", readme(character(0)), exists = function(u) TRUE),
               paste0(base, "man/figures/logo.png"))
  expect_true(is.na(ej$github_logo("numbats", "ozcrime", readme("# ozcrime"), exists = function(u) FALSE)))
})

test_that("category counts match the number of packages in each file", {
  dir <- withr::local_tempdir()
  jsonlite::write_json(list(list(package_name = "a"), list(package_name = "b")),
                       file.path(dir, "numbats.json"), auto_unbox = TRUE)
  jsonlite::write_json(list(), file.path(dir, "empty.json"))
  writeLines("not json", file.path(dir, "broken.json"))
  out <- file.path(withr::local_tempdir(), "category-counts.json")

  suppressMessages(ej$export_category_counts(dir, out))

  counts <- jsonlite::fromJSON(out)
  expect_equal(counts, list(empty = 0L, numbats = 2L))
})

test_that("category_package_list adds package signals when given", {
  pkgs <- data.frame(
    id = c("a", "b"), package_name = c("pkgA", "pkgB"), title = "", description = "",
    version = "1.0", maintainer = "", url = "", exports = "[]", topics = "[]",
    score = 1, stars = 0, stringsAsFactors = FALSE
  )
  signals <- list(pkgA = list(published = "2026-01-02", downloads = 10L, revdeps = 3L))

  out <- ej$category_package_list(pkgs, signals)
  expect_equal(out[[1]]$published, "2026-01-02")
  expect_equal(out[[1]]$revdeps, 3L)
  # No signals known: no extra fields, not nulls
  expect_null(out[[2]]$published)
  expect_false("published" %in% names(ej$category_package_list(pkgs)[[1]]))
})
