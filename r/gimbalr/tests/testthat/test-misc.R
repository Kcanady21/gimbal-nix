test_that("load failures name the package and the missing library", {
  msg <- paste0("package or namespace load failed for 'sf' in dyn.load(file, DLLpath = DLLpath, ...):\n",
                " unable to load shared object '/home/a/R/x86_64-pc-linux-gnu-library/4.6/sf/libs/sf.so':\n",
                "  libgdal.so.38: cannot open shared object file: No such file or directory")
  f <- gimbalr:::parse_load_failure(msg)
  expect_equal(f$package, "sf")
  expect_equal(f$missing, "libgdal.so.38")
  expect_null(gimbalr:::parse_load_failure("there is no package called 'sf'"))
})

test_that("renv and pak references give package names", {
  expect_equal(gimbalr:::ref_names(c("sf", "r-lib/fs", "glue@1.6.0", "github::tidyverse/ggplot2@main", "bioc::limma", ".")),
               c("sf", "fs", "glue", "ggplot2", "limma"))
})

test_that("lockfile records become pak references", {
  pk <- list(
    sf = list(Package = "sf", Source = "Repository"),
    cmdstanr = list(Package = "cmdstanr", Source = "GitHub", RemoteUsername = "stan-dev",
                    RemoteRepo = "cmdstanr", RemoteSha = "abc"),
    limma = list(Package = "limma", Source = "Bioconductor"))
  expect_equal(gimbalr:::lockfile_refs(pk), c("sf", "github::stan-dev/cmdstanr@abc", "bioc::limma"))
})

test_that("the profile's library moves with each generation", {
  site <- "/home/a/.local/state/gimbal-r/profile/library"
  cur <- c("/home/a/R/x86_64-pc-linux-gnu-library/4.6",
           "/nix/store/aaa-gimbal-r-profile/library", .Library)
  got <- gimbalr:::libpaths_with_profile(cur, site, "/nix/store/bbb-gimbal-r-profile/library")
  expect_equal(got, c("/home/a/R/x86_64-pc-linux-gnu-library/4.6", "/nix/store/bbb-gimbal-r-profile/library"))
  got <- gimbalr:::libpaths_with_profile(cur[-2], site, NA_character_)
  expect_equal(got, "/home/a/R/x86_64-pc-linux-gnu-library/4.6")
})

test_that("the index finds CRAN names", {
  f <- tempfile()
  writeLines(c("data.table\tdata_table\t1.18.6.1\tcran", "sf\tsf\t1.1-3\tcran"), f)
  idx <- gimbalr:::nix_index(f)
  r <- gimbalr:::nix_lookup(c("sf", "data.table", "nope"), idx)
  expect_equal(r$attr, c("sf", "data_table", NA))
  expect_equal(r$name, c("sf", "data.table", "nope"))
})

test_that("activate() takes over install.packages and deactivate() gives it back", {
  scratch_home()
  orig <- utils::install.packages
  gimbalr::activate()
  on.exit(gimbalr::deactivate(), add = TRUE)
  expect_false(identical(get("install.packages", asNamespace("utils")), orig))
  expect_true(identical(environment(get("install.packages", asNamespace("utils"))), asNamespace("gimbalr")))
  gimbalr::deactivate()
  expect_true(identical(get("install.packages", asNamespace("utils")), orig))
})

test_that("both loader messages for a missing library are read", {
  out <- c("\tlibR.so => /nix/store/x/lib/libR.so (0x7f)",
           "\tlibgdal.so.38 => not found",
           "/home/a/x.so: error while loading shared libraries: libxml2.so.16: cannot open shared object file: No such file or directory")
  expect_equal(gimbalr:::parse_missing_libs(out), c("libgdal.so.38", "libxml2.so.16"))
  expect_equal(gimbalr:::parse_missing_libs("\tlibc.so.6 => /nix/store/g/lib/libc.so.6"), character())
})
