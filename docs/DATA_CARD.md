# Data card: Vancouver daily maximum temperature comparison

## Study
Study period: 2015-01-01 to 2024-12-31.
Daymet requested point: 49.295353 N, 123.121869 W (longitude -123.121869).
ECCC Climate Identifier: 1108446.
ECCC station name: not resolved by the metadata query; verify manually.

## Daymet source
Product: Daymet V4 R1, single-pixel API.
Variables downloaded: prcp, tmax, tmin.
Analysis variable: tmax, degrees Celsius, as documented for Daymet V4 R1.
Original API response header was not archived with the existing raw CSV.
Spatial resolution: approximately 1 km; North American domain.
Calendar: 365 records per year; in leap years February 29 is retained and December 31 is omitted.
Request pattern: https://daymet.ornl.gov/single-pixel/api/data?lat={latitude}&lon={longitude}&vars=prcp,tmax,tmin&years={year}

## ECCC source
Product: ECCC GeoMet climate-daily collection.
Analysis variable: MAX_TEMPERATURE; expected unit is degrees Celsius.
Request collection: https://api.weather.gc.ca/collections/climate-daily/items
Filter: CLIMATE_IDENTIFIER=1108446.
Date interval: 2015-01-01/2024-12-31.

## Retrieval and reproducibility
Retrieval script: this R file; retrieval enabled only when RUN_DOWNLOADS=TRUE.
Raw files: data/raw.
REQUESTS.jsonl records data request URLs, retrieval timestamp, method and SHA-256.
The retrieval route requires jsonlite and digest. The offline analysis uses base R.

## Licensing and terms
Daymet: review the ORNL DAAC Daymet data citation, licence and terms before redistribution.
ECCC: review Environment and Climate Change Canada's Open Government Licence and GeoMet terms.
Do not redistribute source data until the applicable terms have been checked.

## Limitations and checks still requiring human confirmation
- Confirm the ECCC station name, decimal-degree coordinates and elevation in the official station metadata.
- Confirm the Daymet grid-cell location/elevation from product metadata if required; the API point is not itself a verified grid-cell-centre coordinate.
- Daymet tmax units are documented as degrees Celsius; the original API response header was not archived.
- Confirm ECCC MAX_TEMPERATURE units and any applicable quality flags against the official field documentation.
- Independently compare at least one selected daily value with the source portal/API output.
- Confirm whether ECCC LOCAL_DATE and Daymet daily values represent the same 24-hour observation window.
- Determine whether the selected ECCC station contributed to Daymet interpolation; independence is not assumed.
