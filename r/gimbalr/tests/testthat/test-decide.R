test_that("ready-built wins unless CRAN is newer", {
  cs <- gimbalr:::choose_source
  expect_equal(cs("1.16.2", TRUE, "1.16.2"), "nix")
  expect_equal(cs("1.17.0", TRUE, "1.16.2"), "nix")
  expect_equal(cs("1.16.2", TRUE, NA), "nix")
  expect_equal(cs("1.16.2", TRUE, "1.17.0"), "ask")
  expect_equal(cs("1.16.2", TRUE, "1.17.0", "ready-built"), "nix")
  expect_equal(cs("1.16.2", TRUE, "1.17.0", "newest"), "cran")
  expect_equal(cs("1.1-3", TRUE, "1.1-4"), "ask")
  expect_equal(cs("1.1-3", TRUE, "1.1.3"), "nix")
})

test_that("not ready-built means compiling", {
  cs <- gimbalr:::choose_source
  expect_equal(cs("1.16.2", FALSE, "1.16.2"), "cran")
  expect_equal(cs(NA, FALSE, "1.0"), "cran")
  expect_equal(cs(NA, FALSE, NA), "cran")
})

test_that("a dependency's version must meet what's compiled", {
  av <- avail_matrix(
    list(Package = "sf", Version = "1.1-4", Imports = "Rcpp (>= 1.1.0), units (>= 0.7-0), DBI"),
    list(Package = "Rcpp", Version = "1.1.2"))
  mr <- gimbalr:::meets_requirements
  expect_true(mr("Rcpp", "1.1.2", av, c("sf", "Rcpp")))
  expect_false(mr("Rcpp", "1.0.9", av, c("sf", "Rcpp")))
  expect_true(mr("DBI", "0.1", av, "sf"))
  expect_false(mr("units", NA, av, "sf"))
})

test_that("the install plan asks only about packages asked for", {
  scratch_home()
  av <- avail_matrix(
    list(Package = "data.table", Version = "1.17.0"),
    list(Package = "sf", Version = "1.1-4", Imports = "Rcpp (>= 1.1.0), DBI"),
    list(Package = "Rcpp", Version = "1.1.2"),
    list(Package = "DBI", Version = "1.3.0"))
  rows <- data.frame(name = c("data.table", "sf", "Rcpp", "DBI"),
                     attr = c("data_table", "sf", "Rcpp", "DBI"),
                     version = c("1.16.2", "1.1-3", "1.1.2", "1.3.0"),
                     repo = "cran", ready = c(TRUE, FALSE, TRUE, FALSE),
                     stringsAsFactors = FALSE)
  asked <- character()
  fake_ask <- function(pkg, ...) { asked <<- c(asked, pkg); "cran" }
  withr::local_options(gimbalr.ask = function(...) 2L)
  p <- gimbalr:::plan_install(c("data.table", "sf"), c("Rcpp", "DBI"), av, rows,
                              choices = list(), ask_fn = fake_ask)
  expect_equal(asked, "data.table")
  expect_equal(p$source[p$name == "data.table"], "cran")
  expect_equal(p$source[p$name == "sf"], "cran")
  expect_equal(p$source[p$name == "Rcpp"], "nix")
  expect_equal(p$source[p$name == "DBI"], "cran")
})

test_that("a standing choice answers without asking", {
  scratch_home()
  av <- avail_matrix(list(Package = "data.table", Version = "1.17.0"))
  rows <- data.frame(name = "data.table", attr = "data_table", version = "1.16.2",
                     repo = "cran", ready = TRUE, stringsAsFactors = FALSE)
  never <- function(...) stop("asked")
  p <- gimbalr:::plan_install("data.table", character(), av, rows,
                              choices = list(`Package-data.table` = "ready-built"), ask_fn = never)
  expect_equal(p$source, "nix")
  p <- gimbalr:::plan_install("data.table", character(), av, rows,
                              choices = list(Newer = "newest"), ask_fn = never)
  expect_equal(p$source, "cran")
})

test_that("unattended runs take the ready-built one", {
  scratch_home()
  withr::local_options(gimbalr.ask = NULL)
  skip_if(interactive())
  av <- avail_matrix(list(Package = "data.table", Version = "1.17.0"))
  rows <- data.frame(name = "data.table", attr = "data_table", version = "1.16.2",
                     repo = "cran", ready = TRUE, stringsAsFactors = FALSE)
  p <- gimbalr:::plan_install("data.table", character(), av, rows, choices = list(),
                              ask_fn = function(...) stop("asked"))
  expect_equal(p$source, "nix")
  expect_match(p$why, "unattended")
})
