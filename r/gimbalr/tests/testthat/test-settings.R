test_that("choices are remembered per package", {
  scratch_home()
  expect_equal(gimbalr:::choice_for("sf"), "ask")
  gimbalr::set_choice("sf", "newest")
  expect_equal(gimbalr:::choice_for("sf"), "newest")
  expect_equal(gimbalr:::choice_for("terra"), "ask")
  suppressMessages(gimbalr::bridge_settings(newer = "ready-built"))
  expect_equal(gimbalr:::choice_for("terra"), "ready-built")
  expect_equal(gimbalr:::choice_for("sf"), "newest")
  gimbalr::set_choice("sf", "ask")
  expect_equal(gimbalr:::choice_for("sf"), "ready-built")
})

test_that("the off switch", {
  scratch_home()
  expect_true(gimbalr:::bridge_enabled())
  suppressMessages(gimbalr::bridge_settings(bridge = FALSE))
  expect_false(gimbalr:::bridge_enabled())
  Sys.setenv(GIMBAL_R_BRIDGE = "on")
  expect_true(gimbalr:::bridge_enabled())
  Sys.setenv(GIMBAL_R_BRIDGE = "off")
  suppressMessages(gimbalr::bridge_settings(bridge = TRUE))
  expect_false(gimbalr:::bridge_enabled())
})

test_that("the log gets a line per decision", {
  h <- scratch_home()
  gimbalr:::log_line("decide sf 1.1-4 from CRAN: not ready-built in Nix")
  l <- readLines(file.path(h, ".local/state/gimbal-r/log"))
  expect_match(l, "\tR: decide sf 1.1-4 from CRAN")
})

test_that("compile estimates come from the log", {
  scratch_home()
  expect_match(gimbalr:::compile_estimate("sf", "yes"), "a minute or more")
  expect_equal(gimbalr:::compile_estimate("glue", "no"), "installs in seconds")
  gimbalr:::log_line("compiled sf 1.1-4 in 276 s")
  expect_equal(gimbalr:::compile_estimate("sf", "yes"), "needs compiling (about 5 min)")
})
