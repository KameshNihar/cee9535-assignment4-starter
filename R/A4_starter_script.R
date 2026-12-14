suppressPackageStartupMessages({
  if (!requireNamespace("jsonlite", quietly = TRUE)) {
    stop("Package 'jsonlite' is required. Install it before running this script.")
  }
  library(jsonlite)
})

SEED <- 9535
set.seed(SEED)
DATA <- "data"

# =============================================================================
# 0. STUDY CONFIGURATION
# =============================================================================

LAT <- 49.295353
LON <- -123.121869
CLIMATE_ID <- "1108446"

START_YEAR <- 2015
END_YEAR <- 2024

MIN_COMPLETENESS <- 0.90
MIN_ELIGIBLE_YEARS <- 5L
BOOTSTRAP_REPS <- 2000L

# FALSE = reproducible offline analysis from committed raw files.
# TRUE  = retrieve missing raw files, then create/verify provenance.
RUN_DOWNLOADS <- FALSE

RAW_DIR <- file.path(DATA, "raw")
DOCS_DIR <- "docs"
FIGURES_DIR <- "figures"
RESULTS_DIR <- "results"

dir.create(RAW_DIR, recursive = TRUE, showWarnings = FALSE)
dir.create(DOCS_DIR, recursive = TRUE, showWarnings = FALSE)
dir.create(FIGURES_DIR, recursive = TRUE, showWarnings = FALSE)
dir.create(RESULTS_DIR, recursive = TRUE, showWarnings = FALSE)

dm_filename <- sprintf(
  "daymet_%.3f_%.3f_%d_%d.csv", LAT, LON, START_YEAR, END_YEAR
)
eccc_filename <- sprintf(
  "eccc_climate_daily_%s_%s_%s.csv",
  CLIMATE_ID, START_YEAR, END_YEAR
)

dm_file <- file.path(RAW_DIR, dm_filename)
eccc_file <- file.path(RAW_DIR, eccc_filename)
requests_file <- file.path(RAW_DIR, "REQUESTS.jsonl")

# =============================================================================
# 1. RETRIEVAL FUNCTIONS
# =============================================================================

## 1a. Daymet single pixel (no account)
# Daymet V4 R1 is a 1-km gridded product over North America. It has 365
# records per year; in leap years it retains February 29 and omits December 31.
# The API response header documents variables/units and is saved alongside the CSV.

daymet_url <- function(lat, lon, year) {
  sprintf(
    paste0(
      "https://daymet.ornl.gov/single-pixel/api/data?",
      "lat=%f&lon=%f&vars=prcp,tmax,tmin&years=%d"
    ),
    lat, lon, year
  )
}

fetch_daymet_point <- function(lat, lon, start_year, end_year,
                               out_dir = RAW_DIR) {
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  
  f <- file.path(
    out_dir,
    sprintf("daymet_%.3f_%.3f_%d_%d.csv",
            lat, lon, start_year, end_year)
  )
  source_file <- sub("\\.csv$", "_source.txt", f)
  
  if (file.exists(f)) {
    message("Using existing Daymet file: ", f)
    out <- read.csv(f, stringsAsFactors = FALSE)
    attr(out, "request_urls") <- vapply(
      start_year:end_year, function(y) daymet_url(lat, lon, y), character(1)
    )
    return(out)
  }
  
  old_timeout <- getOption("timeout")
  options(timeout = 600)
  on.exit(options(timeout = old_timeout), add = TRUE)
  
  yearly_data <- vector("list", length(start_year:end_year))
  names(yearly_data) <- as.character(start_year:end_year)
  source_headers <- character()
  urls <- character()
  
  for (yr in start_year:end_year) {
    message("Downloading Daymet: ", yr)
    url <- daymet_url(lat, lon, yr)
    urls <- c(urls, url)
    temp_file <- tempfile(fileext = ".csv")
    success <- FALSE
    
    for (attempt in 1:3) {
      message("Attempt ", attempt, " of 3")
      status <- tryCatch(
        utils::download.file(
          url, destfile = temp_file, method = "libcurl",
          mode = "wb", quiet = FALSE
        ),
        error = function(e) {
          message("Download error: ", conditionMessage(e))
          1L
        }
      )
      
      if (identical(as.integer(status), 0L) &&
          file.exists(temp_file) &&
          is.finite(file.info(temp_file)$size) &&
          file.info(temp_file)$size > 0) {
        success <- TRUE
        break
      }
      if (attempt < 3) Sys.sleep(5)
    }
    
    if (!success) {
      unlink(temp_file)
      stop("Daymet download failed for year ", yr, ". URL: ", url)
    }
    
    response_lines <- readLines(temp_file, warn = FALSE)
    header_line <- grep("^year,", response_lines)[1]
    
    if (is.na(header_line)) {
      unlink(temp_file)
      stop("Could not find the Daymet CSV header for year ", yr,
           ". Inspect the downloaded API response.")
    }
    
    if (yr == start_year) {
      source_headers <- response_lines[seq_len(header_line - 1L)]
    }
    
    d <- utils::read.csv(
      text = paste(response_lines[header_line:length(response_lines)],
                   collapse = "\n"),
      stringsAsFactors = FALSE,
      check.names = FALSE
    )
    names(d) <- sub("\\..*$", "", names(d))
    
    required <- c("year", "yday", "prcp", "tmax", "tmin")
    if (!all(required %in% names(d))) {
      unlink(temp_file)
      stop("Missing Daymet columns for year ", yr, ": ",
           paste(setdiff(required, names(d)), collapse = ", "))
    }
    
    d$year <- as.integer(d$year)
    d$yday <- as.integer(d$yday)
    if (nrow(d) != 365L || any(d$year != yr) ||
        anyDuplicated(d$yday) || !identical(sort(d$yday), 1:365)) {
      unlink(temp_file)
      stop("Daymet year ", yr,
           " did not contain exactly one record for each yday 1:365.")
    }
    
    yearly_data[[as.character(yr)]] <- d
    unlink(temp_file)
  }
  
  combined <- do.call(rbind, yearly_data)
  utils::write.csv(combined, f, row.names = FALSE, na = "")
  writeLines(source_headers, source_file)
  
  message("Saved Daymet data: ", f)
  message("Saved Daymet response header: ", source_file)
  attr(combined, "request_urls") <- urls
  combined
}

## 1b. ECCC climate-daily through GeoMet (no account)
# The GeoMet API returns daily station records. Quality flags are retained in
# the downloaded source file; the analysis below excludes records flagged M.

geomet_items <- function(collection, params, page = 10000L) {
  rows <- list()
  urls <- character()
  offset <- 0L
  
  repeat {
    q <- c(params, list(f = "json", limit = page, offset = offset))
    query_string <- paste(
      names(q),
      vapply(q, function(v) {
        utils::URLencode(as.character(v), reserved = TRUE)
      }, character(1)),
      sep = "=",
      collapse = "&"
    )
    url <- paste0(
      "https://api.weather.gc.ca/collections/", collection,
      "/items?", query_string
    )
    urls <- c(urls, url)
    
    response <- tryCatch(
      jsonlite::fromJSON(url, simplifyVector = TRUE),
      error = function(e) {
        stop("GeoMet request failed: ", conditionMessage(e),
             "\nRequest URL: ", url)
      }
    )
    
    features <- response$features
    if (is.null(features) || length(features) == 0L) break
    
    props <- features$properties
    if (is.null(props) || NROW(props) == 0L) break
    
    props <- as.data.frame(props, stringsAsFactors = FALSE)
    rows[[length(rows) + 1L]] <- props
    
    if (nrow(props) < page) break
    offset <- offset + page
  }
  
  if (length(rows) == 0L) {
    out <- data.frame()
  } else {
    out <- do.call(rbind, rows)
    rownames(out) <- NULL
  }
  attr(out, "request_urls") <- urls
  out
}

fetch_eccc_daily <- function(climate_id, start, end,
                             out_dir = RAW_DIR) {
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  f <- file.path(
    out_dir,
    sprintf("eccc_climate_daily_%s_%s_%s.csv",
            climate_id, substr(start, 1, 4), substr(end, 1, 4))
  )
  
  params <- list(
    CLIMATE_IDENTIFIER = climate_id,
    datetime = paste0(start, "/", end),
    sortby = "LOCAL_DATE",
    properties = paste(
      c("LOCAL_DATE", "TOTAL_PRECIPITATION", "MEAN_TEMPERATURE",
        "MAX_TEMPERATURE", "MIN_TEMPERATURE", "MAX_TEMPERATURE_FLAG"),
      collapse = ","
    )
  )
  
  if (file.exists(f)) {
    message("Using existing ECCC file: ", f)
    out <- read.csv(f, stringsAsFactors = FALSE, check.names = FALSE)
    # Reconstruct the collection query for the provenance record.
    attr(out, "request_urls") <- attr(
      geomet_items("climate-daily", params), "request_urls"
    )
    return(out)
  }
  
  out <- geomet_items("climate-daily", params)
  if (nrow(out) == 0L) {
    stop("GeoMet returned no ECCC climate-daily records for Climate ID ",
         climate_id, ". Check the identifier, dates, and API response.")
  }
  
  urls <- attr(out, "request_urls")
  utils::write.csv(out, f, row.names = FALSE, na = "")
  attr(out, "request_urls") <- urls
  message("Saved ECCC data: ", f)
  out
}

## ERA5 optional route (not used in this study)
# For ERA5, use the CDS point time-series dataset and copy the request from
# the dataset form's "Show API request". ecmwfr is only needed for that route.
# Precipitation is an hourly accumulation in metres water equivalent:
# sum the 24 UTC hours per day and multiply by 1000. Temperature is Kelvin.
# Keep CDS credentials in the ecmwfr keyring; never place keys in this script.

# =============================================================================
# 1c. RETRIEVAL, PROVENANCE, AND CHECKSUM VERIFICATION
# =============================================================================

if (RUN_DOWNLOADS) {
  if (!requireNamespace("digest", quietly = TRUE)) {
    stop(
      "Package 'digest' is required only for retrieval provenance. ",
      "Install it before setting RUN_DOWNLOADS <- TRUE."
    )
  }
  
  dm_download <- fetch_daymet_point(
    LAT, LON, START_YEAR, END_YEAR, out_dir = RAW_DIR
  )
  st_download <- fetch_eccc_daily(
    CLIMATE_ID,
    sprintf("%d-01-01", START_YEAR),
    sprintf("%d-12-31", END_YEAR),
    out_dir = RAW_DIR
  )
  
  files_to_hash <- c(dm_file, eccc_file)
  if (!all(file.exists(files_to_hash))) {
    stop("One or more expected raw input files are missing after retrieval.")
  }
  
  daymet_urls <- attr(dm_download, "request_urls")
  eccc_urls <- attr(st_download, "request_urls")
  
  records <- list(
    list(
      file = basename(dm_file),
      source = "Daymet V4 R1 single-pixel API",
      request_urls = as.list(daymet_urls),
      request_timestamp_utc = format(
        Sys.time(), "%Y-%m-%dT%H:%M:%OS6%z"
      ),
      retrieval_method = "R utils::download.file, libcurl",
      sha256 = digest::digest(file = dm_file, algo = "sha256",
                              serialize = FALSE),
      checksum_algorithm = "SHA-256"
    ),
    list(
      file = basename(eccc_file),
      source = "ECCC GeoMet climate-daily collection",
      request_urls = as.list(eccc_urls),
      request_timestamp_utc = format(
        Sys.time(), "%Y-%m-%dT%H:%M:%OS6%z"
      ),
      retrieval_method = "R jsonlite::fromJSON",
      sha256 = digest::digest(file = eccc_file, algo = "sha256",
                              serialize = FALSE),
      checksum_algorithm = "SHA-256"
    )
  )
  
  writeLines(
    vapply(records, function(x) {
      jsonlite::toJSON(x, auto_unbox = TRUE, null = "null",
                       na = "null", pretty = FALSE)
    }, character(1)),
    requests_file
  )
  
  verification <- do.call(rbind, lapply(records, function(rec) {
    actual <- digest::digest(
      file = file.path(RAW_DIR, rec$file),
      algo = "sha256",
      serialize = FALSE
    )
    data.frame(
      File = rec$file,
      Expected_SHA256 = rec$sha256,
      Actual_SHA256 = actual,
      Verified = identical(actual, rec$sha256),
      stringsAsFactors = FALSE
    )
  }))
  utils::write.csv(
    verification, file.path(RESULTS_DIR, "provenance_checks.csv"),
    row.names = FALSE
  )
  print(verification)
  
  if (!all(verification$Verified)) {
    stop("SHA-256 verification failed.")
  }
  message("Retrieval and provenance verification completed.")
} else {
  message("RUN_DOWNLOADS = FALSE: no network requests will be made.")
}

# =============================================================================
# 2. BASE-R STATISTICAL FUNCTIONS
# =============================================================================

bias_table <- function(obs, grid) {
  keep <- is.finite(obs) & is.finite(grid)
  obs <- obs[keep]
  grid <- grid[keep]
  if (length(obs) < 2L) stop("At least two paired values are required.")
  
  e <- grid - obs
  pearson <- if (sd(obs) > 0 && sd(grid) > 0) {
    cor(obs, grid, method = "pearson")
  } else {
    NA_real_
  }
  spearman <- if (length(unique(obs)) > 1L &&
                  length(unique(grid)) > 1L) {
    cor(obs, grid, method = "spearman")
  } else {
    NA_real_
  }
  
  list(
    n = length(obs),
    mean_obs = mean(obs),
    mean_grid = mean(grid),
    bias = mean(e),
    pearson = pearson,
    spearman = spearman,
    rmse = sqrt(mean(e^2))
  )
}

# Resample complete year-blocks, preserving all paired daily values within
# each selected year. The estimate is the pooled daily mean bias.
bootstrap_bias_by_year <- function(d, B = 2000L, level = 0.95,
                                   seed = 9535L) {
  d <- d[is.finite(d$obs) & is.finite(d$grid), ]
  years <- sort(unique(d$year))
  if (length(years) < 2L) {
    stop("At least two eligible years are required for year-block bootstrap.")
  }
  
  values_by_year <- split(d$grid - d$obs, d$year)
  set.seed(seed)
  boot <- replicate(B, {
    selected <- sample(years, length(years), replace = TRUE)
    mean(unlist(values_by_year[as.character(selected)],
                use.names = FALSE))
  })
  
  alpha <- (1 - level) / 2
  c(
    estimate = mean(d$grid - d$obs),
    lower = unname(stats::quantile(boot, alpha, na.rm = TRUE)),
    upper = unname(stats::quantile(boot, 1 - alpha, na.rm = TRUE))
  )
}

# Optional Mann-Kendall helper retained from the starter; not required for the
# core Task 3 comparison and not interpreted as a causal trend test.
mann_kendall <- function(x) {
  x <- x[is.finite(x)]
  n <- length(x)
  if (n < 3L) stop("Mann-Kendall requires at least three observations.")
  
  s <- 0
  for (i in seq_len(n - 1L)) {
    s <- s + sum(sign(x[(i + 1L):n] - x[i]))
  }
  ties <- table(x)
  variance_s <- (
    n * (n - 1) * (2 * n + 5) -
      sum(ties * (ties - 1) * (2 * ties + 5))
  ) / 18
  z <- if (variance_s > 0) {
    (s - sign(s)) / sqrt(variance_s)
  } else {
    0
  }
  slopes <- unlist(lapply(seq_len(n - 1L), function(i) {
    (x[(i + 1L):n] - x[i]) / ((i + 1L):n - i)
  }))
  list(
    S = s,
    Z = z,
    p = 2 * (1 - stats::pnorm(abs(z))),
    sen_slope = median(slopes),
    n = n
  )
}

# =============================================================================
# 3. OFFLINE ANALYSIS: LOAD AND VALIDATE RAW INPUTS
# =============================================================================

if (!file.exists(dm_file)) {
  stop(
    "Daymet input file not found: ", dm_file,
    "\nRun retrieval once with RUN_DOWNLOADS <- TRUE, or place the file in data/raw/."
  )
}
if (!file.exists(eccc_file)) {
  stop(
    "ECCC input file not found: ", eccc_file,
    "\nRun retrieval once with RUN_DOWNLOADS <- TRUE, or place the file in data/raw/."
  )
}

dm <- read.csv(dm_file, stringsAsFactors = FALSE, check.names = FALSE)
st <- read.csv(eccc_file, stringsAsFactors = FALSE, check.names = FALSE)

cat("\nTASK 1: INPUT DATA AND RETRIEVAL VALIDATION\n")
cat("Daymet records:", nrow(dm), "\n")
cat("ECCC records:", nrow(st), "\n")

required_daymet <- c("year", "yday", "tmax")
required_eccc <- c("LOCAL_DATE", "MAX_TEMPERATURE")

if (!all(required_daymet %in% names(dm))) {
  stop("Daymet file must contain: ",
       paste(required_daymet, collapse = ", "))
}
if (!all(required_eccc %in% names(st))) {
  stop("ECCC file must contain: ",
       paste(required_eccc, collapse = ", "))
}

dm$year <- suppressWarnings(as.integer(dm$year))
dm$yday <- suppressWarnings(as.integer(dm$yday))
dm$tmax <- suppressWarnings(as.numeric(dm$tmax))
st$date <- as.Date(st$LOCAL_DATE)
st$obs <- suppressWarnings(as.numeric(st$MAX_TEMPERATURE))

if (anyNA(dm$year) || anyNA(dm$yday)) {
  stop("Daymet contains missing or invalid year/yday values.")
}
if (anyNA(st$date)) {
  stop("ECCC LOCAL_DATE contains missing or invalid dates.")
}
if (any(dm$yday < 1L | dm$yday > 365L)) {
  stop("Daymet yday must be between 1 and 365.")
}
if (anyDuplicated(paste(dm$year, dm$yday))) {
  stop("Duplicate Daymet year/yday records detected.")
}
if (anyDuplicated(st$date)) {
  stop("Duplicate ECCC LOCAL_DATE records detected; resolve duplicates first.")
}

# Preserve flags in the raw CSV. Exclude missing-value ("M") flags where the
# flag field exists; estimated values are retained and can be reviewed.
if ("MAX_TEMPERATURE_FLAG" %in% names(st)) {
  st$flag <- trimws(as.character(st$MAX_TEMPERATURE_FLAG))
  st$obs[!is.na(st$flag) & toupper(st$flag) == "M"] <- NA_real_
} else {
  st$flag <- NA_character_
  message(
    "ECCC quality control: MAX_TEMPERATURE_FLAG was not present ",
    "in the downloaded file. No flag-based filtering was possible. ",
    "The original MAX_TEMPERATURE values have been retained."
  )
}

# Daymet uses a 365-record calendar. In leap years, yday 60 is February 29
# and December 31 is omitted. Therefore yday maps directly from January 1;
# do not shift dates after February 28.
dm$date <- as.Date(sprintf("%04d-01-01", dm$year)) + dm$yday - 1L

study_start <- as.Date(sprintf("%d-01-01", START_YEAR))
study_end <- as.Date(sprintf("%d-12-31", END_YEAR))
dm <- dm[dm$date >= study_start & dm$date <= study_end, ]
st <- st[st$date >= study_start & st$date <= study_end, ]

if (nrow(dm) == 0L || nrow(st) == 0L) {
  stop("No records remain within the configured study period.")
}

# Basic value-range checks are screening checks, not independent validation.
range_check <- function(x, lower = -60, upper = 60) {
  x <- x[is.finite(x)]
  if (length(x) == 0L) {
    return(c(minimum = NA_real_, maximum = NA_real_, plausible = 0))
  }
  c(
    minimum = min(x),
    maximum = max(x),
    plausible = as.numeric(min(x) >= lower && max(x) <= upper)
  )
}

expected_daymet <- 365L * (END_YEAR - START_YEAR + 1L)
expected_calendar <- as.integer(study_end - study_start) + 1L

dm_range <- range_check(dm$tmax)
st_range <- range_check(st$obs)

retrieval_checks <- data.frame(
  Dataset = c("Daymet V4 R1", "ECCC climate-daily"),
  Records = c(nrow(dm), nrow(st)),
  Expected_records = c(expected_daymet, expected_calendar),
  Missing_Tmax = c(sum(!is.finite(dm$tmax)), sum(!is.finite(st$obs))),
  Minimum_Tmax_C = c(
    as.numeric(dm_range["minimum"]), as.numeric(st_range["minimum"])
  ),
  Maximum_Tmax_C = c(
    as.numeric(dm_range["maximum"]), as.numeric(st_range["maximum"])
  ),
  Plausible_range = c(
    as.logical(dm_range["plausible"]), as.logical(st_range["plausible"])
  )
)
utils::write.csv(
  retrieval_checks,
  file.path(RESULTS_DIR, "retrieval_checks.csv"),
  row.names = FALSE
)
print(retrieval_checks)

if (!all(retrieval_checks$Plausible_range)) {
  stop("One or more Tmax series failed the broad -60 to 60 degrees C screen.")
}
if (nrow(dm) > expected_daymet) {
  stop("Daymet has more than the expected 365 records per study year.")
}
if (any(!dm$year %in% START_YEAR:END_YEAR)) {
  stop("Daymet contains records outside the configured study years.")
}

# =============================================================================
# 4. SITE METADATA AND DATA CARD
# =============================================================================

# Retrieve ECCC station metadata only during retrieval mode, then cache it
# for offline runs. Field names can vary by GeoMet release; the script
# searches common alternatives and leaves unknown values as NA.
first_existing_value <- function(x, candidates) {
  hit <- candidates[candidates %in% names(x)]
  if (length(hit) == 0L || nrow(x) == 0L) return(NA)
  x[[hit[1]]][1]
}

station_metadata_file <- file.path(
  RAW_DIR, paste0("eccc_station_metadata_", CLIMATE_ID, ".csv")
)

station_metadata <- data.frame()

if (RUN_DOWNLOADS) {
  station_metadata <- tryCatch(
    geomet_items(
      "climate-stations",
      list(CLIMATE_IDENTIFIER = CLIMATE_ID)
    ),
    error = function(e) {
      warning("Could not retrieve station metadata: ", conditionMessage(e))
      data.frame()
    }
  )
  
  if (nrow(station_metadata) > 0L) {
    utils::write.csv(
      station_metadata, station_metadata_file,
      row.names = FALSE, na = ""
    )
    message("Saved ECCC station metadata: ", station_metadata_file)
  }
} else if (file.exists(station_metadata_file)) {
  station_metadata <- read.csv(
    station_metadata_file, stringsAsFactors = FALSE,
    check.names = FALSE
  )
  message("Using cached ECCC station metadata: ", station_metadata_file)
} else {
  message(
    "Offline mode: no cached ECCC station metadata found; ",
    "station name/coordinates/elevation will remain unavailable."
  )
}

station_name <- as.character(first_existing_value(
  station_metadata,
  c("STATION_NAME", "NAME", "name")
))
station_lat <- suppressWarnings(as.numeric(first_existing_value(
  station_metadata, c("LATITUDE", "latitude", "lat")
)))
station_lon <- suppressWarnings(as.numeric(first_existing_value(
  station_metadata, c("LONGITUDE", "longitude", "lon")
)))
station_elevation <- suppressWarnings(as.numeric(first_existing_value(
  station_metadata, c("ELEVATION", "elevation", "elev")
)))

# Do not assume coordinate scaling. If metadata coordinates are not in
# plausible decimal-degree ranges, preserve them and flag for manual review.
coordinate_review <- (
  is.finite(station_lat) && is.finite(station_lon) &&
    station_lat >= -90 && station_lat <= 90 &&
    station_lon >= -180 && station_lon <= 180
)

haversine_km <- function(lat1, lon1, lat2, lon2) {
  if (!all(is.finite(c(lat1, lon1, lat2, lon2)))) return(NA_real_)
  rad <- pi / 180
  dlat <- (lat2 - lat1) * rad
  dlon <- (lon2 - lon1) * rad
  a <- sin(dlat / 2)^2 +
    cos(lat1 * rad) * cos(lat2 * rad) * sin(dlon / 2)^2
  6371.0088 * 2 * atan2(sqrt(a), sqrt(1 - a))
}

station_to_query_km <- if (coordinate_review) {
  haversine_km(station_lat, station_lon, LAT, LON)
} else {
  NA_real_
}

metadata <- data.frame(
  Dataset = c("ECCC climate-daily station", "Daymet V4 R1 query point"),
  Identifier_or_location = c(
    paste0("Climate ID ", CLIMATE_ID),
    sprintf("Requested point %.6f, %.6f", LAT, LON)
  ),
  Station_name = c(station_name, NA_character_),
  Latitude = c(station_lat, LAT),
  Longitude = c(station_lon, LON),
  Elevation_m = c(station_elevation, NA_real_),
  Distance_between_locations_km = c(station_to_query_km, NA_real_),
  Metadata_coordinate_check = c(coordinate_review, TRUE),
  stringsAsFactors = FALSE
)
utils::write.csv(
  metadata, file.path(RESULTS_DIR, "site_metadata.csv"), row.names = FALSE
)

# Create a concise, editable data card. Confirm the terms/licence and the
# station metadata against the source documentation before submission.
data_card <- c(
  "# Data card: Vancouver daily maximum temperature comparison",
  "",
  "## Study",
  sprintf("Study period: %d-01-01 to %d-12-31.", START_YEAR, END_YEAR),
  sprintf("Daymet requested point: %.6f N, %.6f W (longitude %.6f).",
          LAT, abs(LON), LON),
  sprintf("ECCC Climate Identifier: %s.", CLIMATE_ID),
  if (!is.na(station_name)) {
    paste0("ECCC station name returned by GeoMet: ", station_name, ".")
  } else {
    "ECCC station name: not resolved by the metadata query; verify manually."
  },
  "",
  "## Daymet source",
  "Product: Daymet V4 R1, single-pixel API.",
  "Variables downloaded: prcp, tmax, tmin.",
  "Analysis variable: tmax, degrees Celsius, as documented for Daymet V4 R1.",
  "Original API response header was not archived with the existing raw CSV.",
  "Spatial resolution: approximately 1 km; North American domain.",
  "Calendar: 365 records per year; in leap years February 29 is retained and December 31 is omitted.",
  paste0(
    "Request pattern: https://daymet.ornl.gov/single-pixel/api/data?",
    "lat={latitude}&lon={longitude}&vars=prcp,tmax,tmin&years={year}"
  ),
  "",
  "## ECCC source",
  "Product: ECCC GeoMet climate-daily collection.",
  "Analysis variable: MAX_TEMPERATURE; expected unit is degrees Celsius.",
  paste0(
    "Request collection: https://api.weather.gc.ca/collections/",
    "climate-daily/items"
  ),
  paste0("Filter: CLIMATE_IDENTIFIER=", CLIMATE_ID, "."),
  paste0("Date interval: ", START_YEAR, "-01-01/", END_YEAR, "-12-31."),
  "",
  "## Retrieval and reproducibility",
  paste0("Retrieval script: this R file; retrieval enabled only when RUN_DOWNLOADS=TRUE."),
  paste0("Raw files: ", RAW_DIR, "."),
  "REQUESTS.jsonl records data request URLs, retrieval timestamp, method and SHA-256.",
  "The retrieval route requires jsonlite and digest. The offline analysis uses base R.",
  "",
  "## Licensing and terms",
  "Daymet: review the ORNL DAAC Daymet data citation, licence and terms before redistribution.",
  "ECCC: review Environment and Climate Change Canada's Open Government Licence and GeoMet terms.",
  "Do not redistribute source data until the applicable terms have been checked.",
  "",
  "## Limitations and checks still requiring human confirmation",
  "- Confirm the ECCC station name, decimal-degree coordinates and elevation in the official station metadata.",
  "- Confirm the Daymet grid-cell location/elevation from product metadata if required; the API point is not itself a verified grid-cell-centre coordinate.",
  "- Daymet tmax units are documented as degrees Celsius; the original API response header was not archived.",
  "- Confirm ECCC MAX_TEMPERATURE units and any applicable quality flags against the official field documentation.",
  "- Independently compare at least one selected daily value with the source portal/API output.",
  "- Confirm whether ECCC LOCAL_DATE and Daymet daily values represent the same 24-hour observation window.",
  "- Determine whether the selected ECCC station contributed to Daymet interpolation; independence is not assumed."
)
writeLines(data_card, file.path(DOCS_DIR, "DATA_CARD.md"))

source_file <- sub("\\.csv$", "_source.txt", dm_file)
if (file.exists(source_file)) {
  cat("\nDAYMET SOURCE/PROVENANCE HEADER\n")
  cat(paste(
    head(readLines(source_file, warn = FALSE), 15),
    collapse = "\n"
  ), "\n")
} else {
  message(
    "Daymet source header was not archived with the existing CSV. ",
    "The analysis uses the Daymet V4 R1 documented tmax variable ",
    "and its degrees Celsius units. The original API response header ",
    "is unavailable for this offline run."
  )
}

cat(
  "\nExpected temperature units: degrees C for Daymet tmax and ",
  "ECCC MAX_TEMPERATURE. Verify against the source metadata/header.\n",
  sep = ""
)

# =============================================================================
# 5. TASK 3(A): TEMPORAL ALIGNMENT AND COMPLETENESS
# =============================================================================

grid_data <- data.frame(date = dm$date, grid = dm$tmax)
obs_data <- data.frame(date = st$date, obs = st$obs)

calendar <- data.frame(
  date = seq(study_start, study_end, by = "day")
)
matched <- merge(calendar, obs_data, by = "date", all.x = TRUE, sort = TRUE)
matched <- merge(matched, grid_data, by = "date", all.x = TRUE, sort = TRUE)
matched$year <- as.integer(format(matched$date, "%Y"))
matched$month <- as.integer(format(matched$date, "%m"))
matched$paired <- is.finite(matched$obs) & is.finite(matched$grid)

if (nrow(matched) != expected_calendar) {
  stop("Calendar alignment did not produce the expected number of dates.")
}

annual_completeness <- do.call(rbind, lapply(
  split(matched, matched$year),
  function(x) {
    eccc_fraction <- mean(is.finite(x$obs))
    daymet_fraction <- mean(is.finite(x$grid))
    paired_fraction <- mean(x$paired)
    data.frame(
      year = x$year[1],
      expected_days = nrow(x),
      ECCC_valid_days = sum(is.finite(x$obs)),
      ECCC_completeness_pct = 100 * eccc_fraction,
      Daymet_valid_days = sum(is.finite(x$grid)),
      Daymet_completeness_pct = 100 * daymet_fraction,
      paired_days = sum(x$paired),
      paired_completeness_pct = 100 * paired_fraction,
      eligible = (
        eccc_fraction >= MIN_COMPLETENESS &&
          daymet_fraction >= MIN_COMPLETENESS
      )
    )
  }
))
rownames(annual_completeness) <- NULL
utils::write.csv(
  annual_completeness,
  file.path(RESULTS_DIR, "annual_completeness.csv"),
  row.names = FALSE
)

cat("\nANNUAL COMPLETENESS\n")
print(annual_completeness, row.names = FALSE)

eligible_years <- annual_completeness$year[annual_completeness$eligible]
if (length(eligible_years) < MIN_ELIGIBLE_YEARS) {
  stop(
    "Only ", length(eligible_years), " years meet the separate ",
    "90% completeness threshold for both datasets. At least ",
    MIN_ELIGIBLE_YEARS, " years are required by the assignment."
  )
}

# Paired records in eligible years are used for the statistics.
df <- matched[
  matched$year %in% eligible_years & matched$paired,
  c("date", "year", "month", "obs", "grid")
]
df <- df[order(df$date), ]
rownames(df) <- NULL

if (nrow(df) < 2L) stop("No usable paired daily data remain.")

cat("\nTASK 3(A): ALIGNMENT SUMMARY\n")
cat("Calendar dates:", nrow(calendar), "\n")
cat("Paired daily records in eligible years:", nrow(df), "\n")
cat("Eligible years:", paste(eligible_years, collapse = ", "), "\n")
cat("Paired period:", as.character(min(df$date)), "to",
    as.character(max(df$date)), "\n")

utils::write.csv(
  df, file.path(RESULTS_DIR, "aligned_daily_data.csv"), row.names = FALSE
)

# =============================================================================
# 6. TASK 3(B): DAILY STATISTICAL COMPARISON
# =============================================================================

bt <- bias_table(df$obs, df$grid)
ci <- bootstrap_bias_by_year(
  df, B = BOOTSTRAP_REPS, seed = SEED
)

summary_table <- data.frame(
  Statistic = c(
    "Number of eligible years",
    "Number of paired daily records",
    "Mean ECCC Tmax (degrees C)",
    "Mean Daymet Tmax (degrees C)",
    "Mean bias: Daymet minus ECCC (degrees C)",
    "Year-block bootstrap 95% CI lower (degrees C)",
    "Year-block bootstrap 95% CI upper (degrees C)",
    "Pearson correlation",
    "Spearman correlation",
    "RMSE (degrees C)"
  ),
  Value = c(
    length(eligible_years), nrow(df),
    bt$mean_obs, bt$mean_grid, bt$bias,
    ci["lower"], ci["upper"],
    bt$pearson, bt$spearman, bt$rmse
  )
)
utils::write.csv(
  summary_table, file.path(RESULTS_DIR, "compare_table.csv"),
  row.names = FALSE
)

cat("\nOVERALL DAILY STATISTICS\n")
print(summary_table, row.names = FALSE)

# =============================================================================
# 7. TASK 3(A): DAILY TIME SERIES AND SCATTER PLOT
# =============================================================================

# Keep unmatched dates as NA in the time-series plot so lines break at gaps.
plot_data <- matched[matched$year %in% eligible_years, ]
plot_data <- plot_data[order(plot_data$date), ]

png(
  file.path(FIGURES_DIR, "compare.png"),
  width = 2200, height = 850, res = 160
)
par(mfrow = c(1, 2), mar = c(4.5, 4.5, 3.5, 1), oma = c(0, 0, 2, 0))

plot(
  plot_data$date, plot_data$obs, type = "l",
  col = "steelblue", lwd = 0.8,
  xlab = "Date",
  ylab = "Daily maximum temperature (degrees C)",
  main = "(a) Daily Tmax time series"
)
lines(plot_data$date, plot_data$grid, col = "darkorange", lwd = 0.8)
legend(
  "topleft",
  legend = c("ECCC station", "Daymet V4 R1"),
  col = c("steelblue", "darkorange"),
  lty = 1, lwd = 1.5, bty = "n"
)
grid(col = "grey85")

plot(
  df$obs, df$grid, pch = 16, cex = 0.5,
  col = grDevices::rgb(70/255, 130/255, 180/255, alpha = 0.30),
  xlab = "ECCC observed Tmax (degrees C)",
  ylab = "Daymet gridded Tmax (degrees C)",
  main = "(b) Daymet vs ECCC",
  asp = 1
)
abline(0, 1, lty = 2, lwd = 1.5, col = "black")
legend("topleft", legend = "1:1 line", lty = 2,
       col = "black", bty = "n")
grid(col = "grey85")
mtext(
  sprintf(
    "Daily Maximum Temperature: ECCC Climate ID %s, %d-%d",
    CLIMATE_ID, START_YEAR, END_YEAR
  ),
  outer = TRUE, cex = 1.1, font = 2
)
dev.off()

# =============================================================================
# 8. TASK 3(B): MONTHLY SEASONAL CLIMATOLOGY
# =============================================================================

# First calculate each year/month mean. Require at least 90% of that month's
# calendar days to be paired before including that year/month in the climatology.
df$year_month <- paste(df$year, df$month, sep = "-")
monthly_rows <- lapply(split(df, df$year_month), function(x) {
  year <- x$year[1]
  month <- x$month[1]
  month_start <- as.Date(sprintf("%04d-%02d-01", year, month))
  next_month <- if (month == 12L) {
    as.Date(sprintf("%04d-01-01", year + 1L))
  } else {
    as.Date(sprintf("%04d-%02d-01", year, month + 1L))
  }
  expected_month_days <- as.integer(next_month - month_start)
  paired_days <- nrow(x)
  data.frame(
    year = year,
    month = month,
    expected_days = expected_month_days,
    paired_days = paired_days,
    paired_completeness = paired_days / expected_month_days,
    obs = mean(x$obs),
    grid = mean(x$grid)
  )
})
monthly_by_year <- do.call(rbind, monthly_rows)
monthly_by_year <- monthly_by_year[
  monthly_by_year$paired_completeness >= MIN_COMPLETENESS, ]
rownames(monthly_by_year) <- NULL

if (nrow(monthly_by_year) == 0L) {
  stop("No year-month groups meet the 90% paired completeness threshold.")
}
utils::write.csv(
  monthly_by_year,
  file.path(RESULTS_DIR, "monthly_by_year.csv"),
  row.names = FALSE
)

seasonal <- do.call(rbind, lapply(
  split(monthly_by_year, monthly_by_year$month),
  function(x) {
    data.frame(
      Month = x$month[1],
      ECCC_Tmax = mean(x$obs),
      Daymet_Tmax = mean(x$grid),
      Years_in_monthly_mean = nrow(x)
    )
  }
))
seasonal <- seasonal[order(seasonal$Month), ]
rownames(seasonal) <- NULL
seasonal$Bias <- seasonal$Daymet_Tmax - seasonal$ECCC_Tmax
seasonal$Month_Name <- month.abb[seasonal$Month]

utils::write.csv(
  seasonal, file.path(RESULTS_DIR, "seasonal_cycle.csv"),
  row.names = FALSE
)
cat("\nMONTHLY SEASONAL CLIMATOLOGY\n")
print(seasonal, row.names = FALSE)

if (nrow(seasonal) != 12L) {
  warning(
    "The seasonal climatology does not contain all 12 months. ",
    "Inspect monthly_by_year.csv and report the missing months."
  )
}

png(
  file.path(FIGURES_DIR, "seasonal_cycle.png"),
  width = 1500, height = 850, res = 160
)
plot(
  seasonal$Month, seasonal$ECCC_Tmax,
  type = "o", pch = 16, lwd = 2, col = "steelblue",
  xaxt = "n", xlim = c(1, 12),
  ylim = range(c(seasonal$ECCC_Tmax, seasonal$Daymet_Tmax),
               finite = TRUE),
  xlab = "Month",
  ylab = "Mean daily maximum temperature (degrees C)",
  main = paste0(
    "Seasonal Cycle of Daily Maximum Temperature\n",
    "ECCC Climate ID ", CLIMATE_ID, ", ", START_YEAR, "-", END_YEAR
  )
)
axis(1, at = 1:12, labels = month.abb)
lines(
  seasonal$Month, seasonal$Daymet_Tmax,
  type = "o", pch = 15, lwd = 2, lty = 2, col = "darkorange"
)
legend(
  "topleft",
  legend = c("ECCC station", "Daymet V4 R1"),
  col = c("steelblue", "darkorange"),
  pch = c(16, 15), lty = c(1, 2), lwd = 2, bty = "n"
)
grid(col = "grey85")
dev.off()

# =============================================================================
# 9. TASK 3(D): FITNESS-FOR-PURPOSE INTERPRETATION
# =============================================================================

spring <- seasonal[seasonal$Month %in% c(3L, 4L, 5L), ]
utils::write.csv(
  spring, file.path(RESULTS_DIR, "spring_seasonal_cycle.csv"),
  row.names = FALSE
)

spring_bias_range <- if (nrow(spring) > 0L &&
                         any(is.finite(spring$Bias))) {
  range(spring$Bias, finite = TRUE)
} else {
  c(NA_real_, NA_real_)
}

station_label <- if (!is.na(station_name) && nzchar(station_name)) {
  station_name
} else {
  paste("ECCC station, Climate ID", CLIMATE_ID)
}

reviewer_paragraph <- paste(
  sprintf(
    paste0(
      "Daymet V4 R1 daily maximum temperature was compared with ",
      "%s observations for %d-%d. Years were retained only when at least ",
      "%.0f%% of calendar days were valid in each dataset; %d of %d years ",
      "met this criterion, providing %d paired daily records."
    ),
    station_label, START_YEAR, END_YEAR,
    MIN_COMPLETENESS * 100,
    length(eligible_years), END_YEAR - START_YEAR + 1L, nrow(df)
  ),
  sprintf(
    paste0(
      "Mean ECCC Tmax was %.3f degrees C and mean Daymet Tmax was ",
      "%.3f degrees C. Mean bias (Daymet minus ECCC) was %+.3f degrees C, ",
      "with a 95%% year-block bootstrap confidence interval of ",
      "[%.3f, %.3f] degrees C."
    ),
    bt$mean_obs, bt$mean_grid, bt$bias, ci["lower"], ci["upper"]
  ),
  sprintf(
    paste0(
      "Pearson correlation was %.3f, Spearman correlation was %.3f, ",
      "and RMSE was %.3f degrees C."
    ),
    bt$pearson, bt$spearman, bt$rmse
  ),
  if (all(is.finite(spring_bias_range))) {
    sprintf(
      paste0(
        "For March-May, the monthly mean biases ranged from %+.3f to ",
        "%+.3f degrees C."
      ),
      spring_bias_range[1], spring_bias_range[2]
    )
  } else {
    "A complete March-May seasonal bias range could not be calculated."
  },
  paste0(
    "These statistics describe agreement between the selected Daymet ",
    "grid-cell series and one ECCC station; they do not establish accuracy ",
    "throughout the Vancouver region. Daymet is a gridded product, whereas ",
    "the ECCC measurement is a point observation, so differences in spatial ",
    "support, terrain, exposure and elevation can contribute to disagreement. ",
    "Station and grid-cell elevations were not assumed where metadata were ",
    "unavailable. Matching LOCAL_DATE to the Daymet calendar aligns date ",
    "labels but does not prove that both products represent identical ",
    "24-hour observation windows. The station's contribution to Daymet's ",
    "interpolation inputs has not been established, so this comparison should ",
    "not automatically be described as independent validation. The results ",
    "may support cautious use of Daymet for broad daily Tmax patterns at this ",
    "location, but an additive adjustment should not be applied to daily ",
    "extremes or threshold-based applications without further validation."
  ),
  sep = " "
)

writeLines(
  reviewer_paragraph,
  file.path(DOCS_DIR, "task3_reviewer_paragraph.txt")
)

# =============================================================================
# 10. FINAL SUMMARY, PROVENANCE CHECKS, AND OUTPUT VALIDATION
# =============================================================================

cat("\n============================================\n")
cat("TASK 3 SUMMARY\n")
cat("============================================\n")
cat("Eligible years:", paste(eligible_years, collapse = ", "), "\n")
cat("Paired daily records:", nrow(df), "\n")
cat("Mean ECCC Tmax:", round(bt$mean_obs, 3), "degrees C\n")
cat("Mean Daymet Tmax:", round(bt$mean_grid, 3), "degrees C\n")
cat("Bias (Daymet - ECCC):", round(bt$bias, 3), "degrees C\n")
cat(
  "95% year-block bootstrap CI:",
  round(ci["lower"], 3), "to", round(ci["upper"], 3), "degrees C\n"
)
cat("Pearson:", round(bt$pearson, 4), "\n")
cat("Spearman:", round(bt$spearman, 4), "\n")
cat("RMSE:", round(bt$rmse, 3), "degrees C\n\n")
cat("FITNESS-FOR-PURPOSE INTERPRETATION\n")
cat(reviewer_paragraph, "\n")

required_outputs <- c(
  file.path(RESULTS_DIR, "retrieval_checks.csv"),
  file.path(RESULTS_DIR, "site_metadata.csv"),
  file.path(RESULTS_DIR, "annual_completeness.csv"),
  file.path(RESULTS_DIR, "aligned_daily_data.csv"),
  file.path(RESULTS_DIR, "compare_table.csv"),
  file.path(RESULTS_DIR, "monthly_by_year.csv"),
  file.path(RESULTS_DIR, "seasonal_cycle.csv"),
  file.path(RESULTS_DIR, "spring_seasonal_cycle.csv"),
  file.path(FIGURES_DIR, "compare.png"),
  file.path(FIGURES_DIR, "seasonal_cycle.png"),
  file.path(DOCS_DIR, "DATA_CARD.md"),
  file.path(DOCS_DIR, "task3_reviewer_paragraph.txt")
)

if (RUN_DOWNLOADS) {
  required_outputs <- c(
    required_outputs,
    file.path(RESULTS_DIR, "provenance_checks.csv"),
    requests_file
  )
}

missing_outputs <- required_outputs[!file.exists(required_outputs)]
if (length(missing_outputs) > 0L) {
  stop(
    "One or more expected output files were not created:\n",
    paste(missing_outputs, collapse = "\n")
  )
}

if (nrow(df) == 0L ||
    any(!is.finite(c(bt$mean_obs, bt$mean_grid, bt$bias, bt$rmse)))) {
  stop("Final analysis checks failed: empty data or non-finite statistics.")
}

if (RUN_DOWNLOADS) {
  if (!file.exists(requests_file)) {
    stop("REQUESTS.jsonl is missing after retrieval.")
  }
  if (!requireNamespace("digest", quietly = TRUE)) {
    stop("Package 'digest' is needed to verify REQUESTS.jsonl checksums.")
  }
  
  request_lines <- readLines(requests_file, warn = FALSE)
  request_objects <- lapply(request_lines, jsonlite::fromJSON)
  checksum_results <- do.call(rbind, lapply(request_objects, function(rec) {
    actual <- digest::digest(
      file = file.path(RAW_DIR, rec$file),
      algo = "sha256",
      serialize = FALSE
    )
    data.frame(
      File = rec$file,
      Expected_SHA256 = rec$sha256,
      Actual_SHA256 = actual,
      Verified = identical(actual, rec$sha256)
    )
  }))
  print(checksum_results)
  if (!all(checksum_results$Verified)) {
    stop("Final provenance checksum verification failed.")
  }
}

cat("\nALL ANALYSIS CHECKS PASSED\n")
cat("Outputs:\n", paste(required_outputs, collapse = "\n"), "\n")
cat("\nOffline mode: ", !RUN_DOWNLOADS, "\n", sep = "")
cat("Random seed: ", SEED, "\n", sep = "")
