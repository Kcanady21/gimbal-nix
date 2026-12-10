# Turning the bridge on for a session: Gimbal's R calls activate() from
# its Rprofile.site, never from anyone's scripts.

replace_binding <- function(name, value, env) {
  if (!exists(name, envir = env, inherits = FALSE)) return(invisible(FALSE))
  locked <- bindingIsLocked(name, env)
  if (locked) unlockBinding(name, env)
  assign(name, value, envir = env)
  if (locked) lockBinding(name, env)
  invisible(TRUE)
}

#' The install.packages() R sees: same first arguments as utils's.
make_install_packages <- function() {
  f <- function(pkgs, lib, repos = getOption("repos"), ...) NULL
  environment(f) <- asNamespace("gimbalr")
  # missing(lib) must stay missing on the way through.
  body(f) <- quote(if (missing(lib)) gimbal_install_packages(pkgs, repos = repos, ...)
                   else gimbal_install_packages(pkgs, lib, repos = repos, ...))
  f
}

trace_quietly <- function(what, ns, tracer = NULL, exit = NULL) {
  if (!exists(what, envir = ns, inherits = FALSE)) return(invisible(FALSE))
  args <- list(what, where = ns, print = FALSE)
  if (!is.null(tracer)) args$tracer <- tracer
  if (!is.null(exit)) args$exit <- exit
  # quote = TRUE: the tracer is code to run in the traced call, not now.
  ok <- tryCatch({ suppressMessages(do.call(trace, args, quote = TRUE)); TRUE }, error = function(e) FALSE)
  invisible(ok)
}

hook_renv <- function(...) {
  ns <- asNamespace("renv")
  trace_quietly("restore", ns, tracer = quote(gimbalr:::renv_before_restore(environment())),
                exit = quote(gimbalr:::renv_make_writable(environment())))
  for (f in c("init", "hydrate", "activate"))
    trace_quietly(f, ns, exit = quote(gimbalr:::renv_make_writable(environment())))
  trace_quietly("install", ns, tracer = quote(gimbalr:::renv_before_install(environment())),
                exit = quote(gimbalr:::renv_after_install(environment())))
}

hook_pak <- function(...) {
  ns <- asNamespace("pak")
  for (f in c("pkg_install", "pak"))
    trace_quietly(f, ns, tracer = quote(gimbalr:::pak_before_install(environment())))
}

hook_remotes <- function(...) {
  ns <- asNamespace("remotes")
  if (exists("install_version", envir = ns, inherits = FALSE) && is.null(.gr$orig_install_version)) {
    .gr$orig_install_version <- get("install_version", envir = ns)
    replace_binding("install_version", wrap_install_version(.gr$orig_install_version), ns)
    if ("package:remotes" %in% search())
      replace_binding("install_version", get("install_version", envir = ns), as.environment("package:remotes"))
  }
}

when_loaded <- function(pkg, fn) {
  setHook(packageEvent(pkg, "onLoad"), fn)
  if (pkg %in% loadedNamespaces()) fn()
}

#' Turn the bridge on for this session (Rprofile.site does it).
activate <- function() {
  if (isTRUE(.gr$active)) return(invisible(TRUE))
  .gr$offered <- list()
  if (!renv_active()) .gr$general_lib <- .libPaths()[1]
  utils_ns <- asNamespace("utils")
  .gr$orig_install <- get("install.packages", envir = utils_ns)
  ours <- make_install_packages()
  replace_binding("install.packages", ours, utils_ns)
  if ("package:utils" %in% search())
    replace_binding("install.packages", ours, as.environment("package:utils"))
  when_loaded("renv", hook_renv)
  when_loaded("pak", hook_pak)
  when_loaded("remotes", hook_remotes)
  # The offer to repair packages whose library moved (on_load_error) is
  # registered by Rprofile.site itself: R takes global handlers only from
  # code with no handler around it.
  .gr$active <- TRUE
  invisible(TRUE)
}

#' Turn it off for this session: install.packages() is plain R's again.
deactivate <- function() {
  if (!isTRUE(.gr$active)) return(invisible(FALSE))
  utils_ns <- asNamespace("utils")
  replace_binding("install.packages", .gr$orig_install, utils_ns)
  if ("package:utils" %in% search())
    replace_binding("install.packages", .gr$orig_install, as.environment("package:utils"))
  if ("renv" %in% loadedNamespaces()) for (f in c("restore", "install", "init", "hydrate", "activate"))
    try(untrace(f, where = asNamespace("renv")), silent = TRUE)
  if ("pak" %in% loadedNamespaces()) for (f in c("pkg_install", "pak"))
    try(untrace(f, where = asNamespace("pak")), silent = TRUE)
  if (!is.null(.gr$orig_install_version) && "remotes" %in% loadedNamespaces())
    replace_binding("install_version", .gr$orig_install_version, asNamespace("remotes"))
  .gr$active <- FALSE
  invisible(TRUE)
}
