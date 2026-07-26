# Results

Quantified findings for the data-breach equity-reaction project.

**Run date for numbers below:** 2026-04-20.

---

## Executive summary

1. **Classic event study:** Among non-confounded events with usable price history, mean **CAR(0,+10)** is about **−0.12%**, with large cross-sectional dispersion (sd ≈ 6.5%). The median is slightly positive — average losses are driven by a downside tail, not a uniform penalty.
2. **Timing:** Mean abnormal return is sharply negative on disclosure day (**t = 0**); the pre-disclosure window does not show a systematic negative AR path.
3. **Heterogeneity:** Mean CAR varies by breach type and size bin. Larger reported breaches (10k+ records) look more negative in the size-bin chart, but OLS on `log(breach_size)` is **not statistically significant** (p ≈ 0.23).
4. **CS robustness lens:** The Callaway–Sant’Anna overall dynamic ATT is negative (≈ **−0.22**, 95% CI excludes zero) with a comfortable pre-trend test (p ≈ 0.91). Most *individual* event-time intervals still include zero.
5. **Do not equate the two estimates:** CAR(0,+10) ≈ −0.12% and CS ATT ≈ −22% measure different constructions (market-model residual cumulation vs firm-vs-index cumulative paths). Treat CS as complementary identification, not a scaled-up CAR.

---

## 1. Research question

How do stock prices react when a firm publicly discloses a data breach?

| Branch | Script | Main object |
|--------|--------|-------------|
| Classic event study | `scripts/event_study.R`, `reports/event_study.Rmd` | AR, CAR, CAR(0,+10) |
| Callaway–Sant’Anna | `scripts/cs_estimator.R` | Dynamic ATT path |

---

## 2. Sample counts

### 2.1 Event-study branch

| Metric | Value |
|---|---:|
| Raw breach rows (`data/raw/Data_Breach_Dataset.csv`) | 508 |
| Cleaned breach events used in event-study code | 506 |
| Confounded events (`confound_dum == 1`) | 185 |
| Confounded share | **36.56%** |
| Distinct events in stock panel (after price/history filters) | 343 |
| Event-day rows in stock panel | 5,488 |
| Non-confounded events used for CAR(0,+10) (`t == 10`) | 224 |

### 2.2 CS branch

| Metric | Value |
|---|---:|
| Clean breach events after CS filters | 223 |
| Distinct tickers pulled | 133 |
| Never-treated / treated rows in final panel | 2,624 / 2,624 |
| Unique `id_num` units | 150 |

---

## 3. Event-study results

### 3.1 CAR(0,+10) (non-confounded)

| Statistic | Value |
|---|---:|
| Mean CAR(0,+10) | -0.001218 (−0.12%) |
| Median CAR(0,+10) | 0.000748 |
| Standard deviation | 0.065066 |

**Interpretation:** Small average post-disclosure underperformance with material event-level volatility. Hiring-manager takeaway: the interesting story is **heterogeneity and tails**, not a large average CAR.

### 3.2 Event-time AR / CAR

| Metric | Value |
|---|---:|
| Mean AR, pre-disclosure (`t < 0`) | 0.000772 |
| Mean AR, post-disclosure (`t >= 0`) | -0.000111 |
| Mean CAR at `t = 10` (cumsum from `t = -5`) | 0.002644 |

Note: `mean_CAR` at t = 10 includes pre-event accumulation; **CAR(0,+10)** is the preferred post-only summary (−0.001218 above).

### 3.3 Cross-sectional OLS

Model 1: `car_0_10 ~ log_breach_size + factor(breach_type)`

| Statistic | Value |
|---|---:|
| Coefficient on `log_breach_size` | -0.002325 |
| p-value | 0.232181 |
| R-squared | 0.027345 |

Model 2: `car_0_10 ~ factor(breach_type)` — R² ≈ 0.109.

Sign on size is negative but weak; type dummies explain more variation than size in this run, still with modest fit.

### 3.4 Heterogeneity by breach type (mean CAR(0,+10))

| Breach type | N | Mean CAR(0,+10) |
|---|---:|---:|
| Stationary Device | 3 | -0.178000 |
| Unknown | 6 | -0.007430 |
| Physical Loss | 9 | -0.005620 |
| Insider | 43 | -0.002960 |
| Hacking | 56 | -0.002370 |
| Portable Device | 53 | 0.002520 |
| Unintended Disclosure | 40 | 0.005230 |
| Card Fraud | 14 | 0.019500 |

Small cells (e.g. n = 3) are unstable.

### 3.5 Heterogeneity by breach size bins

| Size bin | N | Mean CAR(0,+10) |
|---|---:|---:|
| Missing/0 | 124 | -0.002190 |
| <1k | 32 | 0.001190 |
| 1k–10k | 25 | 0.009920 |
| 10k–100k | 17 | -0.005160 |
| 100k+ | 26 | -0.007680 |

Larger bins are more negative in this run; the pattern is not perfectly monotone.

Exported tables (after running `scripts/event_study.R`):

- `outputs/tables/car_0_10_by_event.csv`
- `outputs/tables/mean_ar_car_by_event_day.csv`
- `outputs/tables/car_by_breach_type.csv`
- `outputs/tables/car_by_breach_size.csv`
- `outputs/tables/car_0_10_summary.csv`
- `data/processed/event_study_panel.csv`

---

## 4. CS estimator results

### 4.1 Overall dynamic ATT

| Metric | Value |
|---|---:|
| Overall ATT | -0.2237 |
| Standard error | 0.1023 |
| 95% CI | [-0.4241, -0.0233] |
| Pre-trend test p-value | 0.91266 |

### 4.2 Selected dynamic effects

From `outputs/tables/cs_dynamic_att_estimates.csv`:

| Event time | ATT | SE | 95% CI |
|---:|---:|---:|---|
| -15 | 0.0338 | 0.0728 | [-0.109, 0.176] |
| -1 | 0.0303 | 0.1450 | [-0.254, 0.315] |
| 0 | -0.0556 | 0.1566 | [-0.363, 0.251] |
| 5 | -0.2219 | 0.1599 | [-0.535, 0.092] |
| 10 | -0.2060 | 0.1752 | [-0.550, 0.137] |
| 15 | -0.2981 | 0.1808 | [-0.652, 0.056] |
| 18 | -0.5092 | 0.2563 | [-1.011, -0.007] |

Post-disclosure point estimates trend more negative; the strongest individually significant tail in this run is at event time 18.

---

## 5. Limitations and next steps

- Disclosure date ≠ breach occurrence date; Yahoo coverage drops delisted/renamed tickers.
- Single-factor market model and S&P-as-never-treated control are imperfect benchmarks.
- Causal claims require standard event-study / DID assumptions (see `docs/EDA.md`, `docs/CS_ESTIMATOR.md`).

**Natural extensions:** matched peer-firm controls, Fama–French factors, longer windows, or a completed TWFE specification on a firm-day panel.

---

## 6. How to regenerate

```r
source("scripts/event_study.R")
source("scripts/cs_estimator.R")
rmarkdown::render("reports/event_study.Rmd", output_dir = "reports")
```

Record run date and `sessionInfo()` when updating this document.
