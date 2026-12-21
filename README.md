# The Warehouse

**Find R packages by what they do, not what they're called.**

👉 **[rwarehouse.netlify.app](https://rwarehouse.netlify.app)**

Type what you want to do, like *"estimate the serial interval"*, *"read Excel
files"* or *"make interactive maps"*, and The Warehouse finds the R packages
that do it. It covers more than 29,000 packages from CRAN, Bioconductor,
R-universe and GitHub, including GitHub-only packages that are hard to find
elsewhere.

## What you can do

- **Search by task.** Describe the job in plain words. You don't need to know
  any package names.
- **Compare results.** Use *Compare with AI* on a set of results to see how
  the packages differ.
- **Ask the assistant.** Ask questions like *"Which package should I use for
  epidemic curves?"*
- **Browse.** Explore packages by topic (epidemiology, machine learning,
  spatial, ...) or by curated collection (tidyverse, rOpenSci, pharmaverse,
  Epiverse-TRACE, NUMBATs, ...).
- **Discover.** See well-made packages that deserve more attention, and
  packages recently featured in [R Weekly](https://rweekly.org).
- **Read and write reviews.** See what other users say about a package, and
  share your own experience.

## Search from R

The [rwarehouse](https://github.com/kylieainslie/rwarehouse) package brings
The Warehouse to your R console:

``` r
# install.packages("pak")
pak::pak("kylieainslie/rwarehouse")

rwarehouse::wh_search("estimate the serial interval")
```

## Missing a package?

- **[Submit a package](https://rwarehouse.netlify.app/submit.html)**. It's
  added after a quick review.
- **[Write a review](https://rwarehouse.netlify.app/submit-review.html)** of a
  package you've used.
- **[Report a problem or suggest an idea](https://github.com/kylieainslie/warehouse/issues)**.

## What's included

| Source | What's included |
|---|---|
| CRAN | Every CRAN package |
| Bioconductor | Bioconductor software packages |
| R-universe | Selected universes, e.g. epiverse-trace, mrc-ide, tidyverse, rOpenSci, pharmaverse |
| GitHub | Selected organisations, e.g. NUMBATs, HopkinsIDD, Reich Lab, WHO, CDC, plus popular R repositories by topic |
| Submissions | Packages submitted by users |

The data is updated every week.

---

## How it works

![The Warehouse: how it works](architecture.png)

- **Weekly update.** A GitHub Actions workflow collects package information
  from CRAN, R-universe, Bioconductor and GitHub, adds submitted packages and
  reviews, uses Claude to sort packages into categories, and exports
  everything as JSON files for the website.
- **Website.** A static [Quarto](https://quarto.org) site on Netlify that
  loads the package data in the browser.
- **Search.** Hybrid search in a Netlify function: Claude's ranked package
  suggestions and a BM25 keyword ranking of the query are merged with
  reciprocal rank fusion, followed by keyword matches for Claude's related
  search terms. If Claude is unavailable, the results are the keyword ranking
  alone. See [How search works](https://rwarehouse.netlify.app/search.html)
  for the details and references.

The weekly update also publishes a search index of all Warehouse packages for
[pkgmatch](https://docs.ropensci.org/pkgmatch/), which rwarehouse uses for
offline search.

## Development

### Run the site locally

You need [Quarto](https://quarto.org/docs/get-started/),
[Node.js](https://nodejs.org/) 26 (the version Netlify uses) and R.

```bash
git clone https://github.com/kylieainslie/warehouse.git
cd warehouse/website

# Serverless functions (search, chat, reviews)
(cd netlify/functions && npm install)

quarto preview
```

AI search and the assistant need an Anthropic API key. Set
`ANTHROPIC_API_KEY` in a `.env` file or in Netlify. Without it, search falls
back to keyword search.

### Update the data

The weekly workflow (`.github/workflows/update-data.yml`) runs these steps.
To run them yourself, from `website/`:

```bash
Rscript -e 'source("R/scrape_packages.R"); run_scrape()'       # ~10 minutes
Rscript -e 'source("R/build_database.R"); build_database()'
Rscript -e 'source("R/export_json.R"); export_all()'
```

R packages used: httr2, jsonlite, dplyr, purrr, DBI, RSQLite, tibble,
stringr. Set `GITHUB_TOKEN` to avoid GitHub rate limits when scraping.

### Tests

```bash
cd website
Rscript tests/testthat.R                 # R pipeline
(cd netlify/functions && npm test)       # serverless functions
```

### Where things are

| Folder (in `website/`) | Contents |
|---|---|
| `R/` | Data pipeline: scraping, database, JSON export, pkgmatch index |
| `scripts/` | Auto-tagging and review fetching |
| `data/` | Exported JSON used by the site |
| `js/` | Browser code: search, assistant, Discover |
| `netlify/functions/` | Serverless API: search, chat, reviews |
| `categories/` | Category and collection pages |
| `tests/` | R (testthat) and JavaScript (Jest) tests |

Common changes:

- **Add a GitHub organisation or R-universe:** `GITHUB_ORGS` or
  `PRIORITY_UNIVERSES` in `R/scrape_packages.R`.
- **Add a curated collection:** an entry in `COLLECTIONS` in
  `R/export_json.R`, a page in `categories/` and an entry in
  `data/categories-meta.json`.

Pull requests are welcome.

## License

MIT

## Code of Conduct

Please note that The Warehouse is released with a [Code of Conduct](CODE_OF_CONDUCT.md). By contributing to this project, you agree to abide by its terms. To report a concern in confidence, use [this confidential form](https://forms.gle/oWMMRV6soWPmkPKK7).

## Credits

Package data from [CRAN](https://cran.r-project.org),
[R-universe](https://r-universe.dev),
[Bioconductor](https://bioconductor.org) and GitHub. Built with
[Quarto](https://quarto.org) and [Claude Code](https://claude.ai/code).
