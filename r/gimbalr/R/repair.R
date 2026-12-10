# Compiled packages whose libraries moved to a new major version
# (`libicuuc.so.74: cannot open shared object file`): offer to reinstall
# them (HANDOFF-16).

#' The package and missing library in a load error message, or NULL.
#' Pure, for tests.
parse_load_failure <- function(msg) {
  m <- regmatches(msg, regexec("unable to load shared object '([^']+)':\\s*([^:\\s]+\\.so[^:\\s]*): cannot open shared object file", msg))[[1]]
  if (length(m) < 3) return(NULL)
  so <- m[2]
  pkg <- basename(dirname(dirname(so)))
  list(package = pkg, so = so, missing = m[3])
}

#' Libraries a shared object needs that the loader can't find, through
#' Gimbal's R's own loader (gimbalr.ldso) with R's library path.
missing_libs <- function(so, ldso = gr_option("ldso")) {
  if (is.null(ldso) || !file.exists(ldso)) return(character())
  tmp <- tempfile()
  on.exit(unlink(tmp), add = TRUE)
  suppressWarnings(system2(ldso, c("--list", shQuote(so)), stdout = tmp, stderr = tmp))
  parse_missing_libs(readLines(tmp, warn = FALSE))
}

#' The loader's two ways of saying a library is missing. Pure, for tests.
parse_missing_libs <- function(out) {
  a <- sub("^\\s*(\\S+) => not found.*$", "\\1", grep("=> not found", out, value = TRUE))
  b <- sub("^.*error while loading shared libraries: ([^:]+): cannot open.*$", "\\1",
           grep("error while loading shared libraries", out, value = TRUE))
  unique(c(a, b))
}

#' Compiled packages in the personal libraries that can't load any more.
broken_packages <- function(libs = .libPaths()) {
  libs <- libs[!startsWith(normalizePath(libs, mustWork = FALSE), "/nix/store/")]
  res <- list()
  for (lib in libs) for (pkg in list.files(lib)) {
    sos <- Sys.glob(file.path(lib, pkg, "libs", "*.so"))
    miss <- unique(unlist(lapply(sos, missing_libs)))
    if (length(miss)) res[[pkg]] <- list(lib = lib, missing = miss)
  }
  res
}

#' Find compiled packages that can't load because a library they were
#' built against is gone, and reinstall them.
repair <- function(ask = interactive()) {
  b <- broken_packages()
  if (!length(b)) {
    say("Every compiled package finds its libraries.")
    return(invisible(character()))
  }
  pkgs <- names(b)
  libs <- unique(unlist(lapply(b, `[[`, "missing")))
  say(and_list(pkgs), if (length(pkgs) == 1) " was" else " were",
      " compiled against ", and_list(libs), ", which moved to a newer version.")
  if (ask && !ask_yes(sprintf("Reinstall %s now?", if (length(pkgs) == 1) "it" else "them"))) {
    log_line("repair: declined reinstalling ", paste(pkgs, collapse = " "))
    return(invisible(pkgs))
  }
  log_line("repair: reinstalling ", paste(pkgs, collapse = " "), " (missing ", paste(libs, collapse = " "), ")")
  utils::install.packages(pkgs)
  invisible(pkgs)
}

#' The calling handler: on a load error for a missing library, offers the
#' repair once per library per session.
on_load_error <- function(e) {
  if (!bridge_enabled()) return(invisible())
  f <- parse_load_failure(conditionMessage(e))
  if (is.null(f) || isTRUE(.gr$offered[[f$missing]])) return(invisible())
  .gr$offered[[f$missing]] <- TRUE
  log_line("load failed: ", f$package, " needs ", f$missing)
  if (unattended() && !is.function(gr_option("ask"))) {
    say("Gimbal: ", f$package, " was compiled against ", f$missing,
        ", which moved to a newer version. Run gimbalr::repair() to reinstall it.")
    return(invisible())
  }
  tryCatch(repair(ask = TRUE), error = function(e2) say("Gimbal: the repair stopped: ", conditionMessage(e2)))
  invisible()
}
