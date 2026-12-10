# renv projects (HANDOFF-16): renv installs into the project's own library
# with exact versions, its own way, and the bridge steps aside. Two things
# still happen, through traces on renv::restore() and renv::install():
# - before: the system libraries the packages need are added to the
#   profile, so renv's compiles find them;
# - after renv::install() adds a package to a project, the newest version
#   of it goes into the person's general R too (decision 9): Nix's copy when
#   it's ready-built; a compiled one only if they say yes (never unattended).

renv_active <- function() nzchar(Sys.getenv("RENV_PROJECT"))

#' Package names out of renv/pak references ("user/repo", "pkg@1.0",
#' "github::user/repo@ref", "bioc::pkg"). Pure, for tests.
ref_names <- function(refs) {
  refs <- sub("^[a-z]+::", "", refs)
  refs <- sub("@.*$", "", refs)
  refs <- sub("^.*/", "", refs)
  refs[nzchar(refs) & refs != "."]
}

#' pak references for a renv lockfile's packages. Pure, for tests.
lockfile_refs <- function(packages) {
  vapply(packages, function(r) {
    src <- r$Source %||% "Repository"
    if (identical(src, "GitHub") && !is.null(r$RemoteUsername) && !is.null(r$RemoteRepo))
      paste0("github::", r$RemoteUsername, "/", r$RemoteRepo,
             if (!is.null(r$RemoteSha)) paste0("@", r$RemoteSha) else "")
    else if (identical(src, "Bioconductor")) paste0("bioc::", r$Package)
    else r$Package
  }, character(1), USE.NAMES = FALSE)
}

renv_before_restore <- function(frame) {
  if (!bridge_enabled()) return(invisible())
  tryCatch({
    project <- frame$project %||% Sys.getenv("RENV_PROJECT")
    lockfile <- frame$lockfile
    path <- if (is.character(lockfile)) lockfile else file.path(project, "renv.lock")
    if (!file.exists(path)) return(invisible())
    lf <- asNamespace("renv")$lockfile_read(path)
    pkgs <- lf$Packages
    if (is.character(frame$packages)) pkgs <- pkgs[names(pkgs) %in% frame$packages]
    if (is.character(frame$exclude)) pkgs <- pkgs[!names(pkgs) %in% frame$exclude]
    pkgs <- pkgs[!names(pkgs) %in% base_and_recommended()]
    if (!length(pkgs)) return(invisible())
    say("Gimbal: checking the system libraries for ", length(pkgs), " packages in this project...")
    ensure_sysreqs(lockfile_refs(pkgs))
    log_line("renv restore: libraries checked for ", length(pkgs), " packages in ", path)
  }, error = function(e) log_line("renv restore: couldn't check libraries: ", conditionMessage(e)))
  invisible()
}

renv_before_install <- function(frame) {
  if (!bridge_enabled()) return(invisible())
  pkgs <- frame$packages
  if (!is.character(pkgs) || !length(pkgs)) return(invisible())
  tryCatch(ensure_sysreqs(pkgs),
           error = function(e) log_line("renv install: couldn't check libraries: ", conditionMessage(e)))
  invisible()
}

#' Packages that come from Nix are read-only in the store, and renv keeps
#' that when it copies one into a project (renv itself, when a project
#' starts from the ready-built renv): the project's folder then can't be
#' deleted or updated. After renv changes a project library, every file in
#' it is made writable by its owner, as everywhere else in their home.
renv_make_writable <- function(frame) {
  tryCatch({
    project <- frame$project %||% Sys.getenv("RENV_PROJECT")
    if (!is.character(project) || !nzchar(project)) return(invisible())
    lib <- asNamespace("renv")$paths$library(project = project)
    if (dir.exists(lib)) system2("chmod", c("-R", "u+w", shQuote(lib)), stdout = FALSE, stderr = FALSE)
  }, error = function(e) NULL)
  invisible()
}

renv_after_install <- function(frame) {
  renv_make_writable(frame)
  if (!bridge_enabled()) return(invisible())
  pkgs <- frame$packages
  if (!is.character(pkgs) || !length(pkgs)) return(invisible())
  tryCatch(add_to_general(ref_names(pkgs)),
           error = function(e) log_line("renv install: general R: ", conditionMessage(e)))
  invisible()
}

#' The person's general R libraries (outside any renv project).
general_libs <- function() {
  user <- .gr$general_lib %||% file.path(gr_home(), "R", "x86_64-pc-linux-gnu-library",
                                          paste(R.version$major, sub("\\..*", "", R.version$minor), sep = "."))
  c(user, file.path(gr_profile(), "library"), .Library)
}

#' Decision 9: packages a project just got also go into the general R.
add_to_general <- function(pkgs) {
  have <- rownames(utils::installed.packages(lib.loc = general_libs()[dir.exists(general_libs())]))
  todo <- setdiff(pkgs, c(have, base_and_recommended()))
  if (!length(todo)) return(invisible())
  rows <- nix_readiness(nix_lookup(todo))
  ready <- rows[rows$ready, , drop = FALSE]
  if (nrow(ready)) {
    if (nix_add(paste0("r:", ready$attr), refresh = FALSE))
      log_line("general R (decision 9): ready-built ", paste(ready$name, ready$version, collapse = ", "))
  }
  rest <- setdiff(todo, ready$name)
  if (!length(rest)) return(invisible())
  if (unattended() && !is.function(gr_option("ask"))) {
    log_line("general R (decision 9): skipped (would compile, unattended): ", paste(rest, collapse = " "))
    return(invisible())
  }
  if (ask_yes(sprintf("%s %s also be added to your general R (outside this project)? %s compiled, in the background.",
                      and_list(rest), if (length(rest) == 1) "isn't ready-built. Should it" else "aren't ready-built. Should they",
                      if (length(rest) == 1) "It's" else "They're"), default = FALSE)) {
    install_general_background(rest)
  } else {
    log_line("general R (decision 9): declined compiling ", paste(rest, collapse = " "))
  }
  invisible()
}

#' Installs into the general R from a separate R started outside the
#' project, in the background; its output goes to the log folder.
install_general_background <- function(pkgs) {
  out <- file.path(gr_state_dir(), paste0("general-", format(Sys.time(), "%Y%m%d-%H%M%S"), ".log"))
  rscript <- file.path(R.home("bin"), "Rscript")  # Gimbal's wrapper
  expr <- sprintf("gimbalr::install_general(c(%s))", paste(sprintf('"%s"', pkgs), collapse = ", "))
  cmd <- sprintf("cd %s && env -u RENV_PROJECT -u R_LIBS -u R_PROFILE_USER R_LIBS_USER=%s %s -e %s > %s 2>&1",
                 shQuote(gr_home()), shQuote(general_libs()[1]), shQuote(rscript), shQuote(expr), shQuote(out))
  system2("sh", c("-c", shQuote(cmd)), wait = FALSE)
  say("Adding ", and_list(pkgs), " to your general R in the background (log: ", out, ").")
  log_line("general R (decision 9): compiling in the background: ", paste(pkgs, collapse = " "), " (", out, ")")
}

#' Install into the general R: what the background job runs.
install_general <- function(pkgs) {
  if (renv_active()) stop("install_general() runs outside renv projects")
  utils::install.packages(pkgs)
}
