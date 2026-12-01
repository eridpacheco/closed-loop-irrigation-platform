# Data

The software in this repository is released under the MIT licence (`LICENSE`). The data files
under `data/` are not part of that licence: each keeps the licence of its source, given below.

## `data/clima/<site>/historico_horario_<start>_<end>.csv`: observed hourly weather

Hourly historical weather from **Open-Meteo** (Historical Weather API), downloaded with
`utils.download_openmeteo`. Open-Meteo data are licensed under
[Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/).
Attribution: *Weather data by [Open-Meteo.com](https://open-meteo.com/)*. Every column is in UTC;
`clima.load_timeseries` reads them. One file per site.

## `data/clima/sevilla_bioalverde/tigge_ensemble_<year>.csv` and `tigge_extremes_<year>.csv`: weather forecasts

Derived from the **TIGGE** archive (THORPEX Interactive Grand Global Ensemble), ECMWF forecasts,
downloaded from the ECMWF Data Store with `utils/tigge_download.py` and
`utils/download_tigge_extremes.py`, and converted to daily-loadable CSV by those scripts (the
conversion is described in `docs/forecast_rh_controller.md`, Section 9). The raw GRIB files are
not included; the scripts download them again.

The data are used and redistributed under the terms of the TIGGE licence. ECMWF must be
acknowledged as the source, and works based on these data must acknowledge TIGGE. The TIGGE
licence (rev. 2) of the ECMWF Data Store lists ECMWF data under
[CC BY 4.0](https://ecds.ecmwf.int/licences/tigge-licence); the licence page of ECMWF's web
service lists ECMWF's contribution under
[CC BY-NC 4.0](https://apps.ecmwf.int/datasets/licences/tigge/). Read both before any commercial
use. Attribution: *Contains modified ECMWF forecast data from the TIGGE archive.*
