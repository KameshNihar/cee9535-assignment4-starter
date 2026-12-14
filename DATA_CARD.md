# Data card: gridded product

| Field | Entry |
|---|---|
| Dataset name and version | Daymet Daily Surface Weather Data on a 1-km Grid for North America, Version 4 R1 |
| Provider and citation (with DOI) | ORNL DAAC; Thornton, M.M., et al. (2022), https://doi.org/10.3334/ORNLDAAC/2129 |
| Variables, units as stated in the metadata | prcp (mm/day), tmax and tmin (degrees C) |
| Spatial coverage and resolution; the point or box retrieved | North America, approximately 1 km; requested point at 49.295353° N, 123.121869° W (longitude -123.121869) |
| Temporal coverage and step; the period retrieved | 2015-01-01 to 2024-12-31, daily (365-day calendar); 2015 to 2024 retrieved |
| Access route (API, client and client version) | Daymet Single Pixel Extraction API (https://daymet.ornl.gov/single-pixel/api/data), requested by the R retrieval script |
| Exact query | One request per year: lat=49.295353, lon=-123.121869, vars=prcp,tmax,tmin, years={year} |
| Date and time of the request (UTC) | Retrieval timestamp recorded in REQUESTS.jsonl when RUN_DOWNLOADS=TRUE |
| Licence, linked, with attribution and redistribution conditions | Review the ORNL DAAC Daymet data citation, licence and terms before redistribution; do not redistribute source data until the applicable terms have been checked |
| Known limitations the provider states | Interpolated from weather stations; 365 records per year; in leap years February 29 is retained and December 31 is omitted |
| Conversions applied after retrieval | No unit conversions; tmax retained in degrees Celsius |
| Retrieval checks performed | Request URLs, retrieval timestamp, method and SHA-256 checksum recorded in REQUESTS.jsonl when retrieval is enabled; original API response header was not archived with the existing raw CSV |

## Observed series used for the comparison

| Field | Entry |
|---|---|
| Station or gauge identifier and name | ECCC Climate Identifier 1108446; station name not resolved by the metadata query and requires manual verification |
| Provider and licence | Environment and Climate Change Canada (ECCC), GeoMet climate-daily collection; review the Open Government Licence – Canada and GeoMet terms before redistribution |
| Period and completeness | 2015-01-01 to 2024-12-31; 3,653 ECCC records, including 46 missing Tmax values; 3,604 paired daily records with Daymet |
| Distance and elevation difference from the gridded point or basin | ECCC station coordinates and elevation were not resolved by the metadata query; verify the station location and elevation before calculating spatial differences |
