# Every test runs in a scratch HOME, never the person's own.
scratch_home <- function(env = parent.frame()) {
  h <- withr::local_tempdir(.local_envir = env)
  withr::local_envvar(c(HOME = h, GIMBAL_R_BRIDGE = ""), .local_envir = env)
  h
}
avail_matrix <- function(...) {
  rows <- list(...)
  get <- function(r, k, d = NA_character_) if (is.null(r[[k]])) d else r[[k]]
  m <- do.call(rbind, lapply(rows, function(r) c(Package = r[["Package"]], Version = r[["Version"]],
    Depends = get(r, "Depends"), Imports = get(r, "Imports"),
    LinkingTo = get(r, "LinkingTo"), NeedsCompilation = get(r, "NeedsCompilation", "yes"))))
  rownames(m) <- m[, "Package"]
  m
}
