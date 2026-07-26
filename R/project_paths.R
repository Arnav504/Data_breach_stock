# Resolve project root and standard output paths (relative, portable).
# Works when the session working directory is the repo root or scripts/.

project_root <- function() {
  candidates <- c(
    getwd(),
    normalizePath("..", mustWork = FALSE),
    normalizePath("../..", mustWork = FALSE)
  )
  for (cand in unique(candidates)) {
    if (is.na(cand) || !nzchar(cand)) next
    marker <- file.path(cand, "data", "raw", "Data_Breach_Dataset.csv")
    if (file.exists(marker)) {
      return(normalizePath(cand, winslash = "/", mustWork = TRUE))
    }
  }
  stop(
    "Cannot find project root. Open the repo (or setwd to it) so that ",
    "data/raw/Data_Breach_Dataset.csv is reachable."
  )
}

path_raw_breaches <- function(root = project_root()) {
  file.path(root, "data", "raw", "Data_Breach_Dataset.csv")
}

path_figures <- function(root = project_root()) {
  file.path(root, "outputs", "figures")
}

path_tables <- function(root = project_root()) {
  file.path(root, "outputs", "tables")
}

path_models <- function(root = project_root()) {
  file.path(root, "outputs", "models")
}

path_processed <- function(root = project_root()) {
  file.path(root, "data", "processed")
}

ensure_output_dirs <- function(root = project_root()) {
  dirs <- c(
    path_figures(root),
    path_tables(root),
    path_models(root),
    path_processed(root)
  )
  for (d in dirs) dir.create(d, recursive = TRUE, showWarnings = FALSE)
  invisible(dirs)
}
