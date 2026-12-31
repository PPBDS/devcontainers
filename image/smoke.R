# R checks for the finished image. Run by smoke.sh as codespace, with the site
# profile active, the way a student's R session starts. Any failure stops the
# build.

ok <- function(...) cat("OK  ", ..., "\n")
loads <- function(pkgs, what) {
  bad <- pkgs[!vapply(pkgs, requireNamespace, logical(1), quietly = TRUE)]
  if (length(bad)) stop(what, " failed to load: ", paste(bad, collapse = ", "))
}
course <- c("techne.tutorials", "openintro.modern")

# R version: a base-image bump must not change the R minor version unnoticed.
v <- getRversion()
stopifnot(v >= "4.6.0", v < "4.7.0")
ok("R", as.character(v))

# Students install from P3M "latest"; the entry must be named CRAN.
r <- getOption("repos")
stopifnot(identical(names(r), "CRAN"), grepl("/latest$", r[["CRAN"]]))
ok("repos", r[["CRAN"]])

# Every package in r-packages.txt, plus what the base image provides.
listed <- trimws(readLines("/tmp/smoke/r-packages.txt"))
listed <- listed[nzchar(listed) & !startsWith(listed, "#")]
loads(c(listed, "pak", "httpgd", "knitr"), "baked package")
ok(length(listed), "listed packages load")

# Course packages, and every package they Suggest (their Suggests lists are
# what students need at tutorial runtime).
loads(c(course, "learnr2"), "course package")
for (p in course) {
  s <- utils::packageDescription(p, fields = "Suggests")
  if (!is.na(s)) {
    sug <- trimws(sub("[(].*", "", strsplit(s, ",")[[1]]))
    loads(sug[nzchar(sug)], paste(p, "Suggests"))
  }
  n <- nrow(learnr2::available_tutorials(package = p))
  if (n == 0) stop("no tutorials found in ", p)
  ok(p, "with", n, "tutorials")
}

# No other tutorial package is installed. (learnr2 ships one tutorial itself.)
extra <- setdiff(unique(learnr2::available_tutorials()$package), c(course, "learnr2"))
if (length(extra)) stop("unexpected tutorial packages: ", paste(extra, collapse = ", "))
ok("tutorial packages:", paste(course, collapse = ", "))

# learnr2 is the development version from GitHub, and classic learnr stays
# out: the Tutorials panel would list its tutorials too.
d <- utils::packageDescription("learnr2")
if (!identical(d$RemoteType, "github")) stop("learnr2 did not come from GitHub")
if (requireNamespace("learnr", quietly = TRUE)) stop("classic learnr is installed")
ok("learnr2", d$Version, "at commit", substr(d$RemoteSha, 1, 7), "; learnr absent")

# Packages removed on purpose (see r-packages.txt) have not come back.
back <- intersect(c("xgboost", "lightgbm", "catboost", "bonsai", "brms", "rstan"),
                  rownames(installed.packages()))
if (length(back)) stop("removed packages are installed again: ", paste(back, collapse = ", "))

# duckdb runs, and is a snapshot binary. A huge duckdb.so means pak compiled
# it from source, which happens when it reaches a live CRAN mirror.
con <- DBI::dbConnect(duckdb::duckdb())
stopifnot(DBI::dbGetQuery(con, "select sum(i) as s from range(101) t(i)")$s == 5050)
DBI::dbDisconnect(con, shutdown = TRUE)
mb <- round(file.size(system.file("libs", "duckdb.so", package = "duckdb")) / 1e6)
if (mb > 300) stop("duckdb.so is ", mb, " MB: compiled from source, not a snapshot binary")
ok("duckdb query; duckdb.so", mb, "MB")

# System libraries really link: geometry, images, and both animation renderers.
suppressPackageStartupMessages({library(sf); library(magick); library(ggplot2); library(gganimate)})
sq <- st_sfc(st_polygon(list(rbind(c(0, 0), c(1, 0), c(1, 1), c(0, 1), c(0, 0)))), crs = 4326)
stopifnot(length(st_sample(sq, 10)) == 10)
f <- tempfile(fileext = ".png")
image_write(image_blank(20, 10, "red"), f)
stopifnot(image_info(image_read(f))$width == 20)
rsvg::rsvg_png(charToRaw('<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><rect width="8" height="8"/></svg>'), f)
stopifnot(file.size(f) > 0)
p <- ggplot(data.frame(x = rep(1:3, 2), y = c(1, 2, 3, 3, 2, 1), t = rep(1:2, each = 3)), aes(x, y)) +
  geom_point() + transition_states(t)
gif <- tempfile(fileext = ".gif")
anim_save(gif, animate(p, nframes = 4, fps = 2, width = 100, height = 100, renderer = gifski_renderer()))
mp4 <- tempfile(fileext = ".mp4")
anim_save(mp4, animate(p, nframes = 4, fps = 2, width = 100, height = 100, renderer = av_renderer()))
stopifnot(file.size(gif) > 0, file.size(mp4) > 0)
ok("sf, magick, rsvg, gganimate (gif and mp4)")

# The installed sess matches the copy bundled in the baked vscode-R extension;
# a mismatch makes the extension prompt "install sess?" in every R terminal.
field <- "Config/vscode-R/source-revision"
ext <- Sys.glob("~/.vscode-remote/extensions/reditorsupport.r-*")
bundled <- grep("/sess/DESCRIPTION$", list.files(ext, "^DESCRIPTION$", recursive = TRUE, full.names = TRUE), value = TRUE)
stopifnot(length(bundled) == 1)
b <- read.dcf(bundled, field)[1, 1]
i <- read.dcf(system.file("DESCRIPTION", package = "sess"), field)[1, 1]
if (!identical(b, i)) stop("installed sess revision ", i, " != bundled ", b)
ok("sess matches the vscode-R bundle")

# The language server can lint and format: lintr and styler are only
# Suggested by languageserver, and without them every R file opens with an
# error.
s <- utils::packageDescription("languageserver", fields = "Suggests")
for (p in c("lintr", "styler")) {
  need <- sub(paste0(".*\\b", p, " *[(]>= *([^)]+)[)].*"), "\\1", gsub("\\s+", " ", s))
  if (identical(need, gsub("\\s+", " ", s))) stop("languageserver no longer names a version of ", p)
  if (packageVersion(p) < need) stop(p, " ", packageVersion(p), " is older than languageserver needs (", need, ")")
  ok(p, as.character(packageVersion(p)), "meets languageserver's", need)
}

# A student can install into the site library.
# The probe package must not already be in the image, or removing it would
# break whatever depends on it.
probe <- "fortunes"
if (probe %in% rownames(installed.packages())) stop(probe, " is already installed; pick another probe")
install.packages(probe, repos = "https://cloud.r-project.org", quiet = TRUE)
stopifnot(requireNamespace(probe, quietly = TRUE))
remove.packages(probe)
ok("codespace can install packages")

# pak reports no missing system package for V8 (the libnode-dev stand-in).
stopifnot(requireNamespace("V8", quietly = TRUE))
msg <- system2(file.path(R.home("bin"), "Rscript"), c("-e", shQuote('pak::pkg_install("V8", upgrade = FALSE)')),
               stdout = TRUE, stderr = TRUE)
if (any(grepl("libnode|system package", msg))) stop("pak asks for a system package: ", paste(msg, collapse = " | "))
unlink("~/.cache/R/pkgcache", recursive = TRUE)
ok("pak installs V8 without asking for system packages")

# Every installed package has its run-time dependencies. (LinkingTo is
# needed only to compile, and these are binaries.)
ip <- installed.packages()
deps <- tools::package_dependencies(rownames(ip), db = ip, which = c("Depends", "Imports"))
missing <- setdiff(unlist(deps), rownames(ip))
if (length(missing)) stop("missing dependencies: ", paste(missing, collapse = ", "))
ok("no installed package is missing a dependency")
