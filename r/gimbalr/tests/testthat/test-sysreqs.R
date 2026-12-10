pak_like <- function() {
  data.frame(sysreq = c("gdal", "proj", "cmake", "qgis", "libxml2"),
             packages = I(list("sf", c("sf", "terra"), "s2", "qgisprocess", "xml2")),
             system_packages = I(list(c("libgdal-dev", "gdal-bin"), "libproj-dev", "cmake",
                                      "libqgis-dev", "libxml2-dev")),
             stringsAsFactors = FALSE)
}

test_that("pak's table becomes one row per Ubuntu package", {
  t <- gimbalr:::sysreqs_table(pak_like())
  expect_equal(nrow(t), 6)
  expect_equal(t$required_by[t$deb == "libproj-dev"], "sf terra")
})

test_that("known, present, provided and untranslated names are told apart", {
  t <- gimbalr:::sysreqs_table(pak_like())
  p <- gimbalr:::plan_sysreqs(t, known = c("libgdal-dev", "gdal-bin", "libproj-dev", "libxml2-dev"),
                              have = "libxml2-dev")
  expect_setequal(p$add, c("libgdal-dev", "gdal-bin", "libproj-dev"))
  expect_equal(p$unknown$deb, "libqgis-dev")
  expect_false("cmake" %in% p$table$deb)
})

test_that("what only ready-built packages need is left out", {
  t <- gimbalr:::sysreqs_table(pak_like())
  d <- gimbalr:::drop_required_by(t, c("xml2", "terra"))
  expect_false("libxml2-dev" %in% d$deb)
  expect_equal(d$required_by[d$deb == "libproj-dev"], "sf")
})

test_that("plain-word lists", {
  expect_equal(gimbalr:::and_list(c("gdal", "proj", "geos")), "gdal, proj and geos")
  expect_equal(gimbalr:::and_list("gdal"), "gdal")
  expect_equal(gimbalr:::format_mib(350.4), "350 MB")
  expect_equal(gimbalr:::format_mib(2048), "2.0 GB")
})

test_that("rules with only an install script get Ubuntu's packages", {
  p <- data.frame(sysreq = c("rust", "chrome", "mongodb"),
                  packages = I(list("libipldr", "chromote", "mongolite")),
                  system_packages = I(list(character(), character(), character())),
                  stringsAsFactors = FALSE)
  t <- gimbalr:::sysreqs_table(p)
  expect_equal(t$deb, c("rustc", "cargo", "chromium"))
  expect_equal(t$required_by, c("libipldr", "libipldr", "chromote"))
})
