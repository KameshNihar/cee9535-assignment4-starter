# Data card: gridded product

| Field | Entry |
|---|---|
| Dataset name and version | Daymet Daily Surface Weather Data on a 1-km Grid for North America, Version 4 R1 |
| Provider and citation (with DOI) | ORNL DAAC; Thornton, M.M., et al. (2022), https://doi.org/10.3334/ORNLDAAC/2129 |
| Variables, units as stated in the metadata | prcp (mm/day), tmax and tmin (degrees C) |
| Spatial coverage and resolution; the point or box retrieved | North America, 1 km; 22 grid points on a regular grid inside the WSC basin polygon of 02GA010 (Nith River near Canning, 1,035 km²), averaged day by day |
| Temporal coverage and step; the period retrieved | 1980 to present, daily (365-day calendar); 1980 to 2025 retrieved |
| Access route (API, client and client version) | Daymet Single Pixel Extraction API (https://daymet.ornl.gov/single-pixel/api/data), requested from a browser script |
| Exact query | one request per point: lat, lon, vars=prcp,tmax,tmin, start=1980-01-01, end=2025-12-31 (point list in the Lecture 8 kit, A3_basins_and_points.json) |
| Date and time of the request (UTC) | 15 November 2026 |
| Licence, linked, with attribution and redistribution conditions | Daymet data are freely available; cite the dataset DOI; redistribution of derived basin averages with citation is permitted |
| Known limitations the provider states | interpolation from stations; 31 December dropped in leap years |
| Conversions applied after retrieval | none (mm/day kept); leap-day gap filled with zero precipitation in the Lecture 8 kit |
| Retrieval checks performed | 16,790 daily rows for 46 years of 365 days (expected 16,790); units from the API header; one day checked against the Daymet web viewer |

## Observed series used for the comparison
| Field | Entry |
|---|---|
| Station or gauge identifier and name | 1108446 Vancouver Harbor (London, Ontario) |
| Provider and licence | ECCC Engineering Climate Datasets, IDF v3.20 (2021), Table 1, annual maximum 24-hour rainfall; Open Government Licence – Canada |
| Period and completeness | 1943 to 2017; 2002 missing; 37 years common with the gridded series (1980 to 2017) |
| Distance and elevation difference from the gridded point or basin | about 25 km south-west of the basin; station 278 m, basin 280 to 400 m |
