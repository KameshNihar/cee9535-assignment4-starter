# Task 4 — Reproduction report

Qing Zhang | CEE 9535 Assignment 4 | 14 December 2026

Repository: https://github.com/KameshNihar/cee9535-assignment4-starter

Reviewed main commit (not a release): 428772e8fa5320a246be71970b2b2148ecdcba94. The supplied v1.0 still points to the original starter (46cf7c5). The late main snapshot was reviewed instead of the specified tagged-release/fallback route; instructor acceptance is not established.

## 1. Environment

AI-assisted test on Debian 13 Linux (AMD EPYC 9V74, 4 GiB container memory limit), not my personal laptop. Conda and R/Rscript were unavailable; GitHub ZIP download failed at DNS resolution. No fresh environment was installed. The existing Python 3.13.5 environment was used for the README command; no installation time is available.

## 2. The run

README command: python src/analysis.py. The two Python scripts were retrieved and their Git blob hashes verified. In an isolated directory, the command stopped after 1.63 s (exit 1): FileNotFoundError for data/raw/L8_nith_daymet_daily.csv, which is absent from the reviewed commit. The README still describes the instructor’s precipitation example. R/A4_starter_script.R was identified by inspecting the code but could not be executed here. No credentials or live climate-data retrieval were needed for the independent calculation.

## 3. Match with the reference outputs

Independent recalculation from both committed raw CSVs used calendar-date pairing, the R script’s completeness and monthly averaging rules, and 2,000 year-block bootstrap replicates (seed 9535; emulated R sampling in JavaScript). It is a numerical verification, not an execution of the original R workflow.

| Metric | Committed output | Independent check |
|---|---:|---:|
| Paired days / eligible years | 3,604 / 10 | 3,604 / 10 |
| Means: ECCC / Daymet (°C) | 14.9773 / 14.8688 | 14.9773 / 14.8688 |
| Bias (°C) | −0.108504 | −0.108504 |
| 95% CI (°C) | [−0.151003, −0.062464] | [−0.151003, −0.062464] |
| Pearson / Spearman | 0.993938 / 0.994652 | 0.993938 / 0.994652 |
| RMSE (°C) | 0.768522 | 0.768522 |
| Mar–May biases (°C) | −0.0110 / −0.0401 / −0.1055 | −0.0110 / −0.0401 / −0.1055 |

All deterministic metrics match beyond three significant figures; both CI limits match within 2%.

## 4. Where I had to guess, fix or read the code

I used the committed R script to identify the actual workflow, rather than the outdated README; no partner files were changed. All 3,604 aligned daily rows and the 12 monthly values match the committed output tables; figure values agree, but the original PNGs were not regenerated. No trend test was required for the 10-year record.

## 5. Three constructive suggestions

1. Update README for Vancouver Tmax and the actual R workflow, with reference outputs. 2. Document/pin R and jsonlite (and digest for retrieval checks), rather than the unused Python environment. 3. Update run.bat/run.sh to invoke Rscript R/A4_starter_script.R from the root, test a clean checkout and publish the corrected tag.

## 6. Feedback received and response

Phani recommended clearer reference statistics and Spearman in my README. His R-based reproduction reported RMSE 2.089°C, Pearson 0.9841 and bias +0.206°C, differing from my v1.0 (0.907°C, 0.9971, +0.211°C). Proposed reply (not yet confirmed sent): I will clarify reference statistics and add Spearman; I will retain my Python results and ask that the differences be checked. No GitHub issue has been opened. The three findings above are ready to send.
