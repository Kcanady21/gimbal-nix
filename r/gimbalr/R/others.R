# pak and remotes, where they bypass install.packages() (HANDOFF-16).
#
# - remotes::install_github() and devtools::install() end in
#   install.packages() on a local file, which the bridge already handles
#   (system libraries first); their CRAN dependencies go through it too.
# - remotes::install_version(): when Nix has exactly that version
#   ready-built, it's used; otherwise remotes compiles it from CRAN's
#   archive, as asked.
# - pak installs with its own installer: before pak::pkg_install() and
#   pak::pak(), the system libraries are added. pak compiles what it
#   installs (Nix's ready-built copies aren't used through pak).

pak_before_install <- function(frame) {
  if (!bridge_enabled()) return(invisible())
  refs <- frame$pkg
  if (!is.character(refs) || !length(refs)) return(invisible())
  tryCatch({
    ensure_sysreqs(refs)
    log_line("pak: libraries checked for ", paste(refs, collapse = " "))
  }, error = function(e) log_line("pak: couldn't check libraries: ", conditionMessage(e)))
  invisible()
}

#' remotes::install_version, Nix first when the version matches exactly.
wrap_install_version <- function(orig) {
  f <- function(package, version = NULL, ...) {
    if (bridge_enabled() && !renv_active() && length(package) == 1 &&
        is.character(version) && length(version) == 1 && !grepl("^[<>=!]", version)) {
      rows <- nix_readiness(nix_lookup(package))
      if (isTRUE(rows$ready[1]) && identical(rows$version[1], version)) {
        say("Installing ready-built: ", package, " ", version)
        if (nix_add(paste0("r:", rows$attr[1]))) {
          log_line("install_version ", package, " ", version, ": ready-built (Nix has exactly it)")
          return(invisible(package))
        }
      }
      log_line("install_version ", package, " ", version, ": compiled from CRAN's archive",
               if (!is.na(rows$version[1])) paste0(" (Nix has ", rows$version[1], ")") else "")
    }
    orig(package, version = version, ...)
  }
  f
}
