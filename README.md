# CEE 9535 Assignment 4: Vancouver Daymet–ECCC Daily Maximum Temperature Comparison

This repository compares Daymet V4 R1 daily maximum temperature (`tmax`) at a requested 1-km grid-cell location in Vancouver, British Columbia (49.295353° N, -123.121869° W), with ECCC daily maximum-temperature observations from Climate Identifier 1108446, over 2015 to 2024. It evaluates agreement between the gridded and station-based datasets using paired daily observations, mean bias, a 95% year-block bootstrap confidence interval, Pearson and Spearman correlations, RMSE, and monthly mean bias. The analysis uses R and is designed to run offline using the input files in `data/raw/`.

Python and R are equally acceptable for Assignment 4. The instructor's starter repository is written in Python and runs as delivered; its starter notebook walks through the same functions step by step. An R starter provides the equivalent workflow for those who prefer R. This project uses the R implementation.

To make the starter repository your own: (1) adapt the study location, input datasets, and analysis script to your project; (2) retrieve and organize the required files in `data/raw/`; (3) configure the analysis script to use your files and selected statistic; (4) complete `DATA_CARD.md` with dataset, retrieval, and provenance information; and (5) update this README to document your project.

## 0. Put it on GitHub (once)
    git init
    git add .
    git commit -m "Assignment 4, CE 9535, v1.1"
    git branch -M main
    git remote add origin (https://github.com/KameshNihar/cee9535-assignment4-starter)
    git push -u origin main
    # when the clean-clone test passes:
    git tag v1.1
    git push origin v1.0

GitHub Desktop performs the same operations using buttons. The starter repository's `.gitignore` keeps `.cdsapirc`, `.env`, and large data formats out of version control. Check the ignore rules before committing to ensure that credentials and files that should not be redistributed are excluded.

## 1. Install (once)
    # Restore the documented R environment and install the required packages.
    # If using renv:
    R -e "renv::restore()"

The R implementation should document its R and package versions using the project environment information and `renv.lock`, where applicable. Python implementations may instead use `environment.yml` or `requirements.txt`.

## 2. Run
    # From the project directory, in R:
    source("A4_starter_script.R")

This reads the previously retrieved input files from `data/raw/` when `RUN_DOWNLOADS = FALSE` and makes no network requests. Retrieval is separate and can be enabled through the download option in the R script. The analysis uses a fixed random seed of 9535 for reproducibility.

## 3. What comes out, and how long it takes
- `figures/compare.png`: daily maximum-temperature time series for Daymet and ECCC, with a scatterplot comparing paired observations and a 1:1 reference line.
- `results/`: statistical result tables, including paired observation counts, mean temperatures, mean bias and its 95% year-block bootstrap confidence interval, Pearson and Spearman correlations, RMSE, and monthly mean bias.

The comparison contains 3,604 paired daily observations from 2015-01-01 to 2024-12-30. All ten years meet the 90% annual completeness criterion. No download is required for the offline analysis when the input files are already present in `data/raw/`. Runtime should be recorded from the actual clean-clone test.

Key results:
- Mean ECCC Tmax: 14.977 °C.
- Mean Daymet Tmax: 14.869 °C.
- Mean bias (Daymet − ECCC): −0.109 °C.
- 95% year-block bootstrap confidence interval: −0.151 to −0.062 °C.
- Pearson correlation: 0.994.
- Spearman correlation: 0.995.
- RMSE: 0.769 °C.

## 4. Data and licences
Daymet V4 R1: Daymet Daily Surface Weather Data on a 1-km Grid for North America, Version 4 R1 (Thornton et al. 2022, https://doi.org/10.3334/ORNLDAAC/2129), retrieved through the Daymet Single Pixel Extraction API at 49.295353° N, -123.121869° W, for 2015 to 2024. Variables retrieved were `prcp`, `tmax`, and `tmin`; the analysis uses `tmax` in °C.

ECCC: GeoMet `climate-daily` collection, Climate Identifier 1108446, variable `MAX_TEMPERATURE` in °C, for 2015 to 2024. The station name, coordinates, and elevation were not resolved by the metadata query and require manual verification.

Daymet follows a 365-day calendar, retaining February 29 and omitting December 31 during leap years. The ECCC download contained 46 missing Tmax observations and did not include a `MAX_TEMPERATURE_FLAG` field, so flag-based filtering was not possible. The original Daymet API response header was not archived with the existing raw CSV.

See `DATA_CARD.md` for the dataset details, retrieval methods, limitations, and provenance. Review the applicable ORNL DAAC Daymet data citation, licence, and redistribution terms before redistributing source data. ECCC data redistribution must follow the Open Government Licence – Canada and applicable GeoMet terms. Do not assume source data can be redistributed until the relevant conditions have been checked.

## 5. Cite
Daymet: Thornton, M. M., et al. (2022). *Daymet Daily Surface Weather Data on a 1-km Grid for North America, Version 4 R1*. ORNL DAAC. https://doi.org/10.3334/ORNLDAAC/2129

ECCC: Environment and Climate Change Canada, GeoMet `climate-daily` collection. https://api.weather.gc.ca/collections/climate-daily/items

See `CITATION.cff`. Code licence: MIT, if retained and confirmed in the repository's licence file.
