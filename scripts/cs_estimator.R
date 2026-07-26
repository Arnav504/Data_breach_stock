# Callaway–Sant’Anna dynamic ATT around data-breach disclosures.
# Final specification (formerly "Version 2"):
#   - Outcome: cumulative simple returns over a short event window
#   - Never-treated control: S&P 500 path on the same trading days
#   - Doubly robust att_gt with pre_mom + log_size covariates
#   - Normalized log(breach_size) weights
#
# Run from the repository root:
#   source("scripts/cs_estimator.R")
#
# Exploratory Version 1 is archived at:
#   scripts/archive/cs_estimator_v1_v2_combined.R

root <- if (file.exists("R/project_paths.R")) {
  normalizePath(".", winslash = "/", mustWork = TRUE)
} else if (file.exists("../R/project_paths.R")) {
  normalizePath("..", winslash = "/", mustWork = TRUE)
} else {
  stop("Run from the project root (or scripts/) so R/project_paths.R is found.")
}
source(file.path(root, "R", "project_paths.R"))
root <- project_root()
ensure_output_dirs(root)

library(tidyverse)
library(tidyquant)
library(lubridate)
library(did)

set.seed(42)

breaches_raw <- read_csv(path_raw_breaches(root), show_col_types = FALSE)

breaches <- breaches_raw %>%
  mutate(event_date = dmy(event_date)) %>%
  filter(
    breach_type %in% c("INSD", "PORT", "DISC", "CARD", "STAT", "UNKN"),
    confound_dum == 0,
    !is.na(ticker),
    !is.na(event_date)
  ) %>%
  distinct(Event_ID, .keep_all = TRUE)

cat("Clean breach events:", nrow(breaches), "\n")

hist_pad   <- 400
window_pad <- 25
date_min <- min(breaches$event_date) - hist_pad
date_max <- max(breaches$event_date) + window_pad

sp500_px <- tq_get("^GSPC", from = date_min, to = date_max, get = "stock.prices") %>%
  select(trade_date = date, adjusted) %>%
  arrange(trade_date)

sp500 <- sp500_px %>%
  mutate(ret_mkt = adjusted / lag(adjusted) - 1) %>%
  filter(!is.na(ret_mkt))

tickers <- unique(breaches$ticker)
cat("Pulling firm prices for", length(tickers), "tickers...\n")

firm_px <- tq_get(tickers, from = date_min, to = date_max, get = "stock.prices") %>%
  select(ticker = symbol, trade_date = date, adjusted, volume)

firm_rets <- firm_px %>%
  group_by(ticker) %>%
  arrange(trade_date, .by_group = TRUE) %>%
  mutate(ret_firm = adjusted / lag(adjusted) - 1) %>%
  ungroup() %>%
  filter(!is.na(ret_firm))

compute_covars_firm <- function(tkr, ev_date) {
  s <- firm_rets %>% filter(ticker == tkr, trade_date < ev_date) %>%
    arrange(trade_date)
  if (nrow(s) < 60) return(tibble(pre_vol = NA, pre_mom = NA, log_size = NA))
  est <- s %>% slice_tail(n = 250) %>% slice_head(n = 220)
  if (nrow(est) < 60) return(tibble(pre_vol = NA, pre_mom = NA, log_size = NA))
  last_row <- s %>% slice_tail(n = 1)
  tibble(
    pre_vol  = sd(est$ret_firm, na.rm = TRUE),
    pre_mom  = sum(est$ret_firm, na.rm = TRUE),
    log_size = log(last_row$adjusted)
  )
}

compute_covars_mkt <- function(ev_date) {
  s <- sp500 %>% filter(trade_date < ev_date) %>% arrange(trade_date)
  if (nrow(s) < 60) return(tibble(pre_vol = NA, pre_mom = NA, log_size = NA))
  est <- s %>% slice_tail(n = 250) %>% slice_head(n = 220)
  last_row <- s %>% slice_tail(n = 1)
  tibble(
    pre_vol  = sd(est$ret_mkt, na.rm = TRUE),
    pre_mom  = sum(est$ret_mkt, na.rm = TRUE),
    log_size = log(last_row$adjusted)
  )
}

build_event_window <- function(ev_id, tkr, ev_date) {
  f <- firm_rets %>%
    filter(
      ticker == tkr,
      trade_date >= ev_date - window_pad,
      trade_date <= ev_date + window_pad
    ) %>%
    arrange(trade_date)
  if (nrow(f) == 0) return(NULL)

  t0_idx <- which(f$trade_date >= ev_date)[1]
  if (is.na(t0_idx)) return(NULL)
  f <- f %>%
    mutate(event_time = row_number() - t0_idx) %>%
    filter(event_time >= -20, event_time <= 20)
  if (nrow(f) < 25) return(NULL)
  f <- f %>% mutate(cum_ret = cumsum(ret_firm))

  m <- sp500 %>%
    filter(
      trade_date >= min(f$trade_date),
      trade_date <= max(f$trade_date)
    ) %>%
    arrange(trade_date) %>%
    left_join(f %>% select(trade_date, event_time), by = "trade_date") %>%
    filter(!is.na(event_time)) %>%
    mutate(cum_ret = cumsum(ret_mkt))

  cv_f <- compute_covars_firm(tkr, ev_date)
  cv_m <- compute_covars_mkt(ev_date)
  if (any(is.na(cv_f)) || any(is.na(cv_m))) return(NULL)

  treated <- tibble(
    Event_ID = ev_id, unit_id = paste0("F_", ev_id),
    event_time = f$event_time, y = f$cum_ret, treat = 1L,
    pre_vol = cv_f$pre_vol, pre_mom = cv_f$pre_mom, log_size = cv_f$log_size
  )
  control <- tibble(
    Event_ID = ev_id, unit_id = paste0("M_", ev_id),
    event_time = m$event_time, y = m$cum_ret, treat = 0L,
    pre_vol = cv_m$pre_vol, pre_mom = cv_m$pre_mom, log_size = cv_m$log_size
  )
  bind_rows(treated, control)
}

panel <- breaches %>%
  select(Event_ID, ticker, event_date) %>%
  pmap_dfr(~ build_event_window(..1, ..2, ..3))

panel <- panel %>%
  left_join(breaches %>% select(Event_ID, breach_size), by = "Event_ID") %>%
  mutate(
    period = as.integer(event_time + 16),
    G      = ifelse(treat == 1L, 16, 0),
    id_num = as.integer(factor(paste(unit_id, Event_ID, sep = "_"))),
    w_raw  = log(pmax(breach_size, 1) + 1),
    w      = w_raw / mean(w_raw[treat == 1L], na.rm = TRUE)
  ) %>%
  filter(
    !is.na(y), is.finite(y), !is.na(G), !is.na(period),
    !is.na(w), is.finite(w),
    !is.na(pre_mom), !is.na(log_size)
  )

cat("Never-treated rows:", sum(panel$G == 0),
    "| Treated rows:", sum(panel$G == 16), "\n")
cat("Unique ids:", n_distinct(panel$id_num), "\n")

att <- att_gt(
  yname = "y",
  tname = "period",
  idname = "id_num",
  gname = "G",
  xformla = ~ pre_mom + log_size,
  data = panel,
  control_group = "nevertreated",
  weightsname = "w",
  panel = FALSE,
  bstrap = TRUE,
  biters = 1000,
  cband = TRUE,
  est_method = "dr"
)

summary(att)

es <- aggte(att, type = "dynamic", min_e = -15, max_e = 18, na.rm = TRUE)
summary(es)

es_df <- tibble(event_time = es$egt, att = es$att.egt, se = es$se.egt) %>%
  mutate(lo = att - 1.96 * se, hi = att + 1.96 * se)

p <- ggplot(es_df, aes(event_time, att)) +
  geom_hline(yintercept = 0, linetype = "dashed") +
  geom_vline(xintercept = 0, linetype = "dotted", color = "grey40") +
  geom_ribbon(aes(ymin = lo, ymax = hi), alpha = 0.2, fill = "steelblue") +
  geom_line(color = "steelblue", linewidth = 0.8) +
  geom_point(color = "steelblue") +
  labs(
    title = "CS Dynamic ATT: Cumulative Abnormal Return Around Breach Disclosure",
    subtitle = "Doubly robust, breach-size weighted; S&P 500 as never-treated benchmark",
    x = "Event time (trading days, 0 = breach disclosure)",
    y = "Cumulative ATT (CAR)"
  ) +
  theme_minimal(base_size = 12)

ggsave(file.path(path_figures(root), "cs_dynamic_att.png"), p,
       width = 8, height = 5, dpi = 150)
print(p)

write_csv(es_df, file.path(path_tables(root), "cs_dynamic_att_estimates.csv"))
write_csv(panel, file.path(path_processed(root), "cs_panel.csv"))
saveRDS(att, file.path(path_models(root), "att_gt_object.rds"))

cat("Wrote CS figure, estimates, panel, and att_gt RDS under outputs/ and data/processed/.\n")
