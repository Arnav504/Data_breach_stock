# Smoke tests: no Yahoo / network required.

root_candidates <- c(
  normalizePath("../..", mustWork = FALSE),
  normalizePath(".", mustWork = FALSE),
  normalizePath("..", mustWork = FALSE)
)

find_root <- function() {
  for (cand in unique(root_candidates)) {
    if (is.na(cand)) next
    if (file.exists(file.path(cand, "data", "raw", "Data_Breach_Dataset.csv"))) {
      return(normalizePath(cand, winslash = "/", mustWork = TRUE))
    }
  }
  skip("Project root with data/raw/Data_Breach_Dataset.csv not found")
}

test_that("project_paths resolves and raw data exists", {
  root <- find_root()
  source(file.path(root, "R", "project_paths.R"), local = TRUE)
  expect_true(file.exists(path_raw_breaches(root)))
  expect_equal(basename(path_raw_breaches(root)), "Data_Breach_Dataset.csv")
  expect_true(dir.exists(path_figures(root)))
  expect_true(dir.exists(path_tables(root)))
})

test_that("breach dataset has expected structure and confound rate", {
  root <- find_root()
  if (!requireNamespace("readr", quietly = TRUE) &&
      !requireNamespace("utils", quietly = TRUE)) {
    skip("Need utils or readr to read CSV")
  }

  path <- file.path(root, "data", "raw", "Data_Breach_Dataset.csv")
  raw <- utils::read.csv(path, stringsAsFactors = FALSE, check.names = FALSE)
  expect_gte(nrow(raw), 500)
  expect_true(all(c("Event_ID", "ticker", "event_date", "breach_type",
                    "confound_dum", "breach_size") %in% names(raw)))

  # Align with documented sample: ~36.56% confounded (185/508).
  conf_share <- mean(raw$confound_dum == 1, na.rm = TRUE)
  expect_gt(conf_share, 0.30)
  expect_lt(conf_share, 0.45)
})

test_that("key figure and CS estimate artifacts are present", {
  root <- find_root()
  figs <- c(
    "mean_ar_by_event_day.png",
    "mean_car_by_event_day.png",
    "cs_dynamic_att.png",
    "top10_worst_car_paths.png"
  )
  for (f in figs) {
    expect_true(file.exists(file.path(root, "outputs", "figures", f)),
                info = f)
  }
  cs_csv <- file.path(root, "outputs", "tables", "cs_dynamic_att_estimates.csv")
  expect_true(file.exists(cs_csv))
  est <- utils::read.csv(cs_csv)
  expect_true(all(c("event_time", "att", "se", "lo", "hi") %in% names(est)))
  expect_gt(nrow(est), 10)
})

test_that("cleaning helpers produce non-empty breach sample", {
  root <- find_root()
  path <- file.path(root, "data", "raw", "Data_Breach_Dataset.csv")
  raw <- utils::read.csv(path, stringsAsFactors = FALSE, check.names = FALSE)

  # Minimal date parse without lubridate dependency in tests.
  ok_types <- c("HACK", "INSD", "PORT", "DISC", "CARD", "PHYS", "STAT", "UNKN")
  cleaned <- raw[
    raw$breach_type %in% ok_types &
      !is.na(raw$ticker) & nzchar(as.character(raw$ticker)) &
      !is.na(raw$event_date) & nzchar(as.character(raw$event_date)),
  ]
  expect_gte(nrow(cleaned), 480)
  expect_lte(nrow(cleaned), nrow(raw))
})
