# Knit the event-study HTML report into reports/.
# Requires network access for Yahoo Finance price pulls (first full run is slow).
#
# Usage (from repo root):
#   Rscript reports/render_report.R

root <- if (file.exists("R/project_paths.R")) {
  normalizePath(".", winslash = "/", mustWork = TRUE)
} else if (file.exists("../R/project_paths.R")) {
  normalizePath("..", winslash = "/", mustWork = TRUE)
} else {
  stop("Run from the project root.")
}

setwd(root)

if (!requireNamespace("rmarkdown", quietly = TRUE)) {
  stop("Install rmarkdown first: install.packages(\"rmarkdown\")")
}

outfile <- rmarkdown::render(
  input = file.path(root, "reports", "event_study.Rmd"),
  output_file = "event_study.html",
  output_dir = file.path(root, "reports"),
  quiet = FALSE
)

message("Wrote: ", outfile)
