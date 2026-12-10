# System libraries for what gets compiled: pak's system-requirements
# database (Ubuntu names) -> Gimbal's translation tables -> the profile.

# Names the build tools in Gimbal's R already provide.
provided_debs <- c("make", "cmake", "pkg-config", "gcc", "g++", "gfortran",
                   "build-essential", "libtool", "automake", "autoconf")

#' pak, from Gimbal's private copy (gimbalr.pak_lib) or the person's own.
gr_pak <- function() {
  if ("pak" %in% loadedNamespaces()) return(asNamespace("pak"))
  lib <- gr_option("pak_lib")
  ns <- tryCatch(loadNamespace("pak", lib.loc = c(lib, .libPaths())), error = function(e) NULL)
  ns
}

#' Ubuntu packages these refs (package names, github::, local::) need:
#' a data frame of deb, sysreq (pak's short name, like "gdal") and
#' required_by (R packages), or NULL when pak can't tell.
sysreqs_for <- function(refs) {
  if (!length(refs)) return(empty_sysreqs())
  pak <- gr_pak()
  if (is.null(pak)) {
    log_line("sysreqs: pak isn't available; compiling without looking up libraries")
    return(NULL)
  }
  platform <- gr_option("platform", "ubuntu-24.04")
  # pak works in a child R, which looks for pak on the library paths.
  lib <- gr_option("pak_lib")
  old <- .libPaths()
  if (!is.null(lib) && dir.exists(lib)) {
    .libPaths(c(old, lib))
    on.exit(.libPaths(old), add = TRUE)
  }
  s <- tryCatch(
    suppressMessages(pak$pkg_sysreqs(refs, upgrade = FALSE, sysreqs_platform = platform)),
    error = function(e) {
      log_line("sysreqs: pak couldn't look up ", paste(refs, collapse = " "), ": ", conditionMessage(e))
      NULL
    })
  if (is.null(s)) return(NULL)
  sysreqs_table(s$packages)
}

empty_sysreqs <- function()
  data.frame(deb = character(), sysreq = character(), required_by = character(),
             stringsAsFactors = FALSE)

#' pak rules with no Ubuntu package (an install script instead), and the
#' Ubuntu packages that provide the same, which Gimbal's tables translate.
rule_debs <- list(rust = c("rustc", "cargo"), chrome = "chromium")

#' pak's packages table -> one row per Ubuntu package. Pure, for tests.
sysreqs_table <- function(p) {
  if (is.null(p) || !nrow(p)) return(empty_sysreqs())
  rows <- lapply(seq_len(nrow(p)), function(i) {
    debs <- unlist(p$system_packages[[i]])
    if (!length(debs)) debs <- rule_debs[[p$sysreq[[i]]]]
    if (!length(debs)) return(NULL)
    data.frame(deb = debs, sysreq = p$sysreq[[i]],
               required_by = paste(unlist(p$packages[[i]]), collapse = " "),
               stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, rows)
  if (is.null(out)) empty_sysreqs() else out
}

#' Splits needed Ubuntu names into what to add, what's already there and
#' what nothing translates. Pure, for tests.
plan_sysreqs <- function(table, known, have) {
  table <- table[!table$deb %in% provided_debs, , drop = FALSE]
  list(add = unique(table$deb[table$deb %in% known & !table$deb %in% have]),
       unknown = table[!table$deb %in% known, , drop = FALSE],
       table = table)
}

#' Make sure the profile has the system libraries for `refs` before they're
#' compiled. Interactive: asks, with the download size. Unattended: adds
#' them. Returns the R packages that can't be compiled (an untranslated or
#' declined library), so the caller leaves them out.
ensure_sysreqs <- function(refs, ignore = character()) {
  table <- drop_required_by(sysreqs_for(refs), ignore)
  if (is.null(table) || !nrow(table)) return(character())
  p <- plan_sysreqs(table, known_debs(), profile_debs())
  blocked <- character()
  if (nrow(p$unknown)) {
    for (i in seq_len(nrow(p$unknown))) {
      u <- p$unknown[i, ]
      say("Gimbal can't add the system library ", u$deb, " (", u$sysreq, "), which ",
          u$required_by, " needs. It's noted for Gimbal's next update.")
      log_line("sysreqs: no translation for ", u$deb, " (", u$sysreq, "), needed by ", u$required_by)
      log_untranslated(u$deb, u$required_by)
      blocked <- c(blocked, strsplit(u$required_by, " ", fixed = TRUE)[[1]])
    }
  }
  if (!length(p$add)) return(unique(blocked))
  items <- paste0("deb:", p$add)
  names_shown <- unique(p$table$sysreq[p$table$deb %in% p$add])
  who <- unique(unlist(strsplit(p$table$required_by[p$table$deb %in% p$add], " ")))
  if (!unattended() || is.function(gr_option("ask"))) {
    plan <- nix_plan(items)
    size <- if (plan$ok && plan$mib > 0) sprintf(", about %s to download", format_mib(plan$mib)) else ""
    q <- sprintf("%s %s %s%s. Install %s?",
                 paste(who, collapse = ", "), if (length(who) == 1) "needs" else "need",
                 and_list(names_shown), size, if (length(names_shown) == 1) "it" else "them")
    if (!ask_yes(q)) {
      log_line("sysreqs: declined ", paste(p$add, collapse = " "), " for ", paste(who, collapse = " "))
      return(unique(c(blocked, who)))
    }
  }
  say("Adding system libraries: ", and_list(names_shown), "...")
  if (!nix_add(items)) {
    say("Gimbal couldn't add ", and_list(names_shown), "; ", paste(who, collapse = ", "),
        " may fail to compile.")
    log_line("sysreqs: adding failed: ", paste(p$add, collapse = " "))
    return(unique(blocked))
  }
  log_line("sysreqs: added ", paste(p$add, collapse = " "), " for ", paste(who, collapse = " "),
           if (unattended()) " (unattended)" else "")
  unique(blocked)
}

#' Leaves out what only `ignore` (ready-built packages) needs. Pure.
drop_required_by <- function(table, ignore) {
  if (is.null(table) || !nrow(table) || !length(ignore)) return(table)
  keep <- vapply(strsplit(table$required_by, " ", fixed = TRUE),
                 function(w) paste(setdiff(w, ignore), collapse = " "), character(1))
  table$required_by <- keep
  table[nzchar(keep), , drop = FALSE]
}

format_mib <- function(mib)
  if (mib >= 1024) sprintf("%.1f GB", mib / 1024) else sprintf("%.0f MB", max(1, mib))

and_list <- function(x) {
  x <- unique(x)
  if (length(x) <= 1) return(paste(x, collapse = ""))
  paste(paste(x[-length(x)], collapse = ", "), "and", x[length(x)])
}
