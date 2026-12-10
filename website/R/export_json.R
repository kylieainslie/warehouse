# export_json.R
# Export package data to JSON for client-side search

library(DBI)
library(RSQLite)
library(jsonlite)
library(dplyr)

# Default paths (relative to working directory)
DB_PATH        <- file.path(getwd(), "data", "warehouse.sqlite")
JSON_PATH      <- file.path(getwd(), "data", "packages.json")
AUTO_TAGS_PATH <- file.path(getwd(), "data", "auto-tags.json")
SIGNALS_PATH   <- file.path(getwd(), "data", "signals.json")

#' Load auto-generated tags from auto-tags.json
#' Returns a named list: package_name -> character vector of tags
load_auto_tags <- function(path = AUTO_TAGS_PATH) {
  if (!file.exists(path)) return(list())
  tryCatch(as.list(fromJSON(path)), error = function(e) list())
}

#' Load maintenance/usage signals from signals.json (written by fetch_signals.R)
#' Returns a named list: package_name -> list(cran_version, published, downloads, revdeps)
load_signals <- function(path = SIGNALS_PATH) {
  if (!file.exists(path)) return(list())
  signals <- tryCatch(fromJSON(path, simplifyVector = FALSE)$packages,
                      error = function(e) NULL)
  if (is.null(signals)) list() else signals
}

#' Append a package's signals (last release, downloads, reverse deps) to its
#' exported entry. Fields are omitted when unknown rather than written as null.
add_signals <- function(entry, signals) {
  sig <- signals[[entry$package_name]]
  if (is.null(sig)) return(entry)
  c(entry, sig[intersect(c("cran_version", "published", "downloads", "revdeps"), names(sig))])
}

#' Export packages to JSON for client-side search index
#' @param db_path Path to the SQLite database file
#' @param json_path Path for the output JSON file
export_search_index <- function(db_path = DB_PATH, json_path = JSON_PATH) {
  con <- dbConnect(RSQLite::SQLite(), db_path)
  on.exit(dbDisconnect(con))

  message("Exporting packages to JSON...")
  auto_tags <- load_auto_tags()
  signals   <- load_signals()

  # Get all packages
  packages <- dbGetQuery(con, "
    SELECT
      id,
      package_name,
      title,
      description,
      version,
      maintainer,
      author,
      url,
      bug_reports,
      repository,
      exports,
      topics,
      score,
      stars,
      primary_category,
      source_universe
    FROM packages
    ORDER BY score DESC
  ")

  # Parse JSON fields and create searchable text
  packages_list <- lapply(seq_len(nrow(packages)), function(i) {
    row <- packages[i, ]

    # Parse JSON strings back to arrays
    exports <- tryCatch(fromJSON(row$exports), error = function(e) character(0))
    topics  <- tryCatch(fromJSON(row$topics),  error = function(e) character(0))

    # Flatten nested arrays (GitHub topics are stored as [["tag"]] not ["tag"])
    if (!is.character(exports)) exports <- tryCatch(unlist(exports), error = function(e) character(0))
    if (!is.character(topics))  topics  <- tryCatch(unlist(topics),  error = function(e) character(0))

    # Merge auto-generated tags
    pkg_auto_tags <- auto_tags[[row$package_name]]
    if (length(pkg_auto_tags) > 0) {
      topics <- unique(c(topics, unlist(pkg_auto_tags)))
    }

    # Create searchable text combining all relevant fields
    search_parts <- c(
      row$package_name,
      row$title,
      row$description,
      paste(exports, collapse = " "),
      paste(topics, collapse = " ")
    )
    search_text <- paste(search_parts[!is.na(search_parts)], collapse = " ")

    list(
      id = row$id,
      package_name = row$package_name,
      title = row$title %||% "",
      description = row$description %||% "",
      version = row$version %||% "",
      maintainer = row$maintainer %||% "",
      author = row$author %||% "",
      url = row$url %||% "",
      bug_reports = row$bug_reports %||% "",
      repository = row$repository %||% "",
      exports = exports,
      topics = topics,
      score = row$score,
      stars = row$stars %||% 0,
      primary_category = row$primary_category %||% "",
      source_universe = row$source_universe %||% "",
      search_text = search_text
    ) |> add_signals(signals)
  })

  # Create the search index structure
  search_index <- list(
    packages = packages_list,
    metadata = list(
      generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ"),
      total_packages = length(packages_list),
      version = "1.0"
    )
  )

  # Ensure output directory exists
  dir.create(dirname(json_path), showWarnings = FALSE, recursive = TRUE)

  # Write JSON
  write_json(search_index, json_path, pretty = TRUE, auto_unbox = TRUE)

  message(sprintf("Exported %d packages to %s", length(packages_list), json_path))
  message(sprintf("File size: %.1f KB", file.size(json_path) / 1024))

  invisible(json_path)
}

#' Export category-specific JSON files
#' @param db_path Path to the SQLite database file
#' @param output_dir Directory for category JSON files
export_category_json <- function(db_path = DB_PATH,
                                 output_dir = file.path(getwd(), "data", "categories")) {
  con <- dbConnect(RSQLite::SQLite(), db_path)
  on.exit(dbDisconnect(con))

  # Get unique categories
  categories <- dbGetQuery(con, "
    SELECT DISTINCT primary_category
    FROM packages
    WHERE primary_category IS NOT NULL
  ")

  dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)
  signals <- load_signals()

  for (cat in categories$primary_category) {
    packages <- dbGetQuery(con, "
      SELECT
        id, package_name, title, description, version,
        maintainer, url, exports, topics, score, stars
      FROM packages
      WHERE primary_category = ?
      ORDER BY score DESC
    ", params = list(cat))

    packages_list <- category_package_list(packages, signals)

    json_path <- file.path(output_dir, sprintf("%s.json", cat))
    write_json(packages_list, json_path, pretty = TRUE, auto_unbox = TRUE)
    message(sprintf("Exported %d packages for category: %s", length(packages_list), cat))
  }

  invisible(output_dir)
}

#' Turn rows of the packages table into the list written to a category file
#' @param packages Data frame of packages (one row per package)
#' @param signals Package signals from load_signals(), added to each entry
category_package_list <- function(packages, signals = list()) {
  lapply(seq_len(nrow(packages)), function(i) {
    row <- packages[i, ]

    # Parse JSON fields
    exports <- tryCatch(fromJSON(row$exports), error = function(e) character(0))
    topics <- tryCatch(fromJSON(row$topics), error = function(e) character(0))

    list(
      id = row$id,
      package_name = row$package_name,
      title = row$title %||% "",
      description = row$description %||% "",
      version = row$version %||% "",
      maintainer = row$maintainer %||% "",
      url = row$url %||% "",
      exports = if (is.character(exports)) exports else character(0),
      topics = if (is.character(topics)) topics else character(0),
      score = row$score,
      stars = row$stars %||% 0
    ) |> add_signals(signals)
  })
}

# Curated collections defined by who makes the packages (a GitHub org /
# R-universe), whatever their primary category. A package belongs to a
# collection if it was scraped from one of `universes`, or its URL, repository
# or bug-report link is on one of the `github_orgs` or `sites`. The link check
# also finds the org's packages that were scraped from CRAN (e.g. numbats'
# cassowaryr), and `sites` finds packages kept in another org (e.g. gert is
# in r-lib but documented on docs.ropensci.org).
# Each id needs a matching categories/<id>.qmd page and an entry in
# data/categories-meta.json. An id that is also a primary category (from
# PRIORITY_UNIVERSES) is only written if `replaces_category = TRUE`.
COLLECTIONS <- list(
  "epiverse-trace" = list(
    universes = c("epiverse-trace"),
    github_orgs = c("epiverse-trace")
  ),
  numbats = list(
    universes = c("numbats", "github:numbats"),
    github_orgs = c("numbats")
  ),
  ropensci = list(
    universes = c("ropensci", "ropensci-review-tools"),
    github_orgs = c("ropensci", "ropensci-review-tools"),
    sites = c("docs.ropensci.org", "ropensci.r-universe.dev"),
    replaces_category = TRUE,
    logos = FALSE  # ~380 packages; the page uses R-universe logos
  )
)

#' Which packages belong to a collection
#' @param packages Data frame with source_universe, url, repository and
#'   bug_reports columns
#' @param collection One entry of COLLECTIONS
#' @return Logical vector, one per package
collection_members <- function(packages, collection) {
  from_universe <- !is.na(packages$source_universe) &
    packages$source_universe %in% collection$universes

  links <- paste(packages$url, packages$repository, packages$bug_reports)
  org_pattern <- sprintf("github\\.com/(%s)(/|\\s|$)",
                         paste(collection$github_orgs, collapse = "|"))
  on_org <- grepl(org_pattern, links, ignore.case = TRUE)

  on_site <- rep(FALSE, nrow(packages))
  if (length(collection$sites)) {
    site_pattern <- sprintf("(^|[/.\\s])(%s)(/|\\s|,|$)",
                            gsub(".", "\\.", paste(collection$sites, collapse = "|"), fixed = TRUE))
    on_site <- grepl(site_pattern, links, ignore.case = TRUE)
  }

  from_universe | on_org | on_site
}

#' GitHub owner and repo of a package
#'
#' Taken from its url, repository or bug-report link (github.com/owner/repo or
#' owner.github.io/repo). Without one, the repo is assumed to be named after
#' the package in `default_org`.
#' @param pkg One row of the packages table (a list or 1-row data frame)
#' @param default_org Org to assume when there's no link, or NULL
#' @return list(owner, repo), or NULL
github_repo_of <- function(pkg, default_org = NULL) {
  links <- paste(pkg$url, pkg$repository, pkg$bug_reports)
  for (pattern in c("github\\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)",
                    "([A-Za-z0-9-]+)\\.github\\.io/([A-Za-z0-9_.-]+)")) {
    m <- regmatches(links, regexec(pattern, links, ignore.case = TRUE))[[1]]
    if (length(m) == 3) return(list(owner = m[2], repo = sub("\\.git$", "", m[3])))
  }
  if (is.null(default_org)) NULL else list(owner = default_org, repo = pkg$package_name)
}

#' The logo image a README shows
#'
#' Packages show their hex logo in the README title, e.g.
#' `# ozcrime <img src="man/figures/jimjam.png" align="right" />`. Otherwise
#' the first image whose tag mentions a logo, hex or sticker is used.
#' @param readme Lines of README.md
#' @return The image's src (relative or absolute), or NA
readme_logo <- function(readme) {
  src_of <- function(lines) {
    # <img src="..."> and ![](...) images, in the order they appear
    tags <- as.character(unlist(regmatches(lines, gregexpr(
      "<img[^>]*src=['\"][^'\"]+['\"]|!\\[[^]]*\\]\\([^) ]+", lines))))
    src <- ifelse(startsWith(tags, "<img"),
                  sub(".*src=['\"]([^'\"]+)['\"]$", "\\1", tags),
                  sub(".*\\(", "", tags))
    src <- src[!is_badge(src)]
    if (length(src)) src[[1]] else NA_character_
  }
  title <- src_of(grep("^#[^#]", readme, value = TRUE))
  if (!is.na(title)) return(title)
  src_of(grep("<img[^>]*(logo|hex|sticker)", readme, value = TRUE, ignore.case = TRUE))
}

#' Is an image a status badge (CI, coverage, CRAN version...) rather than a logo?
#'
#' Judged by the image's host and file name only, so a logo whose path merely
#' mentions e.g. "badge" (a repo called badgecreatr) isn't skipped.
is_badge <- function(src) {
  path <- sub("[?#].*$", "", src)
  host <- ifelse(grepl("^https?://", path), sub("^https?://([^/]+).*$", "\\1", path), "")
  file <- basename(path)
  badge_hosts <- paste0("(^|\\.)(shields\\.io|codecov\\.io|coveralls\\.io|travis-ci\\.(org|com)|",
                        "appveyor\\.com|cranlogs\\.r-pkg\\.org|r-pkg\\.org|zenodo\\.org|",
                        "badge\\.fury\\.io)$")
  grepl(badge_hosts, host, ignore.case = TRUE) |
    # Sites that serve logos too (Bioconductor, R-universe) keep badges here
    (nzchar(host) & grepl("/(badges?|shields)/", path, ignore.case = TRUE)) |
    grepl("badge", file, ignore.case = TRUE) |
    grepl("^lifecycle-", file, ignore.case = TRUE)
}

#' Read lines from a URL, or character(0) if it can't be read
read_url_lines <- function(u) {
  tryCatch({
    con <- url(u)
    on.exit(close(con))
    suppressWarnings(readLines(con, warn = FALSE))
  }, error = function(e) character(0))
}

#' Does a URL exist (HTTP 200)?
url_exists <- function(u) {
  tryCatch(identical(attr(curlGetHeaders(u), "status"), 200L), error = function(e) FALSE)
}

#' URL of a GitHub package's hex logo: the image in its README title (or
#' tagged as a logo), or else man/figures/logo.png. NA if there's neither.
#' @param owner,repo GitHub repository
#' @param read_lines,exists Functions to read and check URLs (for tests)
github_logo <- function(owner, repo, read_lines = read_url_lines, exists = url_exists) {
  base <- sprintf("https://raw.githubusercontent.com/%s/%s/HEAD/", owner, repo)
  src <- readme_logo(read_lines(paste0(base, "README.md")))
  if (!is.na(src)) {
    if (grepl("^https?://", src)) return(src)
    return(paste0(base, sub("^\\./", "", src)))
  }
  default <- paste0(base, "man/figures/logo.png")
  if (exists(default)) default else NA_character_
}

#' Export curated collection JSON files (see COLLECTIONS)
#'
#' Each package also gets a `logo` (its hex logo on GitHub) when one is found.
#' @param db_path Path to the SQLite database file
#' @param output_dir Directory for category JSON files
#' @param collections Named list of collection definitions
#' @param logo_finder Function(owner, repo) returning a logo URL or NA
export_collection_json <- function(db_path = DB_PATH,
                                   output_dir = file.path(getwd(), "data", "categories"),
                                   collections = COLLECTIONS,
                                   logo_finder = github_logo) {
  con <- dbConnect(RSQLite::SQLite(), db_path)
  on.exit(dbDisconnect(con))

  packages <- dbGetQuery(con, "
    SELECT
      id, package_name, title, description, version,
      maintainer, url, repository, bug_reports, source_universe,
      exports, topics, score, stars
    FROM packages
    ORDER BY score DESC
  ")
  categories <- dbGetQuery(con, "
    SELECT DISTINCT primary_category FROM packages WHERE primary_category IS NOT NULL
  ")$primary_category

  dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)
  signals <- load_signals()

  for (id in names(collections)) {
    # A primary category of the same name already wrote this file; only
    # replace it when the collection says so
    if (id %in% categories && !isTRUE(collections[[id]]$replaces_category)) {
      warning(sprintf("Collection '%s' clashes with a primary category; skipped", id))
      next
    }
    members <- packages[collection_members(packages, collections[[id]]), , drop = FALSE]
    packages_list <- category_package_list(members, signals)

    # Hex logos: a couple of requests per package, so a large collection
    # whose page gets logos elsewhere can turn this off with `logos = FALSE`
    for (i in seq_along(packages_list)[!isFALSE(collections[[id]]$logos)]) {
      gh <- github_repo_of(members[i, ], collections[[id]]$github_orgs[1])
      logo <- if (is.null(gh)) NA else logo_finder(gh$owner, gh$repo)
      if (!is.na(logo)) packages_list[[i]]$logo <- logo
    }

    json_path <- file.path(output_dir, sprintf("%s.json", id))
    write_json(packages_list, json_path, pretty = TRUE, auto_unbox = TRUE)
    message(sprintf("Exported %d packages for collection: %s", length(packages_list), id))
  }

  invisible(output_dir)
}

#' Count the packages on each category and collection page
#'
#' Writes `{"<id>": <number of packages>, ...}`, read by the Browse page, so
#' each card shows the same number as its page.
#' @param categories_dir Folder of category JSON files
#' @param json_path Path for the output JSON file
export_category_counts <- function(categories_dir = file.path(getwd(), "data", "categories"),
                                   json_path = file.path(getwd(), "data", "category-counts.json")) {
  files <- list.files(categories_dir, pattern = "\\.json$", full.names = TRUE)
  counts <- lapply(files, function(f) {
    tryCatch(length(fromJSON(f, simplifyVector = FALSE)), error = function(e) NULL)
  })
  names(counts) <- sub("\\.json$", "", basename(files))
  counts <- Filter(Negate(is.null), counts)
  write_json(counts[order(names(counts))], json_path, pretty = TRUE, auto_unbox = TRUE)
  message(sprintf("Exported package counts for %d categories", length(counts)))
  invisible(json_path)
}

#' Export a compact summary for the chatbot context
#' @param db_path Path to the SQLite database file
#' @param json_path Path for the output JSON file
export_chatbot_context <- function(db_path = DB_PATH,
                                   json_path = file.path(getwd(), "data", "chatbot_context.json")) {
  con <- dbConnect(RSQLite::SQLite(), db_path)
  on.exit(dbDisconnect(con))

  message("Exporting chatbot context...")

  # Get packages with key info for chatbot - limit to top packages by score
  packages <- dbGetQuery(con, "
    SELECT
      package_name,
      title,
      description,
      exports,
      topics,
      score,
      primary_category
    FROM packages
    WHERE score IS NOT NULL
    ORDER BY score DESC
    LIMIT 500
  ")

  # Create compact summaries
  summaries <- lapply(seq_len(nrow(packages)), function(i) {
    row <- packages[i, ]

    exports <- tryCatch(fromJSON(row$exports), error = function(e) character(0))
    topics <- tryCatch(fromJSON(row$topics), error = function(e) character(0))

    # Take only first 10 exports for context efficiency
    if (length(exports) > 10) exports <- exports[1:10]

    list(
      name = row$package_name,
      title = row$title %||% "",
      desc = substr(row$description %||% "", 1, 200),  # Truncate description
      funcs = if (is.character(exports)) exports else character(0),
      topics = if (is.character(topics)) topics else character(0),
      score = row$score,
      cat = row$primary_category %||% ""
    )
  })

  # Create context structure
  context <- list(
    packages = summaries,
    categories = dbGetQuery(con, "SELECT slug, name, description FROM categories"),
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ")
  )

  write_json(context, json_path, pretty = FALSE, auto_unbox = TRUE)

  message(sprintf("Exported chatbot context: %d packages, %.1f KB",
                  length(summaries), file.size(json_path) / 1024))

  invisible(json_path)
}

#' Null coalescing operator
`%||%` <- function(x, y) if (is.null(x) || length(x) == 0 || is.na(x)) y else x

#' Export a lightweight search index for client-side use
#' This version is optimized for size - only includes fields needed for search/display
#' @param db_path Path to the SQLite database file
#' @param json_path Path for the output JSON file
export_lightweight_index <- function(db_path = DB_PATH,
                                     json_path = file.path(getwd(), "data", "packages-search.json")) {
  con <- dbConnect(RSQLite::SQLite(), db_path)
  on.exit(dbDisconnect(con))

  message("Exporting lightweight search index...")
  auto_tags <- load_auto_tags()
  signals   <- load_signals()

  # Get packages with only essential fields

  packages <- dbGetQuery(con, "
    SELECT
      id,
      package_name,
      title,
      description,
      version,
      url,
      bug_reports,
      repository,
      exports,
      topics,
      score,
      stars,
      primary_category,
      source_universe
    FROM packages
    ORDER BY score DESC
  ")

  # Create compact package objects
  packages_list <- lapply(seq_len(nrow(packages)), function(i) {
    row <- packages[i, ]

    # Parse JSON and limit array sizes
    exports <- tryCatch(fromJSON(row$exports), error = function(e) character(0))
    topics  <- tryCatch(fromJSON(row$topics),  error = function(e) character(0))

    # Flatten nested arrays (GitHub topics are stored as [["tag"]] not ["tag"])
    if (!is.character(exports)) exports <- tryCatch(unlist(exports), error = function(e) character(0))
    if (!is.character(topics))  topics  <- tryCatch(unlist(topics),  error = function(e) character(0))

    # Merge auto-generated tags
    pkg_auto_tags <- auto_tags[[row$package_name]]
    if (length(pkg_auto_tags) > 0) {
      topics <- unique(c(topics, unlist(pkg_auto_tags)))
    }

    # Limit exports to first 15 (enough for search, saves space)
    if (length(exports) > 15) exports <- exports[1:15]

    # Limit topics to first 10 (increased from 8 to accommodate auto-tags)
    if (length(topics) > 10) topics <- topics[1:10]

    # Truncate description to 300 chars
    desc <- row$description %||% ""
    if (nchar(desc) > 300) desc <- paste0(substr(desc, 1, 297), "...")

    list(
      id = row$id,
      package_name = row$package_name,
      title = row$title %||% "",
      description = desc,
      version = row$version %||% "",
      url = row$url %||% "",
      bug_reports = row$bug_reports %||% "",
      repository = row$repository %||% "",
      exports = exports,
      topics = topics,
      score = row$score,
      stars = row$stars %||% 0,
      primary_category = row$primary_category %||% "",
      source_universe = row$source_universe %||% ""
    ) |> add_signals(signals)
  })

  # Create the search index structure
  search_index <- list(
    packages = packages_list,
    metadata = list(
      generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ"),
      total_packages = length(packages_list),
      version = "2.0",
      type = "lightweight"
    )
  )

  # Write JSON (not pretty - saves ~30% space)
  write_json(search_index, json_path, pretty = FALSE, auto_unbox = TRUE)

  file_size_mb <- file.size(json_path) / (1024 * 1024)
  message(sprintf("Exported %d packages to %s", length(packages_list), json_path))
  message(sprintf("File size: %.2f MB", file_size_mb))

  invisible(json_path)
}

#' Main function to export all JSON files
#' @param db_path Path to the SQLite database file
export_all <- function(db_path = DB_PATH) {
  export_search_index(db_path)        # Full index (for detail pages)
  export_lightweight_index(db_path)   # Lightweight index (for client-side search)
  export_category_json(db_path)
  export_collection_json(db_path)     # After categories: org-based collections
  export_category_counts()            # After both: counts for the Browse page
  export_chatbot_context(db_path)

  message("\nAll exports complete!")
}

# Run if called directly
if (sys.nframe() == 0) {
  export_all()
}
