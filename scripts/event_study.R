# Classic market-model event study: data-breach disclosures → AR / CAR.
# Run from the repository root:
#   source("scripts/event_study.R")
# Or from RStudio with Data_breach_stock.Rproj open.

# =============================================================================
# SETUP
# =============================================================================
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
library(ggplot2)

# =============================================================================
# LOAD AND CLEAN BREACH DATA
# =============================================================================
# Source: Rosati & Lynn (2020), Mendeley Data. confound_dum flags events with
# another major announcement within ~10 days (excluded from main analysis).
breaches_raw <- read_csv(path_raw_breaches(root), show_col_types = FALSE)
breaches <- breaches_raw %>%
  mutate(event_date = dmy(event_date)) %>%
  filter(breach_type %in% c("HACK", "INSD", "PORT",
                            "DISC", "CARD", "PHYS",
                            "STAT", "UNKN")) %>%
  mutate(breach_type_label = case_when(
    breach_type == "HACK" ~ "Hacking",
    breach_type == "INSD" ~ "Insider",
    breach_type == "PORT" ~ "Portable Device",
    breach_type == "DISC" ~ "Unintended Disclosure",
    breach_type == "CARD" ~ "Card Fraud",
    breach_type == "PHYS" ~ "Physical Loss",
    breach_type == "STAT" ~ "Stationary Device",
    breach_type == "UNKN" ~ "Unknown"
  )) %>%
  mutate(breach_size = as.numeric(breach_size)) %>%
  filter(!is.na(ticker), !is.na(event_date)) %>%
  select(Event_ID, ticker, name, event_date, event_year,
         breach_type, breach_type_label, breach_size,
         confound_dum, confound_type, hq_state)

# =============================================================================
# MARKET RETURNS (S&P 500)
# =============================================================================
sp500_prices <- tq_get("^GSPC", get = "stock.prices",
                       from = "2003-01-01", to = "2016-01-01")

sp500_ret <- sp500_prices %>%
  tq_transmute(select = adjusted, mutate_fun = periodReturn,
               period = "daily", type = "log", col_rename = "mkt_ret") %>%
  mutate(date = as.Date(date))

# =============================================================================
# FIRM-LEVEL EVENT STUDY
# =============================================================================
# Estimation window t ∈ [-200, -11]; event window t ∈ [-5, +10].
# AR = actual − market-model expected; car_0_10 at t=10 = CAR(0,+10).
results <- list()

for (i in seq_len(nrow(breaches))) {
  ticker_i   <- breaches$ticker[i]
  event_date <- breaches$event_date[i]

  if (!isTRUE(getOption("knitr.in.progress"))) {
    cat(sprintf("[%d/%d] %s — %s\n", i, nrow(breaches), ticker_i, event_date))
  } else if (i %% 50 == 0) {
    message("Processing event ", i, " of ", nrow(breaches))
  }

  prices <- tryCatch({
    tq_get(ticker_i, get = "stock.prices",
           from = event_date - 300,
           to   = event_date + 45)
  }, error = function(e) NULL)

  if (!is.data.frame(prices) || nrow(prices) < 1) next

  firm_ret <- prices %>%
    tq_transmute(select = adjusted, mutate_fun = periodReturn,
                 period = "daily", type = "log", col_rename = "firm_ret") %>%
    mutate(date = as.Date(date))

  merged <- firm_ret %>%
    inner_join(sp500_ret, by = "date") %>%
    arrange(date) %>%
    mutate(t = row_number() - which.min(abs(as.numeric(date - event_date))))

  est_window <- merged %>% filter(t >= -200, t <= -11)
  if (nrow(est_window) < 60) next

  ols <- lm(firm_ret ~ mkt_ret, data = est_window)
  alpha_hat <- coef(ols)[1]
  beta_hat  <- coef(ols)[2]

  ev_window <- merged %>%
    filter(t >= -5, t <= 10) %>%
    mutate(
      expected_ret = alpha_hat + beta_hat * mkt_ret,
      ar           = firm_ret - expected_ret,
      car          = cumsum(ar),
      car_0_10     = cumsum(if_else(t >= 0, ar, 0)),
      ticker       = ticker_i,
      event_date   = event_date,
      Event_ID     = breaches$Event_ID[i]
    )

  results[[i]] <- ev_window
  Sys.sleep(0.3)
}

stock_panel <- bind_rows(results)

stock_panel <- stock_panel %>%
  left_join(
    breaches %>% select(Event_ID, breach_type, breach_type_label,
                        breach_size, confound_dum, hq_state, event_year),
    by = "Event_ID"
  )

n_events_panel <- n_distinct(stock_panel$Event_ID)
cat("Events in stock panel:", n_events_panel, "\n")

missing <- breaches %>%
  filter(!Event_ID %in% stock_panel$Event_ID) %>%
  select(Event_ID, ticker, name, event_date)

# =============================================================================
# SUMMARY TABLES AND CROSS-SECTION
# =============================================================================
breach_summary <- breaches %>%
  summarise(
    n_events = n(),
    n_confounded = sum(confound_dum == 1, na.rm = TRUE),
    pct_confounded = 100 * mean(confound_dum, na.rm = TRUE),
    breach_size_median = median(breach_size, na.rm = TRUE),
    breach_size_mean = mean(breach_size, na.rm = TRUE),
    breach_size_sd = sd(breach_size, na.rm = TRUE),
    .groups = "drop"
  )

events_by_year <- breaches %>%
  count(event_year, name = "n_events") %>%
  arrange(event_year)

events_by_type <- breaches %>%
  count(breach_type_label, name = "n_events") %>%
  arrange(desc(n_events))

ar_by_t <- stock_panel %>%
  filter(confound_dum == 0) %>%
  group_by(t) %>%
  summarise(
    mean_ar = mean(ar, na.rm = TRUE),
    mean_car = mean(car, na.rm = TRUE),
    n = n(),
    .groups = "drop"
  )

car_cross <- stock_panel %>%
  filter(t == 10, confound_dum == 0) %>%
  select(Event_ID, ticker, car_0_10, breach_size, breach_type,
         breach_type_label, event_year) %>%
  distinct() %>%
  mutate(log_breach_size = log(1 + breach_size))

car_summary <- car_cross %>%
  summarise(
    n = n(),
    mean_car = mean(car_0_10, na.rm = TRUE),
    median_car = median(car_0_10, na.rm = TRUE),
    sd_car = sd(car_0_10, na.rm = TRUE),
    min_car = min(car_0_10, na.rm = TRUE),
    max_car = max(car_0_10, na.rm = TRUE)
  )

four_types <- c("Hacking", "Insider", "Portable Device", "Unintended Disclosure")
car10_by_type <- stock_panel %>%
  filter(t == 10, confound_dum == 0, breach_type_label %in% four_types) %>%
  group_by(breach_type_label) %>%
  summarise(
    n = n(),
    mean_car = mean(car_0_10, na.rm = TRUE),
    median_car = median(car_0_10, na.rm = TRUE),
    .groups = "drop"
  ) %>%
  mutate(breach_type_label = fct_reorder(breach_type_label, mean_car))

car_cross_bins <- car_cross %>%
  mutate(
    size_bin = case_when(
      is.na(breach_size) | breach_size == 0 ~ "Missing/0",
      breach_size < 1000 ~ "<1k",
      breach_size < 10000 ~ "1k–10k",
      breach_size < 100000 ~ "10k–100k",
      TRUE ~ "100k+"
    ),
    size_bin = factor(size_bin, levels = c("Missing/0", "<1k", "1k–10k",
                                           "10k–100k", "100k+"))
  ) %>%
  group_by(size_bin) %>%
  summarise(n = n(), mean_car = mean(car_0_10, na.rm = TRUE), .groups = "drop")

top10_worst <- stock_panel %>%
  filter(t == 10, confound_dum == 0) %>%
  arrange(car_0_10) %>%
  slice_head(n = 10) %>%
  select(Event_ID, ticker, event_date, car_0_10) %>%
  mutate(label = paste0(ticker, "\n", format(event_date, "%b %Y")))

panel_data_worst <- stock_panel %>%
  filter(Event_ID %in% top10_worst$Event_ID) %>%
  left_join(top10_worst %>% select(Event_ID, label), by = "Event_ID")

lm_car_size_type <- lm(car_0_10 ~ log_breach_size + factor(breach_type),
                       data = car_cross)
lm_car_type <- lm(car_0_10 ~ factor(breach_type), data = car_cross)
print(summary(lm_car_size_type))
print(summary(lm_car_type))

# =============================================================================
# FIGURES
# =============================================================================
fig_dir <- path_figures(root)

p_top10 <- ggplot(panel_data_worst, aes(x = t, y = car)) +
  geom_line(color = "#E63946", linewidth = 1) +
  geom_vline(xintercept = 0, linetype = "dashed", color = "black", linewidth = 0.5) +
  geom_hline(yintercept = 0, color = "grey50", linewidth = 0.4) +
  geom_ribbon(aes(ymin = car, ymax = 0), fill = "#E63946", alpha = 0.15) +
  facet_wrap(~ label, ncol = 5) +
  scale_y_continuous(labels = scales::percent_format(accuracy = 0.1)) +
  labs(title = "Top 10 Worst Stock Performers After Data Breach Disclosure",
       subtitle = "Ranked by CAR(0, +10) | Confounded events excluded",
       x = "Trading Days Relative to Disclosure",
       y = "Cumulative Abnormal Return") +
  theme_minimal() +
  theme(strip.text = element_text(face = "bold", size = 9),
        panel.grid.minor = element_blank())
ggsave(file.path(fig_dir, "top10_worst_car_paths.png"), p_top10,
       width = 10, height = 5, dpi = 150)

p_type <- ggplot(car10_by_type, aes(x = breach_type_label, y = mean_car,
                                    fill = mean_car < 0)) +
  geom_col(show.legend = FALSE) +
  geom_hline(yintercept = 0, color = "grey40", linewidth = 0.4) +
  scale_y_continuous(labels = scales::percent_format(accuracy = 0.1)) +
  scale_fill_manual(values = c("TRUE" = "#E63946", "FALSE" = "#2A9D8F")) +
  coord_flip() +
  labs(
    title = "Average 10-Day Cumulative Abnormal Return by Breach Type",
    subtitle = "CAR(0, +10) | Confounded events excluded | Four common breach types",
    x = NULL, y = "Mean CAR(0, +10)"
  ) +
  theme_minimal() +
  theme(panel.grid.minor = element_blank())
ggsave(file.path(fig_dir, "mean_car_by_breach_type.png"), p_type,
       width = 8, height = 5, dpi = 150)

p_ar <- ggplot(ar_by_t, aes(x = t, y = mean_ar)) +
  geom_col(fill = "steelblue", alpha = 0.8) +
  geom_hline(yintercept = 0, color = "grey40", linewidth = 0.4) +
  geom_vline(xintercept = -0.5, linetype = "dashed", color = "black") +
  scale_y_continuous(labels = scales::percent_format(accuracy = 0.01)) +
  labs(
    title = "Average Abnormal Return by Event Day",
    subtitle = "Non-confounded events only | Disclosure at t = 0",
    x = "Trading days relative to disclosure",
    y = "Mean abnormal return"
  ) +
  theme_minimal() +
  theme(panel.grid.minor = element_blank())
ggsave(file.path(fig_dir, "mean_ar_by_event_day.png"), p_ar,
       width = 8, height = 5, dpi = 150)

p_car <- ggplot(ar_by_t, aes(x = t, y = mean_car)) +
  geom_line(color = "darkred", linewidth = 1) +
  geom_point(color = "darkred", size = 2) +
  geom_hline(yintercept = 0, color = "grey40", linewidth = 0.4) +
  geom_vline(xintercept = -0.5, linetype = "dashed", color = "black") +
  scale_y_continuous(labels = scales::percent_format(accuracy = 0.1)) +
  labs(
    title = "Average Cumulative Abnormal Return by Event Day",
    subtitle = "Non-confounded events only | Disclosure at t = 0",
    x = "Trading days relative to disclosure",
    y = "Mean CAR"
  ) +
  theme_minimal() +
  theme(panel.grid.minor = element_blank())
ggsave(file.path(fig_dir, "mean_car_by_event_day.png"), p_car,
       width = 8, height = 5, dpi = 150)

p_bins <- ggplot(car_cross_bins, aes(x = size_bin, y = mean_car,
                                     fill = mean_car < 0)) +
  geom_col(show.legend = FALSE) +
  geom_hline(yintercept = 0, color = "grey40", linewidth = 0.4) +
  scale_y_continuous(labels = scales::percent_format(accuracy = 0.1)) +
  scale_fill_manual(values = c("TRUE" = "#E63946", "FALSE" = "#2A9D8F")) +
  labs(
    title = "Average CAR(0,+10) by Breach Size (records exposed)",
    subtitle = "Non-confounded events only",
    x = "Breach size", y = "Mean CAR(0,+10)"
  ) +
  theme_minimal() +
  theme(panel.grid.minor = element_blank(),
        axis.text.x = element_text(angle = 30, hjust = 1))
ggsave(file.path(fig_dir, "mean_car_by_breach_size.png"), p_bins,
       width = 8, height = 5, dpi = 150)

p_year <- ggplot(events_by_year, aes(x = event_year, y = n_events)) +
  geom_col(fill = "steelblue", alpha = 0.8) +
  labs(
    title = "Data breach disclosures by year",
    subtitle = "Sample: NYSE/NASDAQ firms, 2005–2015",
    x = "Year", y = "Number of events"
  ) +
  theme_minimal() +
  theme(panel.grid.minor = element_blank())
ggsave(file.path(fig_dir, "breaches_by_year.png"), p_year,
       width = 8, height = 5, dpi = 150)

p_hist <- ggplot(
  breaches %>% filter(!is.na(breach_size), breach_size > 0),
  aes(x = breach_size / 1000)
) +
  geom_histogram(bins = 40, fill = "steelblue", alpha = 0.8, boundary = 0) +
  scale_x_continuous(labels = function(x) paste0(x, "k")) +
  labs(
    title = "Distribution of breach size (records exposed)",
    subtitle = "Excluding missing and zero",
    x = "Breach size (thousands of records)", y = "Count"
  ) +
  theme_minimal() +
  theme(panel.grid.minor = element_blank())
ggsave(file.path(fig_dir, "breach_size_histogram.png"), p_hist,
       width = 8, height = 5, dpi = 150)

# =============================================================================
# EXPORT TABLES AND PANEL
# =============================================================================
tab_dir <- path_tables(root)
proc_dir <- path_processed(root)

write_csv(stock_panel, file.path(proc_dir, "event_study_panel.csv"))
write_csv(car_cross, file.path(tab_dir, "car_0_10_by_event.csv"))
write_csv(ar_by_t, file.path(tab_dir, "mean_ar_car_by_event_day.csv"))
write_csv(car10_by_type, file.path(tab_dir, "car_by_breach_type.csv"))
write_csv(car_cross_bins, file.path(tab_dir, "car_by_breach_size.csv"))
write_csv(car_summary, file.path(tab_dir, "car_0_10_summary.csv"))
write_csv(breach_summary, file.path(tab_dir, "breach_sample_summary.csv"))
write_csv(events_by_year, file.path(tab_dir, "events_by_year.csv"))
write_csv(events_by_type, file.path(tab_dir, "events_by_type.csv"))
write_csv(top10_worst %>% select(-label), file.path(tab_dir, "top10_worst_car.csv"))
write_csv(missing, file.path(tab_dir, "skipped_events.csv"))

broom_size <- tryCatch(broom::tidy(lm_car_size_type), error = function(e) NULL)
if (!is.null(broom_size)) {
  write_csv(broom_size, file.path(tab_dir, "ols_car_size_type.csv"))
} else {
  coef_df <- as.data.frame(coef(summary(lm_car_size_type)))
  coef_df$term <- rownames(coef_df)
  write_csv(coef_df, file.path(tab_dir, "ols_car_size_type.csv"))
}

cat("Wrote figures to", fig_dir, "\n")
cat("Wrote tables to", tab_dir, "\n")
cat("Wrote panel to", file.path(proc_dir, "event_study_panel.csv"), "\n")
