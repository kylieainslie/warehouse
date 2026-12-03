# Tests for export_pkgmatch.R

fixture_packages <- list(
  list(package_name = "readxl", title = "Read Excel Files",
       description = "Import excel files into R. Supports xls and xlsx.",
       topics = list(list("excel", "data-import"))),
  list(package_name = "EpiEstim", title = "Estimate Time Varying Reproduction Numbers",
       description = "Estimate the reproduction number of epidemics from incidence data.",
       topics = list()),
  list(package_name = "hhdynamics", title = "Household Transmission Dynamics",
       description = "", topics = list(list("household", "transmission")))
)

test_that("index text combines title, description and topics, with hyphens split", {
  txt <- pkgmatch_index_text(fixture_packages)
  expect_named(txt, c("full", "descs_only"))
  expect_named(txt$full, c("readxl", "EpiEstim", "hhdynamics"))
  expect_match(txt$full$readxl, "Read Excel Files")
  expect_match(txt$full$readxl, "data import", fixed = TRUE)
  expect_equal(txt$descs_only$EpiEstim, fixture_packages[[2]]$description)
  # No description: falls back to the title
  expect_equal(txt$descs_only$hhdynamics, "Household Transmission Dynamics")
})

test_that("exported index has pkgmatch's structure and works with pkgmatch", {
  skip_if_not_installed("pkgmatch")
  search_path <- withr::local_tempfile(fileext = ".json")
  out_dir <- withr::local_tempdir()
  jsonlite::write_json(
    list(packages = fixture_packages, metadata = list(generated_at = "2026-12-01T00:00:00Z")),
    search_path, auto_unbox = TRUE
  )

  paths <- suppressMessages(
    export_pkgmatch_index(search_path, out_dir, check_query = "excel files")
  )
  index <- readRDS(paths[["index"]])
  expect_named(index, c("full", "descs_only"))
  expect_named(index$full, c("idfs", "token_lists"))
  expect_setequal(names(index$full$token_lists), c("readxl", "EpiEstim", "hhdynamics"))

  res <- pkgmatch::pkgmatch_similar_pkgs("household transmission", idfs = index)
  expect_equal(res$package[1], "hhdynamics")

  meta <- jsonlite::fromJSON(paths[["meta"]])
  expect_equal(meta$schema_version, 1)
  expect_equal(meta$n_packages, 3)
  expect_equal(meta$md5, unname(tools::md5sum(paths[["index"]])))
  expect_equal(meta$data_generated_at, "2026-12-01T00:00:00Z")
})
