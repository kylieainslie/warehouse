# export_pkgmatch.R
# Build a pkgmatch BM25 index of the Warehouse package data, so that
# pkgmatch (and the rwarehouse R package) can search all Warehouse packages,
# not only the CRAN / rOpenSci / Bioconductor corpora that pkgmatch ships.
#
# The output has the same structure as pkgmatch's own corpora:
#   list(full       = list(idfs = <data.frame token, idf>, token_lists = <named list>),
#        descs_only = list(idfs = ..., token_lists = ...))
# and can be passed straight to the public pkgmatch API:
#   pkgmatch::pkgmatch_similar_pkgs("read excel files", idfs = index)
#
# Building the index uses two internal pkgmatch functions (bm25_idf and
# bm25_tokens_list), so the pkgmatch version is recorded in the metadata file
# and the index is checked against the public API before it is written.

library(jsonlite)

PKGMATCH_INDEX_SCHEMA <- 1L
PKGMATCH_SEARCH_PATH <- file.path(getwd(), "data", "packages-search.json")
PKGMATCH_OUT_DIR <- file.path(getwd(), "data", "pkgmatch")
PKGMATCH_INDEX_FILE <- "warehouse-bm25.Rds"
PKGMATCH_META_FILE <- "warehouse-bm25.json"

#' Text used for the "full" and "descs_only" parts of the index.
#' @param packages List of package records from packages-search.json
#' @return List with character vectors `full` and `descs_only`, named by package
pkgmatch_index_text <- function(packages) {
  field <- function(p, name) {
    value <- p[[name]]
    if (is.null(value) || length(value) == 0) "" else paste(unlist(value), collapse = " ")
  }
  pkg_names <- vapply(packages, field, character(1), name = "package_name")
  title <- vapply(packages, field, character(1), name = "title")
  description <- vapply(packages, field, character(1), name = "description")
  topics <- vapply(packages, field, character(1), name = "topics")
  # Hyphenated topics ("data-manipulation") would otherwise be one token
  topics <- gsub("-", " ", topics, fixed = TRUE)

  full <- trimws(paste(title, description, topics))
  descs_only <- trimws(ifelse(nzchar(trimws(description)), description, title))

  list(
    full = stats::setNames(as.list(full), pkg_names),
    descs_only = stats::setNames(as.list(descs_only), pkg_names)
  )
}

#' Build one part of the index (token frequencies and inverse document frequencies).
#' @param txt Named list of single strings, one per package
pkgmatch_index_part <- function(txt) {
  bm25_idf <- utils::getFromNamespace("bm25_idf", "pkgmatch")
  bm25_tokens_list <- utils::getFromNamespace("bm25_tokens_list", "pkgmatch")
  list(
    idfs = as.data.frame(bm25_idf(txt)),
    token_lists = bm25_tokens_list(txt)
  )
}

#' Build the pkgmatch index for the Warehouse packages and write it to disk.
#' @param search_path Path to packages-search.json
#' @param out_dir Directory for the index (.Rds) and metadata (.json)
#' @param check_query Query used to confirm the index works with pkgmatch
#' @return Invisibly, the paths written
export_pkgmatch_index <- function(search_path = PKGMATCH_SEARCH_PATH,
                                  out_dir = PKGMATCH_OUT_DIR,
                                  check_query = "read excel files") {
  if (!requireNamespace("pkgmatch", quietly = TRUE)) {
    stop("The pkgmatch package is needed to build the pkgmatch index")
  }

  data <- fromJSON(search_path, simplifyVector = FALSE)
  packages <- data$packages
  if (length(packages) == 0) stop("No packages found in ", search_path)
  message(sprintf("Building pkgmatch index for %d packages...", length(packages)))

  txt <- pkgmatch_index_text(packages)
  started <- Sys.time()
  index <- list(
    full = pkgmatch_index_part(txt$full),
    descs_only = pkgmatch_index_part(txt$descs_only)
  )
  message(sprintf("  built in %.0f s", as.numeric(difftime(Sys.time(), started, units = "secs"))))

  # Check the index has pkgmatch's structure and works through its public API
  utils::getFromNamespace("assert_idfs", "pkgmatch")(index)
  check <- pkgmatch::pkgmatch_similar_pkgs(check_query, idfs = index)
  if (nrow(check) == 0) stop("pkgmatch returned no results from the new index")
  message(sprintf("  check query '%s' -> %s", check_query, paste(utils::head(check$package, 3), collapse = ", ")))

  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  index_path <- file.path(out_dir, PKGMATCH_INDEX_FILE)
  meta_path <- file.path(out_dir, PKGMATCH_META_FILE)
  saveRDS(index, index_path, compress = "xz")

  meta <- list(
    schema_version = PKGMATCH_INDEX_SCHEMA,
    file = PKGMATCH_INDEX_FILE,
    md5 = unname(tools::md5sum(index_path)),
    size_bytes = file.size(index_path),
    n_packages = length(packages),
    pkgmatch_version = as.character(utils::packageVersion("pkgmatch")),
    data_generated_at = data$metadata$generated_at %||% NA_character_,
    built_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  )
  write_json(meta, meta_path, auto_unbox = TRUE, pretty = TRUE)

  message(sprintf("  wrote %s (%.1f MB) and %s",
                  index_path, file.size(index_path) / 1e6, basename(meta_path)))
  invisible(c(index = index_path, meta = meta_path))
}

`%||%` <- function(x, y) if (is.null(x) || length(x) == 0) y else x

# Run if called directly
if (sys.nframe() == 0) {
  export_pkgmatch_index()
}
