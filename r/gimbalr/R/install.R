# install.packages(), Nix first (HANDOFF-16, Phase 2).
#
# For each package to install, and each missing package it depends on:
# - Nix has it ready-built (in the binary cache or this computer's store):
#   it goes into the person's R profile, in seconds, and the running
#   session sees it at once;
# - CRAN has a newer version than the ready-built one: for a package the
#   person asked for, the standing choice decides, else they're asked (an
#   unattended run takes the ready-built one);
# - otherwise it's compiled from CRAN as on any Linux, after the system
#   libraries it needs are added to the profile.

#' Where one package comes from: "nix", "cran" or "ask". Pure, for tests.
choose_source <- function(nix_version, nix_ready, cran_version, choice = "ask") {
  if (!isTRUE(nix_ready) || is.na(nix_version)) return("cran")
  if (is.na(cran_version)) return("nix")
  newer <- tryCatch(package_version(cran_version) > package_version(nix_version),
                    error = function(e) FALSE)
  if (!newer) return("nix")
  switch(choice, "ready-built" = "nix", newest = "cran", "ask")
}

#' Does `version` of `dep` satisfy what `pkgs` (rows of an
#' available.packages() matrix) ask of it? Pure, for tests.
meets_requirements <- function(dep, version, avail, pkgs) {
  if (is.na(version)) return(FALSE)
  for (p in intersect(pkgs, rownames(avail))) {
    fields <- avail[p, intersect(c("Depends", "Imports", "LinkingTo"), colnames(avail))]
    reqs <- unlist(lapply(fields[!is.na(fields)], function(f) tools:::.split_dependencies(f)),
                   recursive = FALSE)
    for (r in reqs) {
      if (!identical(r$name, dep) || is.null(r$version)) next
      ok <- tryCatch(do.call(r$op, list(package_version(version), r$version)),
                     error = function(e) TRUE)
      if (!isTRUE(ok)) return(FALSE)
    }
  }
  TRUE
}

base_and_recommended <- function() {
  ip <- utils::installed.packages(lib.loc = .Library, fields = "Priority")
  rownames(ip)[!is.na(ip[, "Priority"])]
}

compile_estimate <- function(pkg, needs_compilation) {
  if (identical(needs_compilation, "no")) return("installs in seconds")
  past <- past_compile_seconds(pkg)
  if (!is.na(past)) return(sprintf("needs compiling (about %s)", format_duration(past)))
  "needs compiling (a minute or more)"
}

past_compile_seconds <- function(pkg) {
  f <- file.path(gr_state_dir(), "log")
  if (!file.exists(f)) return(NA_real_)
  l <- grep(paste0("\tR: compiled ", pkg, " .* in [0-9]+ s"), readLines(f, warn = FALSE), value = TRUE)
  if (!length(l)) return(NA_real_)
  as.numeric(sub(".* in ([0-9]+) s.*", "\\1", l[length(l)]))
}

format_duration <- function(s)
  if (s < 90) sprintf("%d s", as.integer(round(s))) else sprintf("%d min", as.integer(round(s / 60)))

#' Asks which version to install; remembers "always" answers.
ask_newer <- function(pkg, nix_version, cran_version, needs_compilation) {
  q <- sprintf("%s: %s is ready to install (seconds). CRAN has %s, which %s. Which one?",
               pkg, nix_version, cran_version, compile_estimate(pkg, needs_compilation))
  a <- ask(q, c(sprintf("%s, ready-built", nix_version),
                sprintf("%s from CRAN", cran_version),
                sprintf("Always the ready-built one for %s", pkg),
                sprintf("Always the newest for %s", pkg)), 1L)
  if (a == 3L) set_choice(pkg, "ready-built")
  if (a == 4L) set_choice(pkg, "newest")
  if (a %in% c(1L, 3L)) "nix" else "cran"
}

#' Decides where every package comes from. Returns a data frame of name,
#' source ("nix" or "cran"), attr, version and why. `requested` are the
#' packages asked for; `missing_deps` the packages they need that aren't
#' installed.
plan_install <- function(requested, missing_deps, avail, rows, choices = read_choices(),
                         ask_fn = ask_newer) {
  all <- unique(c(requested, missing_deps))
  cran_v <- function(p) if (p %in% rownames(avail)) avail[p, "Version"] else NA_character_
  needs <- function(p) if (p %in% rownames(avail) && "NeedsCompilation" %in% colnames(avail))
    avail[p, "NeedsCompilation"] else NA_character_
  out <- data.frame(name = all, source = NA_character_, attr = NA_character_,
                    version = NA_character_, why = NA_character_, stringsAsFactors = FALSE)
  for (i in seq_along(all)) {
    p <- all[i]
    r <- rows[rows$name == p, , drop = FALSE]
    nix_v <- if (nrow(r)) r$version[1] else NA_character_
    ready <- nrow(r) && isTRUE(r$ready[1])
    cv <- cran_v(p)
    if (p %in% requested) {
      src <- choose_source(nix_v, ready, cv, choice_for(p, choices))
      why <- switch(src,
        nix = if (is.na(cv)) "ready-built; not on CRAN" else "ready-built, same as or newer than CRAN",
        cran = if (!ready) "not ready-built in Nix" else "newer on CRAN; standing choice: newest",
        ask = NA_character_)
      if (src == "ask") {
        if (unattended() && !is.function(gr_option("ask"))) {
          src <- "nix"
          why <- sprintf("ready-built %s; CRAN has %s (unattended: ready-built)", nix_v, cv)
        } else {
          src <- ask_fn(p, nix_v, cv, needs(p))
          why <- sprintf("asked: %s (ready-built %s, CRAN %s)",
                         if (src == "nix") "ready-built" else "newest", nix_v, cv)
        }
      } else if (src == "nix" && !is.na(cv) && cv != nix_v && choice_for(p, choices) == "ready-built") {
        why <- sprintf("standing choice: ready-built %s (CRAN %s)", nix_v, cv)
      }
    } else {
      # A dependency: ready-built when it is and its version is enough for
      # what's compiled; never a question.
      ok <- ready && meets_requirements(p, nix_v, avail, all)
      src <- if (ok) "nix" else "cran"
      why <- if (ok) "dependency, ready-built" else if (ready) "dependency; ready-built is too old" else "dependency, not ready-built"
    }
    out$source[i] <- src
    out$attr[i] <- if (nrow(r)) r$attr[1] else NA_character_
    out$version[i] <- if (src == "nix") nix_v else cv
    out$why[i] <- why
  }
  out
}

#' Gimbal's install.packages(): same arguments as utils::install.packages.
gimbal_install_packages <- function(pkgs, lib, repos = getOption("repos"), ...) {
  orig <- .gr$orig_install
  lib_given <- !missing(lib)
  dots <- list(...)
  pass <- function(p) {
    if (!length(p)) return(invisible())
    args <- c(list(p), if (lib_given) list(lib = lib), list(repos = repos), dots)
    do.call(orig, args)
  }
  if (missing(pkgs)) return(if (lib_given) orig(lib = lib, repos = repos, ...) else orig(repos = repos, ...))
  if (!bridge_enabled() || identical(dots$type, "binary")) return(pass(pkgs))

  # Files, URLs and repos = NULL: compile as asked, with their libraries.
  local <- is.null(repos) || any(grepl("^(https?|ftp)://", pkgs)) || any(file.exists(pkgs))
  if (local) {
    refs <- ifelse(file.exists(pkgs), paste0("local::", normalizePath(pkgs, mustWork = FALSE)), pkgs)
    refs <- refs[file.exists(pkgs)]
    if (length(refs)) ensure_sysreqs(refs)
    log_line("install (local): ", paste(basename(pkgs), collapse = " "))
    return(pass(pkgs))
  }

  # A renv project, or a library other than the personal one: Nix's copies
  # can't go there, so only the system libraries are added first.
  user_lib <- .libPaths()[1]
  other_lib <- lib_given && !identical(normalizePath(lib[1], mustWork = FALSE), normalizePath(user_lib, mustWork = FALSE))
  if (renv_active() || other_lib) {
    ensure_sysreqs(pkgs)
    log_line("install (", if (renv_active()) "renv project" else paste("library", lib[1]), "): ",
             paste(pkgs, collapse = " "), "; compiled as asked")
    return(pass(pkgs))
  }

  pkgs <- unique(pkgs)
  avail <- dots$available %||% tryCatch(
    utils::available.packages(repos = repos, fields = "NeedsCompilation"),
    error = function(e) NULL)
  if (is.null(avail)) avail <- matrix(character(), 0, 2, dimnames = list(NULL, c("Package", "Version")))

  skip <- base_and_recommended()
  installed <- rownames(utils::installed.packages())
  deps <- if (nrow(avail)) {
    d <- tools::package_dependencies(intersect(pkgs, rownames(avail)), db = avail,
                                     which = c("Depends", "Imports", "LinkingTo"), recursive = TRUE)
    unique(unlist(d))
  } else character()
  missing_deps <- setdiff(deps, c(installed, skip, pkgs))

  rows <- nix_readiness(nix_lookup(c(pkgs, missing_deps)))
  plan <- plan_install(pkgs, missing_deps, avail, rows)
  for (i in seq_len(nrow(plan)))
    log_line("decide ", plan$name[i], " ", plan$version[i] %||% "?", " from ",
             if (plan$source[i] == "nix") "Nix" else "CRAN", ": ", plan$why[i])

  from_nix <- plan[plan$source == "nix", , drop = FALSE]
  to_compile <- plan$name[plan$source == "cran"]
  asked_compile <- intersect(pkgs, to_compile)

  # System libraries for what will be compiled (the packages asked for;
  # pak finds the rest of their tree).
  blocked <- if (length(asked_compile)) ensure_sysreqs_for(asked_compile, to_compile, from_nix$name) else character()
  if (length(blocked)) {
    say("Not installing ", paste(intersect(blocked, pkgs), collapse = ", "),
        ": a system library it needs couldn't be added.")
    asked_compile <- setdiff(asked_compile, blocked)
  }

  if (nrow(from_nix)) {
    say("Installing ready-built: ", paste(sprintf("%s %s", from_nix$name, from_nix$version), collapse = ", "))
    shadowed <- intersect(from_nix$name, rownames(utils::installed.packages(lib.loc = user_lib)))
    if (nix_add(paste0("r:", from_nix$attr))) {
      for (p in shadowed) {
        unlink(file.path(user_lib, p), recursive = TRUE)
        log_line("removed the compiled ", p, " from ", user_lib, " (the ready-built one replaces it)")
      }
      log_line("installed ready-built: ", paste(from_nix$name, from_nix$version, collapse = ", "))
    } else {
      say("Gimbal couldn't add the ready-built packages; compiling them from CRAN instead.")
      log_line("ready-built failed; compiling instead: ", paste(from_nix$name, collapse = " "))
      asked_compile <- union(asked_compile, intersect(from_nix$name, pkgs))
    }
  }

  if (length(asked_compile)) {
    t0 <- Sys.time()
    pass(asked_compile)
    s <- round(as.numeric(difftime(Sys.time(), t0, units = "secs")))
    now <- rownames(utils::installed.packages(lib.loc = user_lib))
    for (p in asked_compile) {
      v <- if (p %in% rownames(avail)) avail[p, "Version"] else ""
      log_line(if (p %in% now) "compiled " else "compile failed: ", p, " ", v,
               if (length(asked_compile) == 1) paste0(" in ", s, " s")
               else paste0(" (with ", paste(setdiff(asked_compile, p), collapse = " "), ", ", s, " s in all)"))
    }
  }
  invisible()
}

#' System libraries for packages about to be compiled: pak looks at the
#' whole tree of `asked`; only rows for packages that will really be
#' compiled count (ready-built ones bring their own).
ensure_sysreqs_for <- function(asked, compiled, ready_built) {
  ensure_sysreqs(asked, ignore = ready_built)
}
