# Where things are, the person's choices, and the log.
#
# Gimbal's R tells the package where its files are through options set in
# Rprofile.site (gimbalr.cli, gimbalr.index, gimbalr.debs, gimbalr.pak_lib,
# gimbalr.ldso); nothing here knows gimbal-nix's layout.

gr_option <- function(name, default = NULL) getOption(paste0("gimbalr.", name), default)

gr_home <- function() Sys.getenv("HOME")

gr_state_dir <- function() file.path(gr_home(), ".local", "state", "gimbal-r")
gr_profile <- function() file.path(gr_state_dir(), "profile")
gr_config_dir <- function() file.path(gr_home(), ".config", "gimbal-r")
gr_choices_file <- function() file.path(gr_config_dir(), "bridge.dcf")

# The choices file, a DCF record (`Key: value` lines):
#   Bridge: on | off              the whole bridge
#   Newer: ask | ready-built | newest
#                                 when CRAN is newer than the ready-built
#   Package-<name>: ready-built | newest
read_choices <- function(file = gr_choices_file()) {
  if (!file.exists(file)) return(list())
  d <- tryCatch(read.dcf(file), error = function(e) NULL)
  if (is.null(d) || nrow(d) == 0) return(list())
  as.list(stats::setNames(as.character(d[1, ]), colnames(d)))
}

write_choices <- function(choices, file = gr_choices_file()) {
  dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
  choices <- choices[!vapply(choices, is.null, logical(1))]
  m <- matrix(unlist(choices), nrow = 1, dimnames = list(NULL, names(choices)))
  tmp <- tempfile(tmpdir = dirname(file))
  write.dcf(m, tmp)
  file.rename(tmp, file)
}

#' Is the bridge on? GIMBAL_R_BRIDGE=off (or 0) turns it off for one run.
bridge_enabled <- function(choices = read_choices()) {
  env <- tolower(Sys.getenv("GIMBAL_R_BRIDGE"))
  if (env %in% c("off", "0", "false", "no")) return(FALSE)
  if (env %in% c("on", "1", "true", "yes")) return(TRUE)
  !identical(tolower(choices$Bridge %||% "on"), "off")
}

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0 || identical(a, "")) b else a

#' The standing choice for one package: "ready-built", "newest" or "ask".
choice_for <- function(pkg, choices = read_choices()) {
  v <- choices[[paste0("Package-", pkg)]] %||% choices$Newer %||% "ask"
  if (v %in% c("ready-built", "newest", "ask")) v else "ask"
}

#' The bridge's settings.
#'
#' `bridge_settings()` shows them. `bridge_settings(bridge = FALSE)` turns
#' the bridge off: install.packages() then behaves as plain R's.
#' `newer` is what to do when CRAN has a newer version than the
#' ready-built one, for every package without its own choice: "ask",
#' "ready-built" or "newest".
bridge_settings <- function(bridge = NULL, newer = NULL) {
  ch <- read_choices()
  if (!is.null(bridge)) ch$Bridge <- if (isTRUE(bridge)) "on" else "off"
  if (!is.null(newer)) {
    newer <- match.arg(newer, c("ask", "ready-built", "newest"))
    ch$Newer <- newer
  }
  if (!is.null(bridge) || !is.null(newer)) {
    write_choices(ch)
    log_line("settings: ", paste(names(ch), unlist(ch), sep = "=", collapse = " "))
  }
  message("Bridge: ", if (bridge_enabled(ch)) "on" else "off",
          "; when CRAN is newer: ", ch$Newer %||% "ask")
  own <- grep("^Package-", names(ch), value = TRUE)
  for (k in own) message("  ", sub("^Package-", "", k), ": ", ch[[k]])
  invisible(ch)
}

#' Remember what to do for one package when CRAN is newer than the
#' ready-built one: "ready-built", "newest", or "ask" (forget the choice).
set_choice <- function(pkg, choice = c("ask", "ready-built", "newest")) {
  choice <- match.arg(choice)
  ch <- read_choices()
  key <- paste0("Package-", pkg)
  ch[[key]] <- if (choice == "ask") NULL else choice
  write_choices(ch)
  log_line("choice: ", pkg, " = ", choice)
  invisible(choice)
}

#' One line in ~/.local/state/gimbal-r/log, which gimbal-r writes to too.
log_line <- function(...) {
  f <- file.path(gr_state_dir(), "log")
  dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
  line <- paste0(format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), "\tR: ",
                 gsub("[\t\n]", " ", paste0(...)))
  try(cat(line, "\n", sep = "", file = f, append = TRUE), silent = TRUE)
  invisible(line)
}

#' Debian names nothing translates, for the weekly check (Phase 3).
log_untranslated <- function(names, wanted_by) {
  f <- file.path(gr_state_dir(), "untranslated")
  dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
  try(cat(paste0(format(Sys.time(), "%Y-%m-%d"), "\t", names, "\t", wanted_by, "\n"),
          sep = "", file = f, append = TRUE), silent = TRUE)
}

say <- function(...) message(...)

#' Unattended means no one to ask: Rscript, batch jobs, workers.
unattended <- function() !interactive()

#' Ask a question with numbered answers; returns the chosen index, or
#' `default` when there's no answer. Tests and scripted checks set
#' options(gimbalr.ask = function(question, answers) index).
ask <- function(question, answers, default = 1L) {
  f <- gr_option("ask")
  if (is.function(f)) return(as.integer(f(question, answers)))
  if (unattended()) return(default)
  message(question)
  for (i in seq_along(answers)) message(sprintf("  %d: %s", i, answers[i]))
  repeat {
    a <- trimws(readline(sprintf("Selection [%d]: ", default)))
    if (a == "") return(default)
    n <- suppressWarnings(as.integer(a))
    if (!is.na(n) && n >= 1 && n <= length(answers)) return(n)
  }
}

ask_yes <- function(question, default = TRUE) {
  ask(question, if (default) c("Yes", "No") else c("No", "Yes"), 1L) ==
    (if (default) 1L else 2L)
}
