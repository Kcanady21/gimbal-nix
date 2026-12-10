# The weekly R check: every Ubuntu package name CRAN asks for (pak's
# system-requirements database, refreshed), and those Gimbal's tables don't
# translate, written as "name<TAB>what asks for it" to the file named.
out <- commandArgs(TRUE)[1]
pak <- gimbalr:::gr_pak()
if (is.null(pak)) stop("pak isn't there")
lib <- getOption("gimbalr.pak_lib")
.libPaths(c(.libPaths(), lib))
platform <- getOption("gimbalr.platform", "ubuntu-24.04")
invisible(suppressMessages(pak$sysreqs_db_update()))
db <- pak$sysreqs_db_list(sysreqs_platform = platform)
rows <- do.call(rbind, lapply(seq_len(nrow(db)), function(i) {
  p <- unlist(db$packages[[i]])
  if (!length(p)) return(NULL)
  data.frame(deb = p, rule = db$name[[i]], stringsAsFactors = FALSE)
}))
names <- sort(unique(rows$deb))
known <- gimbalr:::known_debs()
unknown <- setdiff(names, known)
for_each <- vapply(unknown, function(n) paste(sort(unique(rows$rule[rows$deb == n])), collapse = ", "), "")
writeLines(if (length(unknown)) paste(unknown, for_each, sep = "\t") else character(), out)
cat(nrow(db), "rules,", length(names), "Ubuntu names,", length(names) - length(unknown),
    "translate,", length(unknown), "don't\n")
# Rules with no Ubuntu package that the bridge has nothing for either.
bare <- db$name[vapply(db$packages, function(p) !length(unlist(p)), TRUE)]
unmapped <- setdiff(bare, names(gimbalr:::rule_debs))
writeLines(unmapped, paste0(out, ".rules"))
cat(length(bare), "rules without an Ubuntu package;", length(unmapped), "the bridge has nothing for:",
    paste(unmapped, collapse = " "), "\n")
