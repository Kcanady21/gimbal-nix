# The weekly R check's installs, through Gimbal's install bridge, unattended
# (Rscript): HANDOFF-16's test set, then a sample of the packages CRAN
# published this week that need compiling. One line per package:
# name<TAB>installed|FAILED<TAB>seconds<TAB>version or reason.
args <- commandArgs(TRUE)
set_tsv <- args[1]; sample_tsv <- args[2]; quick <- identical(args[3], "1")
options(Ncpus = max(1L, parallel::detectCores() %/% 2L))
Sys.setenv(MAKEFLAGS = paste0("-j", max(1L, parallel::detectCores() %/% 2L)))

test_set <- if (quick) c("data.table", "xml2", "sf") else c(
  "data.table", "xml2", "curl", "openssl", "ragg", "textshaping", "systemfonts",
  "sf", "terra", "igraph", "rJava", "devtools", "pak", "renv", "rstan")

try_install <- function(p, out) {
  t0 <- Sys.time()
  warns <- character()
  res <- tryCatch(withCallingHandlers(
    { install.packages(p); "ok" },
    warning = function(w) { warns <<- c(warns, conditionMessage(w)); invokeRestart("muffleWarning") }),
    error = function(e) conditionMessage(e))
  ok <- isTRUE(tryCatch(requireNamespace(p, quietly = TRUE), error = function(e) FALSE))
  secs <- round(as.numeric(difftime(Sys.time(), t0, units = "secs")))
  why <- if (ok) as.character(utils::packageVersion(p)) else
    gsub("[\t\n]+", " ", paste(c(if (res != "ok") res, warns), collapse = " | "))
  cat(p, if (ok) "installed" else "FAILED", secs, why, sep = "\t", file = out, append = TRUE)
  cat("\n", file = out, append = TRUE)
  cat(sprintf("%-14s %s (%d s)\n", p, if (ok) "installed" else "FAILED", secs))
}

for (p in test_set) try_install(p, set_tsv)

# This week's CRAN updates that compile, a sample chosen by the date.
db <- tryCatch(tools::CRAN_package_db(), error = function(e) NULL)
if (!is.null(db)) {
  published <- as.Date(substr(db$Published, 1, 10))
  week <- db$Package[!is.na(published) & published >= Sys.Date() - 7 &
                     db$NeedsCompilation %in% "yes" & !db$Package %in% test_set]
  set.seed(as.integer(format(Sys.Date(), "%Y%m%d")))
  pick <- if (length(week)) sample(week, min(length(week), if (quick) 2L else 8L)) else character()
  cat("This week's compiled CRAN updates:", length(week), "; trying", paste(pick, collapse = " "), "\n")
  for (p in pick) try_install(p, sample_tsv)
} else {
  cat("CRAN's package list couldn't be read; no sample this week\n")
}
