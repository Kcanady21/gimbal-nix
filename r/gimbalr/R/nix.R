# What R's Nix snapshot has, and the gimbal-r command that changes the
# person's R profile.

.gr <- new.env(parent = emptyenv())

#' The snapshot's R packages: a data frame of name (as on CRAN), attr
#' (the rPackages name), version and repo, from the index Gimbal's R
#' ships (gimbalr.index, tab-separated, made from nixpkgs' package lists).
nix_index <- function(file = gr_option("index")) {
  if (!is.null(.gr$index) && identical(.gr$index_file, file)) return(.gr$index)
  idx <- if (is.null(file) || !file.exists(file)) {
    data.frame(name = character(), attr = character(), version = character(),
               repo = character(), stringsAsFactors = FALSE)
  } else {
    utils::read.delim(file, header = FALSE, col.names = c("name", "attr", "version", "repo"),
                      colClasses = "character", quote = "", comment.char = "")
  }
  .gr$index <- idx
  .gr$index_file <- file
  idx
}

#' The rows of the index for these package names (NA rows where missing).
nix_lookup <- function(pkgs, index = nix_index()) {
  i <- match(pkgs, index$name)
  out <- index[i, , drop = FALSE]
  out$name <- pkgs
  rownames(out) <- NULL
  out
}

gr_cli <- function(args, quiet = FALSE) {
  cli <- gr_option("cli", "gimbal-r")
  out <- suppressWarnings(system2(cli, args, stdout = TRUE, stderr = if (quiet) FALSE else ""))
  status <- attr(out, "status") %||% 0L
  structure(out, status = status)
}

#' Is a store path ready without building: in this computer's store, or in
#' the NixOS binary cache?
store_path_ready <- function(path, cache = gr_option("cache", "https://cache.nixos.org")) {
  if (!nzchar(path)) return(FALSE)
  if (dir.exists(path) || file.exists(path)) return(TRUE)
  hash <- sub("-.*$", "", basename(path))
  h <- tryCatch(curlGetHeaders(paste0(cache, "/", hash, ".narinfo")), error = function(e) NULL)
  !is.null(h) && identical(attr(h, "status"), 200L)
}

#' For index rows: is each package ready-built right now? Adds `path` and
#' `ready` (TRUE / FALSE; FALSE also when Nix can't evaluate it).
nix_readiness <- function(rows, check = store_path_ready) {
  rows$path <- NA_character_
  rows$ready <- FALSE
  have <- which(!is.na(rows$attr))
  if (!length(have)) return(rows)
  out <- gr_cli(c("r-paths", rows$attr[have]), quiet = TRUE)
  if (!identical(attr(out, "status"), 0L)) return(rows)
  parts <- strsplit(out[nzchar(out)], "\t", fixed = TRUE)
  info <- do.call(rbind, lapply(parts, function(p) c(p, rep("", 4))[1:4]))
  if (is.null(info)) return(rows)
  for (k in seq_len(nrow(info))) {
    j <- have[rows$attr[have] == info[k, 1]]
    if (!length(j) || info[k, 4] != "ok") next
    rows$path[j] <- info[k, 3]
    rows$version[j] <- info[k, 2] %||% rows$version[j]
    rows$ready[j] <- check(info[k, 3])
  }
  rows
}

#' What adding these items would download (MiB) and build.
nix_plan <- function(items) {
  out <- gr_cli(c("plan", items), quiet = TRUE)
  fetch <- grep("^fetch ", out, value = TRUE)
  mib <- if (length(fetch)) as.numeric(strsplit(fetch[1], " ")[[1]][3]) else 0
  list(ok = identical(attr(out, "status"), 0L),
       mib = mib,
       build = sub("^build ", "", grep("^build ", out, value = TRUE)),
       error = sub("^error ", "", grep("^error ", out, value = TRUE)))
}

#' Add items (`deb:NAME`, `r:NAME`, or a nixpkgs library) to the profile,
#' then make the running session see its R packages. TRUE on success.
nix_add <- function(items, refresh = !renv_active()) {
  if (!length(items)) return(TRUE)
  out <- gr_cli(c("add", items))
  ok <- identical(attr(out, "status"), 0L)
  # Not inside a renv project: its library paths are renv's.
  if (ok && refresh) refresh_libpaths()
  ok
}

#' .libPaths() with the profile's library at its current generation: the
#' profile moves to a new store path on every change, and .libPaths()
#' holds resolved paths. Pure, for tests: takes the current paths.
libpaths_with_profile <- function(current, site, site_real) {
  current <- current[!grepl("-gimbal-r-profile/library$", current)]
  current <- current[current != site]
  base <- c(.Library, .Library.site)
  user <- current[!current %in% base]
  unique(c(user, if (!is.na(site_real)) site_real))
}

refresh_libpaths <- function() {
  site <- file.path(gr_profile(), "library")
  real <- if (dir.exists(site)) normalizePath(site) else NA_character_
  # R keeps the site library it found at start in .Library.site and adds
  # it back on every .libPaths() call: point it at the new generation too.
  old <- grepl("-gimbal-r-profile/library$", .Library.site)
  if (any(old) || (!is.na(real) && !real %in% .Library.site)) {
    new <- unique(c(.Library.site[!old], if (!is.na(real)) real))
    env <- baseenv()
    locked <- bindingIsLocked(".Library.site", env)
    if (locked) unlockBinding(".Library.site", env)
    assign(".Library.site", new, envir = env)
    if (locked) lockBinding(".Library.site", env)
  }
  .libPaths(libpaths_with_profile(.libPaths(), site, real))
  invisible(.libPaths())
}

#' The Debian names Gimbal can translate (gimbalr.debs, one per line).
known_debs <- function(file = gr_option("debs")) {
  if (!is.null(.gr$debs) && identical(.gr$debs_file, file)) return(.gr$debs)
  d <- if (!is.null(file) && file.exists(file)) readLines(file) else character()
  .gr$debs <- d
  .gr$debs_file <- file
  d
}

#' The Debian names already in the profile.
profile_debs <- function() {
  f <- file.path(gr_state_dir(), "debs")
  if (file.exists(f)) readLines(f) else character()
}
