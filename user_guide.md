# User Guide: HYDRUS-FAO56 Irrigation Simulator

This guide describes how to run, configure, check and extend the simulator. It is written for researchers who want to reproduce experiments, change agronomic or hydraulic parameters, and use the outputs for scientific analysis.

## Contents

1. [Purpose of the Simulator](#1-purpose-of-the-simulator)
2. [Quick Start](#2-quick-start)
3. [Architecture](#3-architecture)
4. [Configuration](#4-configuration)
5. [The Daily Simulation Cycle](#5-the-daily-simulation-cycle)
6. [Outputs and Analysis](#6-outputs-and-analysis)
7. [Recipes](#7-recipes)
8. [Extending the Code](#8-extending-the-code)
9. [Checks and Reproducibility](#9-checks-and-reproducibility)
10. [Quick Reference](#10-quick-reference)

---

## 1. Purpose of the Simulator

The repository implements a co-simulation platform for irrigation:

- **HYDRUS-1D** is the reference plant: it solves variably saturated flow and root water uptake.
- **Hourly FAO-56** is the plant model, a reduced-order description of the water reserve intended for control.
- **Irrigation controllers** act on the controlled variable they are given, the reserve by default or the water content or pressure head at a probe (Section 4.5): `pulse`, `manual`, `custom` or `forecast_rh`.
- **Virtual sensors** observe `theta(z)` or `h(z)` as though TDR/FDR probes or tensiometers were installed in the profile.

The motivation is to keep three questions apart:

1. What happens physically in the soil under a given irrigation strategy.
2. How well the FAO-56 plant model reproduces the reserve integrated from HYDRUS.
3. How the behaviour of the controller changes with soil, crop, weather, sensors or irrigation rules.

---

## 2. Quick Start

### 2.1 Requirements

- MATLAB R2020b or later.
- HYDRUS-1D v4.xx installed.
- The correct path to `H1D_CALC.exe` in `+cfg/config.m`.
- Hourly weather data under `data/clima/<location>/` for `forcing_mode="climate"`.

Default HYDRUS path:

```matlab
Ch.paths.hydrus_exec = 'C:/Program Files (x86)/PC-Progress/Hydrus-1D 4.xx/H1D_CALC.exe';
```

### 2.2 Running from MATLAB

From the MATLAB prompt, with the repository root as the working directory:

```matlab
main
```

Headless, from a shell:

```text
matlab.exe -sd <repository root> -batch "addpath('<repository root>'); run('main.m')"
```

`main.m` holds the configuration call and the complete flow. Edit that call and nothing else to
change the case. A smoke run, to check that MATLAB finds HYDRUS and the whole chain executes:

```matlab
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "fresa", "20-04-2023", "manual", ...
                          "forcing_mode", "climate", ...
                          "feedback_mode", "open_loop", ...
                          "test_mode", true, ...
                          "test_days", 5);
```

> **`test_mode=true` is a smoke test, not a short season.** It replaces the weather with
> **constant synthetic series**, so the system settles into a periodic cycle and the results can
> invert relative to real weather. Use it to prove the code runs; **read no result from it**. To
> simulate a shorter period with real weather, keep `test_mode=false` and choose a sowing date
> and crop whose cycle is short.

A first real run, once the smoke test passes, is the reference case of the study:

```matlab
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "pulse", ...
                          "forcing_mode", "climate", ...
                          "feedback_mode", "open_loop");
```

### 2.3 Arguments of `cfg.config`

```matlab
[Cs, Ch, Cf] = cfg.config(ubicacion, cultivo, fecha_siembra, controlador, options);
```

| Argument | Type | Example | Comment |
|---|---|---|---|
| `ubicacion` | string | `"sevilla_bioalverde"` | Must exist as a folder under `data/clima/`. |
| `cultivo` | string | `"fresa"` | Must exist in `+cfg/config_crop.m`. It also selects the Feddes root-uptake parameters of the reference plant (`cfg.feddes_catalog`, see the `"feddes"` option). |
| `fecha_siembra` | string | `"20-04-2023"` | Format `dd-MM-yyyy`; used to extract the month. |
| `controlador` | string | `"manual"` | `"pulse"`, `"manual"`, `"custom"` or `"forecast_rh"`. |

Name-value options:

| Option | Values | Default | Use |
|---|---|---|---|
| `"forcing_mode"` | `"climate"`, `"custom"` | `"climate"` | Source of ET0, precipitation and weather variables. |
| `"feedback_mode"` | `"open_loop"`, `"hydrus_state"`, `"sensor_estimator"` | `"open_loop"` | Source that corrects the plant-model state at the end of the day, and source of the controlled variable (Section 4.5). |
| `"simulation_mode"` | `"open_loop"`, `"close_loop"`, `"sensor_model"` | alias | Alias of `feedback_mode`: `open_loop` maps to `open_loop`, `close_loop` to `hydrus_state`, `sensor_model` to `sensor_estimator`. |
| `"test_mode"` | `true`, `false` | `false` | Switches to constant synthetic weather. |
| `"feddes"` | `"catalogo"`, `"fijo"` | `"catalogo"` | Where the Feddes parameters of HYDRUS come from. `"catalogo"` takes them from `cfg.feddes_catalog` for the case's crop, transcribed from Wesseling (1991) and Taylor and Ashcroft (1972), the tables the HYDRUS interface uses. A crop without an entry -- **pepper has none in either table** -- gets the Lettuce set as a declared reserve, with a warning, recorded in `Ch.feddes_catalogo`. `"fijo"` keeps the set in `+cfg/config_hydrus.m` (for lettuce and pepper it is the set the catalogue gives). P3 also sets the FAO-56 wilting point, so a crop whose P3 is not -16000 cm moves the FAO TAW. |
| `"test_days"` | integer | `5` in the current file | Days simulated when `test_mode=true`. |

`feedback_mode="sensor_estimator"` reconstructs the reserve from a point virtual sensor (see Section 3.3).

---

## 3. Architecture

### 3.1 Package Layout

| Package | Role |
|---|---|
| `+cfg` | Builds the configuration, one domain per file. |
| `+sim` | Orchestrates the complete simulation. |
| `+clima` | Reads real, test or custom weather data. |
| `+fao` | Hourly FAO-56 model, crop curves and hydraulic utilities. |
| `+hydrus` | Writes the HYDRUS files, runs the solver and reads the outputs. |
| `+control` | Irrigation controllers and temporal distribution of the applied depth. |
| `+plots` | Post-simulation figures. |
| `+utils` | Data download and post-simulation analysis. |

### 3.2 The Three Configuration Structures

The public API returns three structures:

| Struct | Domain | Main content |
|---|---|---|
| `Cs` | Simulation case | crop identity in `Cs.crop`, location, controller, irrigation, sensors, plots, `feedback_mode`, `forcing_mode`, spin-up, test mode. |
| `Ch` | HYDRUS-1D | executable, templates, blocks of `SELECTOR.IN`, `ATMOSPH.IN`, `PROFILE.DAT`, `ROOTDIST.IN`, `METEO.IN`, and the HYDRUS initial conditions. |
| `Cf` | FAO-56 | FAO crop parameters in `Cf.crop`, FAO soil, `theta_fc`, `theta_wp`, `p_mode`, `delta_Zr_mode`, `Ze_m`, `tau` and the FAO initial conditions. |

Each `+cfg/config_*.m` file writes directly into the domain it owns: `Cs` for the simulation case, `Ch` for HYDRUS and `Cf` for FAO-56. There is no intermediate `C` structure.

### 3.3 Feedback Mode

`feedback_mode` decides whether FAO-56 corrects its state from an external source at the end of each day:

| Mode | Description |
|---|---|
| `"open_loop"` | FAO keeps its own reserve. This is the mode to use when assessing the plant model on its own. |
| `"hydrus_state"` | FAO corrects `W_Res_prev` and `W_Res_SL_prev` using reserves integrated from the HYDRUS profile. |
| `"sensor_estimator"` | FAO corrects `W_Res_prev` with the reserve reconstructed from the end-of-day reading of ONE virtual sensor. This is the realistic feedback path: only one point of the profile is observed, not the whole of it. |

HYDRUS keeps acting as the plant in every case; the name `feedback_mode` refers to the correction of the plant-model state, not to the execution of the simulator as a whole.

The three modes span the **observability of the loop**: `open_loop` (no measurement) -> `sensor_estimator` (one point measurement) -> `hydrus_state` (complete state, an ideal bound not attainable in the field).

#### Soft-sensor reconstruction

The reconstruction takes two steps, at the close of the day:

1. `theta_bar = a*theta_s + b` — the representativeness transfer function, from point reading to root-zone mean.
2. `R = 1000 * Zr * (theta_bar - theta_wp)` — the FAO-56 reserve reformulation, with the `Zr` of the day.

`theta_s` is the **last hourly** reading of the dedicated sensor `S_{est}` (15 cm depth, the middle of the developed root zone; 7 cm window: the field probe of the research group, a cylinder 7 cm in diameter installed horizontally), defined in `+cfg/config_sensores.m`. The end of the day is used so that the reading aligns with the end-of-day profile it is compared against. The result is **not clipped**: it is a reconstructed state, not a physical water content.

The coefficients live in `Cs.estimator.a` and `Cs.estimator.b`, which `cfg.config` obtains by calling `cfg.pick_estimator_coeffs(cultivo, sowing_month)`. If `+cfg/sensor_estimator_coeffs.m` does not exist the identity is used (`a=1`, `b=0`) --- equivalent to assuming the sensor represents the root-zone mean exactly --- and a warning is issued.

#### Is the reading usable? The plausibility control

Before any of that, `sim.run_sensing` asks `sim.plausible_sensor` whether the day's reading can be trusted. A loop that discarded only a `NaN` would let a **stuck probe** --- a constant value, or one outside the soil's physical range --- pass the filter and be fed back; it is the commonest failure of a field probe. Three checks, with thresholds in `Cs.estimator.validez`, written by `cfg.config` from the case's own van Genuchten soil rather than from literals:

| check | threshold | rejection code |
|---|---|---|
| physical range | `[theta_r - 0.02, theta_s + 0.02]` | 1 |
| stuck probe | today's reading and the last `dias_pegada` − 1 accepted ones (3 in all) within `tol_pegada` (1e-6) | 2 |
| impossible hourly jump | `salto_max_h` (0.15 m³/m³) | 3 |

A reading that fails is **rejected**: left as `NaN`, so that day propagates in open loop through the branch that handles a missing reading, and the reason is archived in `results.FAO56.sensor_rechazo` (0 accepted, NaN not evaluated) and summarised in `metrics.txt`. The warning is raised once per run. **Rejecting is not clipping:** the reconstruction itself is never clipped to a physical ceiling, since high excursions of the reading can be real wettings. `Cs.estimator.validez.activo = false` switches the whole control off.

`dias_pegada` and `salto_max_h` are **declared, not calibrated against a real probe**, and how close a healthy season comes to them depends on the probe's depth and window: check `sensor_rechazo` before trusting a new installation. Three further limits, declared: the stuck-probe check keeps only accepted readings, so after a rejection the days it compares are not consecutive; the jump check compares across gaps in the hourly series; and it does not look at the overnight step between the close of one day and the opening of the next. And since `Nod_Inf.out` prints water content with four decimals, a nearly static profile could repeat the same reading for three days while healthy.

#### Three reconstruction plug-ins

`Cs.estimator.model` selects the mapping; the dispatcher is in `+sim/run_reserve_model.m`, and adding a new one means writing its function in `+fao/` and one `case`.

| `model` | Mapping | Function |
|---|---|---|
| `"affine"` (default) | `theta_bar = a*theta_s + b` | `+fao/estimate_reserve_from_sensors.m` |
| `"affine_zr_slope"` | `theta_bar = (a + c*Zr)*theta_s + b` | `+fao/estimate_reserve_from_sensors_zr.m`, with `d = 0` |

`affine_zr_slope` (M5, the map the paper calls M2) accounts for the sensor sitting at a **fixed** depth while the root zone **grows**: early on it covers almost the whole zone and by the end only its upper part, so a constant mapping averages two geometrically different situations. It lets the slope depend on `Zr`; over a season `Zr` grows almost linearly with time, so the term in `Zr` also absorbs the drift of the season. It remains linear in the parameters, so it is fitted by the same least squares, with regressors `[theta_s, 1, Zr*theta_s]`; with `c = 0` it reduces exactly to `affine`. It is stored in the library as `zr5` and evaluated by `+fao/estimate_reserve_from_sensors_zr.m` with `d = 0`; `test_sensor_estimator/t7_m5.m` checks that wiring.

**Which one to use depends on the regime, and is worth measuring:** under frequent irrigation (many wetting and drying cycles) there may be signal enough to identify the dependence on `Zr`; in a rainfall-dominated regime with few irrigation events that signal is scarce, the extra coefficient can fit noise. The comparison is made on a held-out season, against the uncalibrated reading. Hence the simple mapping is the default.

The reconstructed reserve is stored **in every mode** in `results.FAO56.R_sensor_est` (one value per day). In the modes that do not feed it back it is a passive diagnostic: it measures the reconstruction error without that error affecting the trajectory. The `R` evolution figure draws it as one point at the close of each day, labelled accordingly.

#### Fitting pairs

The coefficients are fitted on **one pair per day**, at the end of the day, with the end-of-day `Zr`: the controller decides once a day on the end-of-day reserve. `calibrate_sensor_estimator.m` and `evaluate_sensor_estimator.m` also print, as information, the error of the same coefficients on the 24 hourly pairs of each day, which are autocorrelated.

#### What the observer receives

The dispatcher hands the observer a structure `lect`, in every feedback mode, whenever the day's reading was accepted: `lect.theta`, the end-of-day reading; `lect.theta_h`, the 24 readings of the day of the same probe, element `j` at the end of hour `j` (`NaN(24,1)` when the day has no complete series); `lect.Zr_m`, the end-of-day rooting depth; and `lect.Zr_m_h`, the rooting depth of each hour. The two maps shipped read `lect.theta` and `lect.Zr_m` only, so receiving the day's readings changes none of their results. A rejected reading is not passed to the observer at all.

The observer is also called at the end of each hour `j`, with what existed then: `lect.theta` and `lect.Zr_m` of hour `j`, and in `lect.theta_h` the readings up to hour `j`, later ones `NaN`. The result is archived in every mode as `results.horario.R_obs` (Section 4.5). It never uses a later reading, and the call of hour 24 receives exactly what the end-of-day call receives, so its value at hour 24 is the end-of-day reconstruction for any observer whose output depends only on its inputs (an observer with internal state is called 25 times a day and loses that equality). For the two maps shipped it is the map applied hour by hour. An observer plugged into the slot must return one value per call. The coefficients were fitted on end-of-day pairs, so between the closes they work outside the pairs they were fitted on; `evaluate_sensor_estimator.m` reports their error on the hourly pairs.

#### One library, one set per regime

`+cfg/sensor_estimator_coeffs.m` holds **one calibration per crop and sowing month**, not a single one. Calibrating a new season **merges** its set into the library; only the entry with the same key is replaced.

```matlab
S = cfg.sensor_estimator_coeffs();                        % the whole library
[a, b, meta, encontrado] = cfg.pick_estimator_coeffs("lechuga", 4);
```

The reason is that **the coefficients do not transfer between irrigation regimes**, and applying them outside their own can be worse than not calibrating. Hence `cfg.pick_estimator_coeffs` warns and returns `encontrado = false` when there is no set for the current case, rather than silently using another: mixing regimes is a legitimate decision in a transferability study, but it has to be explicit. The key is the **month** and not the year, because the year is the sample (one is calibrated on, another evaluated on) whereas the month fixes the regime.

**Why the loop uses the daily set.** Least squares with an intercept leaves a zero mean residual over its own fitting pairs, so only the daily set is unbiased by construction at the end of the day, the instant the controller reads. For control, bias weighs more than scatter: a systematic bias shifts the triggering point of the controller, whereas noise averages out across days.

**What calibration buys** is measured against not calibrating (`a=1, b=0`), which `evaluate_sensor_estimator.m` always reports. The remaining error depends on the state of the profile (drying phase, wetting transients) and a static affine mapping cannot remove it.

#### Recalibrating and evaluating

```matlab
run('calibrate_sensor_estimator.m')
```

Runs the complete calibration season, fits both sets, prints a cross-comparison (each set in both regimes) and **merges** the result into `+cfg/sensor_estimator_coeffs.m`, replacing only the set with the same crop and sowing month. It leaves a reproducible note in `results/<run_id>/calibration_sensor_estimator.txt`. The file is written atomically: if anything fails midway, the previous library stays intact.

The case is edited in the leading block of the script, or set before calling it, which allows several seasons to be calibrated in a row:

```matlab
clear cal
cal.ubicacion = "sevilla_bioalverde"; cal.cultivo = "lechuga";
cal.siembra   = "01-11-2022";         cal.controlador = "pulse";
run('calibrate_sensor_estimator.m')
```

```matlab
run('evaluate_sensor_estimator.m')
```

Applies the stored coefficients to an **evaluation** season and archives the result under `results/<run_id>/` as `evaluation_sensor_estimator.txt` (readable) and `.mat` (with the raw pairs, so figures can be redrawn without repeating the run). It includes an uncalibrated row (`a=1,b=0`) as a reference --- without it, no claim can be made that calibration buys anything --- and **warns when the evaluation season coincides with the calibration season**, marking the report as `IN-SAMPLE`: the figures then measure the fit, not the ability to transfer.

The case (location, crop, sowing, controller) is edited in the block at the top of each script.

#### Choosing sensor depth and plug-in

```matlab
run('sweep_sensor_depth.m')     % one run per season, N depths at once
run('analyze_sensor_depth.m')   % fits and compares variants offline, in seconds
```

Virtual sensors **cost no simulation** (they are integrated from the same `theta(z)` profile HYDRUS already computes), so instrumenting eight depths costs the same as one. The sweep therefore separates collection, which is expensive, from analysis, which allows new mappings to be tried without repeating any simulation.

`sweep_sensor_depth.m` accepts **three seasons with separate roles** --- calibration (fits), validation (decides depth and plug-in) and test (looked at only at the end) --- and can be parameterised without editing the file by defining `sweep_case` in the workspace, which makes it easy to sweep several sites. Choosing and reporting on the same season biases the result optimistically; `analyze_sensor_depth.m` keeps the separation and always contrasts against not calibrating, warning when calibration does not beat it.

Recalibration is required whenever crop, soil, sensor depth or integration window changes: the relation between a point reading and the root-zone mean depends on all of them. `cfg.config` **warns** when the loaded coefficients do not match the crop or the sensor geometry of the current case.

> **Statistical note.** The hourly pairs (24 per day) are strongly autocorrelated: the effective sample size is far below the nominal one. The fit remains unbiased and the `R2` is interpretable as the fraction of variance explained, but **no confidence intervals or significance tests should be derived** by treating those samples as independent.

#### Measuring the effect on control

```matlab
run('measure_control_effect.m')
```

Runs the same season under five sources of the controlled variable --- `open_loop`, uncalibrated sensor, `affine`, `affine_zr_slope` and `hydrus_state` --- and compares them in applied water, number of events, drainage below the root zone, actual transpiration, deficit against the potential, days under stress, and the error of the variable the controller consumes when deciding. The report is archived under `results/control_effect_<id>/`.

The report is written from the archived `.mat`, so it **can be redone without repeating the simulations** --- useful when what changes is the wording and not the numbers, which cost minutes per configuration:

```matlab
d = load('results/control_effect_<id>/control_effect.mat');
txt = utils.report_control_effect(d.control_effect);
```

The five sources are only the default. Any set of arms can be compared over the same season and with the same metrics by defining `configs` in the workspace before calling the script: a struct array with, per arm, `nombre`, `feedback_mode`, `ajuste` (a function `Cs -> Cs` applied after `cfg.config`) and, optionally, `controlador`, so that each arm is configured with its own controller, and `opciones`, name-value pairs added to that arm's `cfg.config` call for what is derived inside `cfg.config` and an `ajuste` would come too late to change (field capacity, for instance). `etiqueta`, also optional, is archived with the measurement and heads the report.

A reconstruction can be worse and still irrigate better, or the other way round: **reconstruction error is not a control result**, and that is why both have to be measured separately. Three warnings about interpretation:

- **The reconstruction metric that matters is the end-of-day one.** The controller decides with `state.W_Res_prev`, which in the fed-back modes is overwritten at the close of the previous day. The script records that value *before* calling the controller; under `hydrus_state` it must come out exactly 0, which serves as a check that what is being measured is what one thinks.
- **Those state errors do not rank reconstructions.** Each mode irrigates differently, so each error is measured on **its own trajectory**. To compare mappings on equal terms, evaluate them passively on a single trajectory with `evaluate_sensor_estimator.m`.
- **The value of feedback has to be measured in each regime, and the expected conclusion should not be defended.** Beware also of the `d<RAW` column: it measures adherence to the model threshold, not damage to the crop --- actual stress is reported by the transpiration deficit.

---

## 4. Configuration

### 4.1 Main Files

| File | What to change here |
|---|---|
| `+cfg/config.m` | Path to HYDRUS, execution modes, test mode, spin-up and initial water contents. |
| `+cfg/config_soil.m` | HYDRUS texture, manual van Genuchten parameters, bulk density, dispersivity. |
| `+cfg/config_hydrus.m` | HYDRUS blocks: solver, Feddes (default set), profile, mesh, ROOTDIST, ATMOSPH, METEO. |
| `+cfg/feddes_catalog.m` | Feddes parameters per crop from the published tables; which simulator crop maps to which entry, and why some are left unmapped. |
| `+cfg/config_fao.m` | FAO parameters: FAO soil, `tau`, `Ze_m`, FC/WP, `p_mode`, `delta_Zr_mode`. |
| `+cfg/config_controlador.m` | Controller and the physical irrigation system. |
| `+cfg/config_custom_forcing.m` | Manually prescribed ET0, rainfall and weather. |
| `+cfg/config_sensores.m` | Depth, range, measured quantity and measurement model of the virtual sensors. |
| `+cfg/config_plots.m` | Active figures and display depths. |
| `+cfg/config_crop.m` | FAO-56 parameters by crop. |

### 4.2 HYDRUS Soil and FAO Soil

In `+cfg/config_soil.m`:

```matlab
Cs.soil.type = "sandy_clay_loam";
```

Catalogue values available:

```text
sand, loamy_sand, sandy_loam, loam, silt, silt_loam,
sandy_clay_loam, clay_loam, silty_clay_loam, sandy_clay,
silty_clay, clay
```

With `Cs.soil.type = "custom"`, the manual values `soil.theta_r`, `theta_s`, `alpha`, `n`, `K_sat` and `l` defined in `+cfg/config_soil.m` are used; those parameters are assigned to `Ch.selector_in.B.soil`.

In `+cfg/config_fao.m`, the FAO soil may copy the HYDRUS one or be independent:

```matlab
Cf.soil.sync_from_hydrus = true;   % default: Cf.soil copies Ch.selector_in.B.soil
```

To study the bias of the plant model against the reference plant:

```matlab
Cf.soil.sync_from_hydrus = false;
Cf.soil.theta_r = 0.08;
Cf.soil.theta_s = 0.43;
Cf.soil.alpha   = 0.035;
Cf.soil.n       = 1.55;
Cf.soil.K_sat   = 12.0;
Cf.soil.l       = 0.5;
```

### 4.3 Field Capacity, Wilting Point and Evaporative Layer

In `+cfg/config_fao.m`:

```matlab
Cf.fc_method = "twarakavi"; % "twarakavi", "twarakavi_eq7" or "vg"
Cf.h_fc_cm   = NaN;        % input only with fc_method="vg", which requires it
Cf.q_fc_cm_d = 0.01;       % negligible drainage flux [cm/day] of the flux-based criteria
Cf.Ze_m      = 0.10;       % evaporative layer [m]
Cf.tau_mode  = "ksat";     % "ksat" or "manual"
Cf.tau       = 0.6;        % Raes drainage characteristic [day^-1], used when tau_mode="manual"
```

`theta_fc`, `theta_wp`, `REW_mm` and `TEW_mm` are computed in `cfg.config` and left in `Cf`, once: nothing downstream recomputes them, so a value set after `cfg.config` is the one that runs.

`TEW` follows FAO-56 Eq. 73, `1000 (theta_fc - 0.5 theta_wp) Ze`. `REW` follows `Cf.rew_method`: `"aquacrop"` (default) is AquaCrop 7.1 Eq. 3.9b, `1000 (theta_fc - 0.5 theta_wp) Ze_surf` with `Ze_surf` = 0.04 m, which gives 6.61 mm for the reference soil; `"table"` is the inverse-distance blend of the boxes of FAO-56 Table 19 (8.83 mm for the reference soil), a staircase in `theta_fc` because it averages the midpoints of the boxes that contain the point.

Field capacity follows Twarakavi et al. (2009) by default: the water content at which a profile draining under unit gradient loses water at the negligible flux `q_fc_cm_d`, i.e. where the van Genuchten–Mualem conductivity equals it (their Eq. 5, solved for the effective saturation by `hydrus.calc_field_capacity_twarakavi`). It has no free parameter: it comes from the same van Genuchten parameters and `K_sat` that HYDRUS solves. The article restricts it to uniform soils. `"twarakavi_eq7"` uses the article's empirical regression instead, `Se = n^(-0.60 (2 + log10 Ksat))`, valid only for `q_fc_cm_d` = 0.01; it needs no root finding and was built to estimate field capacity from parameters predicted from texture, with a reported error below 0.04. `"vg"` evaluates the retention curve at a head the user must set in `Cf.h_fc_cm`. With either Twarakavi criterion `cfg.config` overwrites `Cf.h_fc_cm` with the head matching `theta_fc`. For the reference soil: Eq. 5 gives `theta_fc` 0.2206 at −100.6 cm; Eq. 7 gives 0.2274 at −89.0 cm.

`tau` is a property of the soil: the fraction of the drainable water, between saturation and field capacity, that a saturated layer loses in one day. With `tau_mode = "ksat"`, `cfg.config` derives it from the saturated hydraulic conductivity of `Cf.soil` with `fao.drainage_tau`, AquaCrop 7.1 Eq. 3.7b, `tau = 0.0866 Ksat^0.35` with `Ksat` in mm/day, bounded to [0, 1]; for the reference soil (`sandy_clay_loam`, `Ksat` = 31.44 cm/day) that gives 0.648. With `"manual"`, `Cf.tau` is used as given, which is how a value calibrated for a particular soil is set. `Cf.tau_fuente` records where the value came from.

### 4.4 Initial Water Contents

In `+cfg/config.m`:

```matlab
Ch.initial.theta_hydrus = hydrus_theta_fc;
Cf.initial.theta_fao    = Cf.theta_fc;
```

- `theta_hydrus` initialises the HYDRUS profile (`PROFILE.DAT`).
- `theta_fao` initialises the FAO reserves (`W_Res_prev`, `W_Res_SL_prev`, `Dr`, `De`).

Both start at field capacity, the assumption FAO-56 states for the start of the balance after heavy rain or irrigation (Eq. 87, Dr = 0). With the flux-based field capacity and free drainage at the bottom, a uniform profile at `theta_fc` drains exactly `q_fc_cm_d`, so the column starts close to steady.

#### Surface pressure-head limits and solver settings of HYDRUS

`Ch.atmosph_in.hCritS_cm` = 0 cm, the value the HYDRUS-1D manual gives as usual. `hCritA` is the minimum surface pressure head, set by the equilibrium between soil water and atmospheric vapour (manual 4.17, Eq. 2.73-2.74). With `Ch.atmosph_in.hCritA_mode = "kelvin_season"` (default), `cfg.config` reads the season's forcing and evaluates Eq. 2.74 at its mean relative humidity and mean temperature (`hydrus.hcrita_kelvin`), which gives about 7.8e5 cm for the April 2022 season; the value and the means are left in `Ch.atmosph_in.hCritA_cm` and `hCritA_info`. With `"fixed"`, `hCritA_cm` is used as given. After each day, `hydrus.prepare_next_day` warns when a node falls below `-hCritA`, which the surface condition excludes.

`TolTh` = 0.0001 and `TolH` = 0.1 cm are the values the manual recommends (Table 12.2). `MaxIt` is 50, inside the range of the manual's Section 7.4.2 (10 to 50).

#### Spin-up

With `Cs.spinup.enabled=true`, HYDRUS is warmed up before day 1. If `Cs.spinup.sync_fao=true`, FAO is synchronised with the HYDRUS profile after the spin-up. What the warm-up does is described in `theory.md`, Section 10.

### 4.5 Controller and Irrigation System

The controller is chosen in the call to `cfg.config`:

```matlab
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "fresa", "20-04-2023", "pulse");
```

In `+cfg/config_controlador.m`:

- `pulse`: irrigates in pulses when `R < R_RAW`, refilling by `reposicion_factor` (the refill fraction). The set-point `R_RAW` of day k uses only what is known when the controller decides, at the start of the day: under `raw_mode = "fao56_p"`, `(1 - p) TAW` with the daily `p` of day k-1 (the FAO-56 adjustment of `p_base` to that day's potential ETc, bounded to 0.1–0.8) and the `TAW` of day k; under `"theta_P2H"`, the Feddes P2 head interpolated with the potential transpiration of day k-1. Day 1 has no previous day and takes `p_base` unadjusted (the value FAO-56 Table 22 gives for an ETc of about 5 mm/day), or `P2H`. The plant model keeps the `p` of the day it simulates.
- `manual`: irrigates at a fixed interval and volume.
- `custom`: applies a prescribed daily or hourly series.
- `forecast_rh`: projects the next days with the plant model itself (hourly FAO-56 with Raes drainage) under the forecast. It irrigates when the projected day would close below the set-point, which comes from the forecast ETc. The dose is the `pulse` dose minus the drainage and runoff the model predicts that dose would cause over the window, and never less than the dose that keeps the day's projected closing at the set-point, within what the drip system can deliver that day. It never applies more than `pulse`. Only today's dose is applied; the rest of the window is archived as a plan in `results.plan`.

The `forecast_rh` controller takes these parameters of its own:

| Parameter | Default | What it is |
|---|---|---|
| `reposicion_factor` | 1 | Refill fraction, as in `pulse`, and with the same default so that comparing the two does not also compare refill factors. |
| `horizonte_dias` | 3 | Length of the forecast window in days. With the TIGGE archive, at most its 10 daily blocks (240 h lead time). |
| `disparo` | `"cierre"` | `"cierre"` fires on the projected end of the day. `"apertura"` fires on the state at the start of the day, as `pulse` does; it is kept for verification. |
| `credito_lluvia` | `"modelo"` | `"modelo"` subtracts the loss the model predicts; `"ninguno"` does not. With `"apertura"` and the oracle, `"ninguno"` reproduces exactly the `pulse` law fed with the set-point of the observed day (`pulse` itself uses that of the previous day). |
| `fuente_prevision` | `"tigge"` | `"oraculo"` serves the observed season as a perfect forecast: an experimental arm that bounds the value of the forecast information. |
| `miembro` | 0 | Ensemble member consumed (0 = control member). The 6 h extremes the controller needs exist for member 0 only, so another member is refused at load time. |
| `fichero_prevision` | `""` | Entry point into the forecast archive. When left empty, `config.m` resolves it from the location and the sowing year. It names one yearly file, not the whole season: `clima.load_forecast_tigge` derives one file per calendar year the season spans, from that path's folder and prefix. |

`raw_mode` must stay `"fao56_p"` with this controller. It needs the TIGGE forecast CSV for the location, with its 6-hourly extremes, unless it runs on the oracle. The law, its properties, the simplifications with their direction of bias and the verification are documented in [`docs/forecast_rh_controller.md`](docs/forecast_rh_controller.md). The provenance of the forecast data and the simplifications of their treatment are in Section 9 of the same note.

#### Controlled variable

What the controller regulates is declared in `+cfg/config_controlador.m`:

```matlab
Cs.controlador.variable  = "R";    % "R" | "theta" | "h"
Cs.controlador.sensor_id = "";     % the probe, for "theta" or "h"
```

`"R"`, the root-zone reserve in mm, is the default and the variable of every controller shipped. `"theta"` [m3/m3] and `"h"` [cm] are read at the virtual probe named by `sensor_id`, which must measure that quantity (Section 4.7). `control.variable_spec` validates the declaration when the run starts, before HYDRUS runs, and `feedback_mode` decides where the value comes from each day:

| `feedback_mode` | `"R"` | `"theta"` or `"h"` |
|---|---|---|
| `open_loop` | plant-model prediction `R_pred` | refused: the plant model does not predict it |
| `sensor_estimator` | soft-sensor reconstruction `R_est` | the probe's reading itself |
| `hydrus_state` | reference-plant reserve `R_HYDRUS` | the reference-plant profile at the probe depth |

The controller receives the value in the second argument of the slot, and `ctx.variable` says which variable it is, its units and its source. For `"theta"` and `"h"` the value is the close of the previous day, so on day 1, before any day has closed, it is `NaN` and the controller must decide what to do without it. The plausibility control of Section 3.3 applies to the soft sensor's probe only; a probe read as the controlled variable reaches the controller unfiltered. `pulse` and `forecast_rh` are written on the reserve and refuse any other variable. Whatever the variable, `feedback_mode` keeps correcting the plant model as described in Section 3.3. Every day, the value the controller received is archived in `results.control.y`, and the declaration in `results.control.variable`.

#### The day's hourly series

Besides `y`, the controller receives in `ctx` the hourly series of the day that has just closed. The decision is still taken once a day; what changes is that a controller may use everything that happened during the day, not only its close. Every series is `24x1`, element `j` at the **end** of hour `j`, so element 24 is the close of the day.

- `ctx.y_h` is the series of the controlled variable from the same source that set `y`, and `ctx.y_h(24) == y` whenever it is finite. For `"R"`: the plant-model prediction under `open_loop`; the observer's estimate under `sensor_estimator`, or the prediction on a day whose reading was rejected; the reference-plant reserve under `hydrus_state`, or the prediction on a day without it. For `"theta"` or `"h"`: the probe's 24 readings, or the reference-plant profile at the probe depth hour by hour, unfiltered like `y`.
- `ctx.horario` holds the series the feedback mode **admits**, and only those:

| `feedback_mode` | fields of `ctx.horario` |
|---|---|
| `open_loop` | `R_pred` |
| `sensor_estimator` | `R_pred`, `theta_s`, `R_obs` |
| `hydrus_state` | `R_pred`, `theta_s`, `R_obs`, `R_hydrus` |

`R_pred` is the free plant-model prediction of the day [mm]; `theta_s`, the readings of the observer's probe on a day whose reading was accepted [m3/m3] (accepted means the close passed the plausibility control of Section 3.3; each hour is not range-checked, and a day with a non-finite hour has no series); `R_obs`, the observer at the end of each hour, which for the maps shipped is the daily map applied hour by hour [mm] (Section 3.3); `R_hydrus`, the reserve of each hourly reference-plant profile over the rooting depth of that hour [mm] (`hydrus.calc_reserve_hourly`). The filter belongs to the platform, not to each controller: in open loop no daily series derived from the reference plant or the probe reaches the controller, and under `sensor_estimator` none derived from the full profile does. (With the default `Cs.spinup.sync_fao = true` the plant model starts the season from the reserve of the spin-up profile, in every mode; that is the starting point of the trajectory, not a daily signal.) A series the mode does not admit is **absent**, so a controller that reads it fails on day 1; `NaN` means admitted but not available that day: day 1, before any day has closed; a reading rejected, missing, or with a non-finite hour (`theta_s` and `R_obs`); an hour whose root zone spans fewer than two nodes (`R_hydrus`); or a day whose 24 kept profiles do not fall at the end of hours 1 to 24 (every series read from the hourly profiles: `R_hydrus`, `theta_s`, `R_obs` and the series of theta or h; `sim.run_plant` checks their print times, `day.horas_ok`; `R_pred` does not depend on them). So `ctx.y_h` can be `NaN` while `y` is finite: on day 1; under `sensor_estimator`, on a day with an accepted close but no complete series; and under `hydrus_state`, or with theta or h, on a day whose profiles are not aligned with the hours. When the controlled probe is the observer's probe and its reading is rejected, `y` and `ctx.y_h` still arrive unfiltered, as above, while `ctx.horario.theta_s` arrives `NaN`.

The four series are computed and archived in **every** mode, in `results.horario` (`n_days x 24`, row `k` is day `k`); what reached the controller of day `k` is row `k-1` of the admitted ones, and `ctx.y_h` is archived in `results.control.y_h`. The four controllers shipped do not read `ctx.y_h` or `ctx.horario`, so their decisions are those they took before these fields existed. `test_sim/t8_hourly_signals.m` checks the series, the filter and the archive with a test-only controller and observer that use the mean of the 24 values.

Physical system:

```matlab
Cs.riego.caudal_gotero_lts = 2.0;
Cs.riego.area_planta_m2    = 0.5;
Cs.riego.hora_inicio       = 8;
Cs.riego.tipo              = 'goteo';      % 'goteo' | 'aspersion'
Cs.riego.bajo_follaje      = true;
Cf.fw_irrig                = 0.30;
```

`bajo_follaje = true` marks emitters placed under the canopy. The wetted soil
then receives less energy, so the wetted fraction is reduced by the factor
`[1 - (2/3) fc]`, the general procedure of FAO-56 p. 147, worked through in its
Example 34. It is `true` in the reference configuration, which is drip
irrigation under a lettuce canopy.

Where these values come from. None is taken from a published source; they are
choices of the scenario, stated as such:

- `caudal_gotero_lts` = 2.0 L/h is the nominal flow of the drip tapes used in
  the field sites of the research group.
- `area_planta_m2` = 0.5 m² is the area each emitter serves, with one emitter
  per plant: emitters every 0.5 m along the line, as on the tapes of those
  sites, and 1.0 m between lines, which is assumed. Only the ratio matters to
  the solver: HYDRUS is one-dimensional, so the system applies
  `caudal_gotero_lts / area_planta_m2` = 4 mm/h over the whole surface.
- `hora_inicio` = 8 is an operational choice, as farms run irrigation timers at
  a fixed hour. The clock is that of the weather forcing, UTC (10:00 local
  time in summer in Seville).
- `fw_irrig` = 0.30 is the lower end of the drip range of FAO-56 Table 20
  (0.3 to 0.4).

The soil class of the case study, `sandy_clay_loam` in `+cfg/config_soil.m`,
is likewise a choice of the demonstration scenario, not a measured soil; its
van Genuchten parameters do come from a source, the catalogue of Carsel and
Parrish (1988). The crop's maximum rooting depth is the lower end of the FAO-56
Table 22 range (0.30 m for lettuce), the value its footnote 1 gives for
irrigation scheduling; the whole crop catalogue follows that rule.

### 4.6 Weather Forcing

`forcing_mode="climate"` loads the hourly CSV from:

```text
data/clima/<location>/
```

`forcing_mode="custom"` uses `+cfg/config_custom_forcing.m`, with daily series or hourly matrices. This is useful for controlled experiments:

```matlab
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "fresa", "20-04-2023", "custom", ...
                          "forcing_mode", "custom", ...
                          "test_mode", true, ...
                          "test_days", 5);
```

### 4.7 Virtual Sensors

Sensors are defined in `+cfg/config_sensores.m`:

```matlab
Cs.sensors(i).ID       = "S_{17cm}";
Cs.sensors(i).Depth_cm = 17.0;   % centre of the installation, positive downwards
Cs.sensors(i).Range_cm = 7.0;    % vertical sensing range; integrates Depth ± Range/2
```

The readings are computed in `+hydrus/calc_virtual_sensors.m`. Two optional fields per sensor say what it measures and with which measurement model; empty or absent means the default:

| Field | Values | Default |
|---|---|---|
| `Type` | `"theta"` water content, `"h"` pressure head [cm] | `"theta"` |
| `Model` | `"window"`: unweighted average of the profile over `Depth ± Range/2` by the trapezoidal rule, as a TDR, FDR or capacitance probe averages over its volume; `"point"`: the value at `Depth`, interpolated between the two nearest nodes, with `Range` unused, as a tensiometer cup reads | `"window"` for `"theta"`, `"point"` for `"h"` |

A pressure probe (tensiometer) at 12 cm:

```matlab
n = numel(Cs.sensors) + 1;
Cs.sensors(n).ID       = "T_{12cm}";
Cs.sensors(n).Depth_cm = 12;
Cs.sensors(n).Range_cm = [];
Cs.sensors(n).Type     = "h";
```

No pressure probe is declared by default. Another measurement model --- a depth-weighting kernel, for instance --- is one more `case` in `calc_virtual_sensors` and in its `local_tipo_modelo`. A sensor that does not intersect the simulated profile, or whose quantity was not supplied, produces `NaN`, never zero, and says so.

### 4.8 Figures

In `+cfg/config_plots.m`:

```matlab
Cs.plots.enabled = true;
Cs.plots.fig_root_reserve = true;
Cs.plots.fig_virtual_sensors = true;
```

The root-zone reserve figure `fao_reserve_R_evolution.png` is the recommended view for reading the onset of water stress, the irrigation events and the differences between plant model and reference plant.

---

## 5. The Daily Simulation Cycle

`main.m` keeps the complete flow in sight:

1. `sim.setup_environment(Cs, Ch, Cf)`: creates folders and the log, copies templates and writes `SELECTOR.IN`.
2. `sim.load_and_prepare_climate(Cs, Cf)`: loads the weather series and determines `n_days`.
3. `sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days)`: computes `Kcb`, `Zr`, `fc`, `REW`, `TEW` and derived parameters.
4. `sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves)`: preallocates `results`.
5. `sim.init_state(Cs, Ch, Cf, crop_curves, n_days)`: initialises reserves and profile.
6. `sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state)`: optional HYDRUS warm-up.
7. Daily loop, five stages:
   - `sim.prepare_daily_forcing`: weather, phenology, potential ET, `p` and `R_RAW`.
   - `sim.run_controller`: irrigation decision.
   - `sim.run_plant`: HYDRUS, profiles and depletions. It writes the day's root distribution into the Beta column of `PROFILE.DAT`, which is where HYDRUS-1D reads it (`hydrus.root_beta`, with `lRoot = false`); `ROOTDIST.IN` is written from the same function as a readable copy. `analyze_root_uptake.m` checks on any archived run that the uptake band follows `Zr`.
   - `sim.run_sensing`: virtual sensor readings from the profile of the day, after the plausibility control.
   - `sim.run_reserve_model`: hourly FAO-56 balance and, where applicable, the `hydrus_state` or `sensor_estimator` feedback.
8. `sim.finalize`: saves the `.mat` files, computes the metrics, generates the figures and writes the run README. If HYDRUS-1D failed on some day, or returned without reaching the end of it, `sim.run_plant` stops the run before reading or archiving that day, and the log says which of the two it was. The `.mat` files and the metrics then cover the days completed, the figures are skipped and the README records `INTERRUPTED` with that count. Both paths are exercised by `test_sim/t5_hydrus_failure.m`, which replaces the solver with a stand-in on one day. A calibration season that did not complete is refused by `calibrate_sensor_estimator.m` before anything is merged into the coefficient library.

`clima.load_timeseries` stops before the loop if the hourly weather does not cover the season exactly, from the planting date at 00:00 to midnight of the last day in steps of one hour, or if ET0 or rainfall is missing inside it: the loop reads the weather by row number, so a gap would shift every later day.

Working structures:

| Struct | Lifetime | Function |
|---|---|---|
| `day` | One day | Daily workspace: weather, irrigation, potential ET, HYDRUS outputs and intermediate results. |
| `state` | Whole simulation | Persistent state: previous reserves, initial profile for the following day, and flags. |
| `results` | Whole simulation | Series, profiles, aggregated outputs and metadata. |

---

## 6. Outputs and Analysis

Every run creates:

```text
results/<run_id>/
├── config_used/
├── daily_outputs/
├── hydrus_work/
├── plots/
├── metrics.txt
├── results_complete.mat
├── results_summary.mat
├── simulation_workspace.mat
└── README.txt
```

### 6.1 Main Files

| File | Use |
|---|---|
| `results_complete.mat` | Full load for analysis in MATLAB. Holds `results`, `Cs`, `Ch`, `Cf`, weather and curves. |
| `simulation_workspace.mat` | Reduced workspace with the final `state` and `crop_curves`. |
| `results_summary.mat` | Compact summary for quick queries; includes `summary.metrics`. |
| `metrics.txt` | The same metrics in readable form: plant-model fidelity, probe plausibility control (when a probe was evaluated), HYDRUS water-balance closure, plant-model balance residual, water, crop, the control section (the quantities `measure_control_effect.m` tabulates per arm, each line labelled with its field name in brackets) and the transpiration deficit split into the wet and dry sides of Feddes. |
| `daily_outputs/day_XXX/` | HYDRUS outputs archived per day. |
| `plots/` | Figures generated by `+plots/generate_all.m`. |
| `config_used/config.mat` | The `Cs`, `Ch`, `Cf` actually used, so the run can be repeated from the archive alone. |
| `execution.log` | Run trace, including the weather file that was read and the daily balance residual. |

`results.meta.climate_file` records the weather CSV the run actually used, and the same path is
written to `execution.log`. It is worth checking when a folder holds more than one file matching
`historico_horario_*.csv` (Section 8.2), because the choice depends on modification time.

### 6.2 Recommended Figures

| Figure | Reading |
|---|---|
| `fao_reserve_R_evolution.png` | Root-zone reserve of plant model and reference plant, thresholds, irrigation events and residual. |
| `fao_reserve_Rsl_evolution.png` | Reserve of the surface evaporative layer. |
| `et_components.png` | Transpiration, evaporation and ET by source. |
| `theta_h_evolution_hourly.png` | Water content and pressure head at selected depths. |
| `theta_profiles.png` | Root-zone `theta(z)` profiles hour by hour, on the day of heaviest irrigation. |
| `virtual_sensors_evolution.png` | Simulated TDR/FDR readings. |

Every figure is written as `.png` and as vector `.pdf`, 18 cm wide and on a white background whatever the theme of the MATLAB session, so the files in `plots/` can go into a document as they are. `Cs.plots.depth_sensors_cm` (`+cfg/config_plots.m`) selects the depths drawn in `virtual_sensors_evolution`; the sensor the observer reads is always drawn, with a thicker line, and a run archived without that field draws every sensor. Each depth has the same colour in `virtual_sensors_evolution` and in `theta_h_evolution_hourly`, so the legend of one reads the other.

### 6.3 Loading Results

```matlab
S = load('results/<run_id>/results_complete.mat');
results = S.results;
Cs = S.Cs;
Ch = S.Ch;
Cf = S.Cf;

plot(results.FAO56.R_daily)
ylabel('Plant-model reserve [mm]')
```

### 6.4 Metrics, and How Each Is Computed

One function summarises a season. `sim.control_metrics` computes, from the archive of a run and
nothing else, the quantities that judge a controller. `sim.compute_metrics` writes them into every
run's `metrics.txt` (section `Control`, each line labelled with its field name in brackets, and the
section that follows it with the Feddes split) and into `summary.metrics.control` of
`results_summary.mat`, next to the fidelity, balance, water and crop families.
`measure_control_effect.m` archives the same struct per arm (`control_effect.mat`) and
`utils.report_control_effect` tabulates it across arms (`control_effect.txt`): a row of that table
and the `metrics.txt` of the same run come from the same code, and `utils.tabulate_runs` puts the
rows of runs already archived side by side from their folders (Section 6.5). Every sum runs over
the days of the season; the names are the fields of the archive.

Two of the series behind them are not archived as such and are taken back from what is: the
value the controller received each day is `results.control.y`, and the set-point `R_RAW` is
rebuilt with the expressions and the rule of `sim.prepare_daily_forcing`: from the `p` of the
previous day (`forcing.p_real`; `p_base` on day 1), the rooting depth of the day
(`forcing.Zr_cm`) and the FAO soil (under `raw_mode = "theta_P2H"`, through
`fao.feddes_stress_theta` from the previous day's `forcing.T_pot_mm`; `P2H` on day 1).
`test_sim/t6_control_metrics.m` checks the rebuilt series against the ones captured in the loop
on a short run for both `raw_mode` values. The Feddes split re-reads the 25 hourly profiles
of every archived day.
`Cs.metrics.reparto_feddes = false` skips it, and `metrics.txt` says so; nothing else changes. If
reading the archived outputs fails, the split is left NaN with the reason in `nota_feddes` and the
run still closes.

| Quantity | Field | Definition |
|---|---|---|
| Applied irrigation | `riego_mm` | sum of `forcing.Ie_mm` [mm] |
| Irrigation events | `n_eventos` | days with `forcing.Ie_mm > 0` |
| Rainfall | `lluvia_mm` | sum of `forcing.Prec_mm` [mm] |
| Actual transpiration and soil evaporation of the reference plant | `T_act_mm`, `E_act_mm` | sums of the hourly `hydrus.ET.T_act_h` and `hydrus.ET.E_act_h` [mm] |
| Potential transpiration and evaporation | `T_pot_mm`, `E_pot_mm` | sums of `forcing.T_pot_mm` and `forcing.E_pot_mm` [mm]: Kcb ET0 and Ke ET0 of the dual-coefficient forcing, the demand imposed on the reference plant |
| Relative transpiration deficit | `deficit_T` | `1 - T_act_mm / T_pot_mm`, of the reference plant: the share of the potential transpiration lost, from lack or from excess of water. A fraction; differences between arms are read in percentage points |
| Wet and dry sides of the deficit | `deficit_humedo`, `deficit_seco` | `deficit_T` split in the proportion that `hydrus.split_uptake_deficit` reconstructs hour by hour with the Feddes function from the archived profiles: wet where rooted nodes have h above POpt (lack of air), dry where h is below h3. The two add up to `deficit_T` |
| Closure of that split | `cierre_feddes`, `saltados_feddes`, `horas_feddes` | reconstructed deficit over actual deficit, the days the reconstruction could not process, and the hours behind it (0 when it was not computed). The split is read only when the closure is within 10 % of 1 and no day is left out (`utils.deficit_split_readable`, the one rule for `metrics.txt` and `control_effect.txt`); otherwise both print NaN, `metrics.txt` with a warning that says why and `control_effect.txt` under its standing legend, and the values stay in the archive |
| Drainage below the root zone | `DP_rz_mm` | sum of `hydrus.coupling.DP_rz_mm`, the **net** flux through z = -Zr: positive downwards, negative when water rises into the root zone. It integrates 25 hourly profiles per day across a boundary that moves as the roots grow (`hydrus.calc_rootzone_drainage`, whose header states both limitations) |
| Drainage at the bottom of the column, runoff | `DP_mm`, `RO_mm` | sums of the daily flux through the bottom of the 2 m column and of surface runoff |
| Days under stress | `dias_estres` | days whose daily `T_act / T_pot` is below 0.99 |
| Days below R_RAW | `dias_bajo_RAW` | days whose end-of-day reserve of the reference plant (`hydrus.coupling.R_mm`) lies below the threshold R_RAW. It measures adherence to the model's threshold, not crop damage |
| Error of the controlled variable | `RMSE_ctrl`, `bias_ctrl` | the reserve with which the controller decides on day k (`results.control.y`) against the reference reserve at the close of day k-1, over days 2 to n; NaN when the controlled variable is theta or h at a probe. Each feedback mode is measured along its own trajectory, so these errors do not rank reconstructions (Section 3.3); `metrics.txt` carries that warning next to the value |
| Probe readings rejected | `n_rechazos` | days whose probe reading failed the plausibility control (`FAO56.sensor_rechazo > 0`) |
| Soft-sensor reconstruction error | `RMSE_rec`, `bias_rec` | end-of-day reconstruction (`FAO56.R_sensor_est`) against the reference reserve, over the days with a reading. Passive: computed the same way in every feedback mode, fed back only under `sensor_estimator` |
| Plant-model fidelity | `metrics.txt`, `fidelity.*` | with the residual e = R_pred - R_HYDRUS at the close of each day (`FAO56.R_daily - hydrus.coupling.R_mm`): RMSE = sqrt(mean(e^2)), MAE = mean(abs(e)), bias = mean(e), largest abs(e), and NSE = 1 - sum(e^2) / sum((R_HYDRUS - mean(R_HYDRUS))^2). It measures the plant model only when it runs free (`open_loop`); with feedback its state is overwritten every day and the figure measures a one-day prediction. `materials/fig_fidelity.m` computes the same statistics at the hourly print times |

### 6.5 Archived Runs Side by Side

Runs that are already archived can be put side by side on the control metrics without running
anything again:

```matlab
txt = utils.tabulate_runs(["results/<run_id_1>", "results/<run_id_2>"]);
[txt, tabla] = utils.tabulate_runs({'<run_id_1>', '<run_id_2>'}, 'results/my_table');
```

The list names run folders `results/<run_id>/` (a bare identifier is looked up under `results/`),
and each folder gives one row, in the order given, labelled with the folder name. The metrics
come from the archive alone. A run closed by `sim.finalize` on this code carries
`summary.metrics.control` in `results_summary.mat`, and that struct is the row, the one its
`metrics.txt` printed. A run archived before the `Control` section existed is summarised again with `sim.control_metrics` from `results_complete.mat` over the
days it completed, reading the HYDRUS outputs it archived for the Feddes split; the header says which rows were summarised again.

The table is the one of `control_effect.txt`, composed by `utils.control_metrics_table`, the
same code behind `utils.report_control_effect`, so the two texts cannot drift apart. Above it, one
block per run says what identifies it: its folder, the simulator commit it ran on (from
`config_used/config.mat`), crop, location and sowing date, days completed of those planned
(`INTERRUPTED` when fewer), rainfall, the feedback mode, the controller as it ran (type and refill
factor; for `forecast_rh`, trigger, rainfall credit and forecast source), the soft-sensor map with
its coefficients and their season when the map governs the loop, and a warning when the run was
made in test mode. Nothing is compared or judged: the numbers are put side by side, and the
reading rule is the one of Section 6.4.

The text is written to `runs_table.txt` and the struct it is composed from (`tabla`, with the
folders and one metrics struct per run) to `runs_table.mat`, in `results/runs_table_<id>/` by
default, or where the second argument says: a folder, or a path ending in `.txt`. A folder that is
not a closed run stops the function. `test_sim/t7_tabulate_runs.m` checks the row of a run closed
on this code against its archived metrics and its `metrics.txt`, and the row of the block-1
reference run of the batch against `sim.control_metrics` on its archive.

---

## 7. Recipes

### 7.1 A Short Trial Case

```matlab
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "fresa", "20-04-2023", "manual", ...
                          "test_mode", true, ...
                          "test_days", 5, ...
                          "feedback_mode", "open_loop");
```

### 7.2 Comparing Open Loop against the HYDRUS State

Run once with:

```matlab
"feedback_mode", "open_loop"
```

and again with:

```matlab
"feedback_mode", "hydrus_state"
```

`hydrus_state` removes part of the accumulated error of the plant model, because it reinjects the reserve integrated from the HYDRUS profile at the end of the day.

### 7.3 Using a FAO Soil Different from the HYDRUS Soil

In `+cfg/config_fao.m`:

```matlab
Cf.soil.sync_from_hydrus = false;
```

Then edit `Cf.soil.*`. HYDRUS will keep using `Ch.selector_in.B.soil`; FAO will use `Cf.soil`.

### 7.4 Forcing an Irrigation Schedule

Call:

```matlab
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "fresa", "20-04-2023", "custom");
```

In `+cfg/config_controlador.m`, block `"custom"`:

```matlab
Cs.controlador.custom.riego_mm = [0; 2; 0; 5; 0];
Cs.controlador.custom.hora_inicio = [NaN; 8; NaN; 7; NaN];
Cs.controlador.custom.duracion_h = [NaN; 4; NaN; 5; NaN];
```

### 7.5 Disabling Expensive Figures

In `+cfg/config_plots.m`:

```matlab
Cs.plots.fig_theta_profiles = false;
```

---

## 8. Extending the Code

### 8.1 A New Crop

Edit `+cfg/config_crop.m`:

1. Create a new `case`.
2. Define `Cf.crop.Kcb_initial`, `Cf.crop.Kcb_mid`, `Cf.crop.Kcb_end`, `Cf.crop.h_min_m`, `Cf.crop.h_max_m`.
3. Define the stages `Cf.crop.stage.initial_days`, `development_days`, `mid_days`, `late_days` by month.
4. Define `Cf.crop.Zr_min_m`, `Cf.crop.Zr_max_m` and `Cf.p_base`.
5. Add an `otherwise` with an informative error for unsupported months.

Within each `switch planting_month`, a given month must appear in a single `case`. MATLAB takes the first match and leaves any later repeated `case` unreachable.

### 8.2 A New Location

A location is a folder under `data/clima/` holding an hourly weather CSV. There is no central
registry to edit: the folder name *is* the location name.

**The short way — let the downloader write the file.** `utils.download_openmeteo` fetches the
series from Open-Meteo and writes them into the right folder with the right layout:

```matlab
utils.download_openmeteo(-25.2637, -57.5759, 'asuncion_campo1', '2022-01-01', '2024-12-31')
```

That writes `data/clima/asuncion_campo1/historico_horario_20220101_20241231.csv`, which is all a
run with `forcing_mode="climate"` needs. Then:

```matlab
[Cs, Ch, Cf] = cfg.config("asuncion_campo1", "lechuga", "01-04-2023", "pulse");
```

The same function can also write historical forecasts and raw ensemble files; see its `help` for
the options (`forecast_days`, `ensemble_model`, `batch_days`). Coordinates are decimal degrees,
positive north and **positive east**, so western longitudes are negative.

**The long way — bring your own CSV.** The loader reads the Open-Meteo export layout: four
metadata lines, a blank line, then the table.

```text
latitude,37.241558
longitude,-6.801580
elevation,65.0
timezone,UTC

time,temperature_2m,relative_humidity_2m,shortwave_radiation,wind_speed_10m,surface_pressure,precipitation,rain,et0_fao_evapotranspiration
2022-01-01T00:00,11.6,75,0,2.28,1017.9,0,0,0.01
```

What matters:

- The file name must match `historico_horario_*.csv`. When several match, the loader takes the
  **most recently modified one**, not the first by name — so leaving two in the same folder is a
  silent way to run on a file you did not intend.
- The metadata block may be any length: the reader scans for the first line starting with
  `time,` and treats it as the header.
- Reference evapotranspiration arrives **precomputed** in `et0_fao_evapotranspiration` [mm]. The
  simulator does not recompute ET₀ from radiation and wind.
- `precipitation` and `rain` are both read: `rain` is used where `precipitation` is missing or
  zero.
- Daily series are **derived from the hourly ones**; there is no separate daily file to provide.
- Time is ISO 8601 without a zone offset.

> **Declared limitation — time zone.** The series are used exactly as they arrive, and the
> Open-Meteo export is in **UTC**. No conversion to local time is applied anywhere in the code.
> For sites near the Greenwich meridian the shift is one or two hours; for a site at UTC−3 or
> UTC−4 it is three or four, which moves both the irrigation start hour
> (`Cs.riego.hora_inicio`) and the midnight boundary that closes each simulated day. Before
> drawing agronomic conclusions at such a site, either shift the series to local time before
> writing the CSV, or account for the offset when interpreting hourly results. A shift must be
> a **fixed** offset, without daylight saving time: the gap and the repeated hour of a clock
> change make `clima.load_timeseries` refuse the file, because the loop reads the weather by
> row number.

**For the `forecast_rh` controller** you also need a forecast archive for that location, named
`tigge_ensemble_<year>.csv` in the same folder, **one file per calendar year the season spans**.
`config.m` resolves the sowing year's file as the entry point and
`Cs.controlador.fichero_prevision` overrides it; the loader then derives the remaining years from
the same folder and prefix, so a season crossing 31 December — lettuce sown in November runs
105 days — needs both files and names the missing one if it is absent. The 6-hourly extremes
(`tigge_extremes_<year>.csv`) are required for every year of the season, and `forecast_rh`
refuses an archive without them: the instantaneous values bias ET0 low and inflate the minimum
humidity. Use
`utils.download_tigge` to build it; the provenance and the declared simplifications of that chain
are in [`docs/forecast_rh_controller.md`](docs/forecast_rh_controller.md), Section 9.

### 8.3 A New Controller

1. Create `+control/controller_<name>.m`.
2. Add a `case` in `+control/compute_daily_irrigation_mm.m`.
3. Add the parameter block in `+cfg/config_controlador.m`.
4. Call it with:

```matlab
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "fresa", "20-04-2023", "<name>");
```

The controller may return a scalar daily dose or a `24x1` hourly vector.

It reads the day's hourly series from `ctx.y_h` and `ctx.horario` (Section 4.5); pass `ctx` to it in its `case`. To try a law without editing the dispatcher, set `Cs.controlador.tipo = "funcion"` and `Cs.controlador.funcion` to a function name or handle called with the arguments of the slot, `(y, R_RAW_mm, R_fc_mm, day_idx, ctx, Cs, Cf)`; it returns a daily dose [mm], shaped like that of `pulse`, or a `24x1` hourly vector, finite and non-negative; anything else stops the run. `test_sim/t8_hourly_signals.m` plugs its test controller in this way.

A controller that regulates water content or pressure head needs nothing else from the platform: declare `Cs.controlador.variable` and `sensor_id` (Section 4.5) and read the value from the second argument of its `case`. Pass `ctx` to it in that `case` if it needs to check which variable it received (`ctx.variable`).

A controller that consumes the weather forecast is also registered in `control.usa_prevision`. That single list decides whether the archive is loaded, whether `sim.prepare_daily_forcing` assembles the window `day.ctx`, and whether `sim.init_results` preallocates `results.plan`. The dispatcher passes `day.ctx` and `Cf` to it, and a controller that returns a plan has it archived by `sim.run_controller`.

### 8.4 A New Reconstruction Plug-in

The slot that reconstructs the controlled variable from the sensing chain lives in `+fao/`, not in `+hydrus/`: it is not an interface to the HYDRUS solver but a model in its own right.

1. Write the function in `+fao/`, following the signature of `estimate_reserve_from_sensors.m`. Its `case` receives `lect` (Section 3.3): the end-of-day reading, the day's 24 readings of the same probe and the rooting depth of the close and of each hour. Readings of other probes, the model prediction or the previous estimate do not reach the slot yet; an observer that needs them needs that wiring first.
2. Add its `case` to the `local_reconstruir` dispatcher in `+sim/run_reserve_model.m`.
3. Select it with `Cs.estimator.model`.

The rest of the wiring --- the dedicated sensor, `Cs.estimator`, the end-of-day reading in `state.theta_sensor_eod`, the hourly series in `state.theta_sensor_h` and the archiving in `results.FAO56.R_sensor_est` and `results.horario.R_obs` --- is reused unchanged. To try a map without editing the dispatcher, set `Cs.estimator.model = "funcion"` and `Cs.estimator.funcion` to a function name or handle called as `funcion(lect, theta_wp, Cs.estimator)`; it returns the reserve [mm] with the shape of `lect.theta`.

### 8.5 A New Plant Model

1. Write the function with the inputs of `fao.Water_Reserve_FAO56` and its first nine outputs, in the same order and units: the end-of-day reserve and surface-layer reserve, their hourly series, actual evaporation and transpiration, deep percolation, the maximum reserve and the absolute residual of the daily balance.
2. Add its `case` to the `local_modelo_planta` dispatcher in `+sim/run_reserve_model.m`, and its name to `local_validate_plant_model` in `+cfg/config.m`, which rejects an unknown name before day 1.
3. Select it with `cfg.config(..., "plant_model", "<name>")` or `Cs.plant_model`.

The model runs free over the day; the correction that `feedback_mode` calls for is applied afterwards, whichever model produced the prediction. The internal model of `forecast_rh` is not affected: that controller calls `fao.Water_Reserve_FAO56` itself.

---

## 9. Checks and Reproducibility

### 9.1 Baseline

For changes that should not alter behaviour:

1. Run a short simulation.
2. Compare `results_complete.mat` against `results/baseline/results_complete.mat`, normalising `results.meta.run_id`.
3. Or use `compare_runs(reference_dir, new_dir)`, which walks every numeric field of the reference at zero tolerance; with four arguments it compares one arm of two `control_effect` folders.
4. Compare the hashes of:
   - `SELECTOR.IN`
   - `ATMOSPH.IN`
   - `PROFILE.DAT`
   - `ROOTDIST.IN`
   - `METEO.IN`

### 9.2 Configuration Check

```matlab
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "fresa", "20-04-2023", "manual", ...
                          "feedback_mode", "hydrus_state", ...
                          "test_mode", true, "test_days", 5);
assert(Cs.feedback_mode == "hydrus_state")
```

Alias `simulation_mode`:

```matlab
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "fresa", "20-04-2023", "manual", ...
                          "simulation_mode", "close_loop");
assert(Cs.feedback_mode == "hydrus_state")
```

Sensor feedback:

```matlab
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-11-2023", "pulse", ...
                          "feedback_mode", "sensor_estimator");
assert(any(string({Cs.sensors.ID}) == Cs.estimator.sensor_id))
assert(isfinite(Cs.estimator.a) && isfinite(Cs.estimator.b))
```

This must resolve the dedicated sensor of the reconstruction and its calibrated coefficients.

### 9.3 Redrawing the Figures of an Archived Run

The figures can be regenerated without re-simulating, which is what to do when a label or a caption changes. `plots.generate_all` reads `daily_outputs/` from the run folder, so the run directory has to be the original one; only the `plots/` folder is rewritten.

```matlab
rd = 'results/<run_id>';
d  = load(fullfile(rd, 'simulation_workspace.mat'));

plots.generate_all(d.Cs, d.Ch, d.Cf, d.results, d.cl, d.crop_curves, rd);
```

### 9.4 Good Experimental Practice

- **Record the `run_id` *and* the commit** next to any figure, table or number that leaves the
  project. The `run_id` says which run; only the commit says which code produced it, and a
  result that cannot be tied to both cannot be reproduced.
- Do not edit `results/<run_id>/` by hand.
- Commit code and configuration changes **before** launching long simulations, so the run has a
  commit to be tied to.
- Use `test_mode=true` as a smoke test before a complete simulation, and read no result from it:
  the weather is synthetic and constant (Section 2.2).
- **If a change was not supposed to alter results, prove it**: run a real season and compare it
  against an earlier one with `compare_runs.m`, which walks the whole structure and compares
  every numeric field at zero tolerance. "It did not crash" is not "nothing changed". Archive
  that output next to the run when the claim matters.
- Compare configurations with `measure_control_effect.m` and read the metrics from `metrics.txt`
  and `summary.metrics`, never off the figures. Runs already archived go side by side with
  `utils.tabulate_runs` (Section 6.5), which reads their folders and simulates nothing.
- After changing HYDRUS parameters, first check that the generated `SELECTOR.IN` and `ATMOSPH.IN` are consistent.
- To calibrate the reserve reconstruction on a new soil, crop or depth, follow
  [`docs/calibration_workflow.md`](docs/calibration_workflow.md). **Calibrate on one season and
  report on a different one**: fitting and reporting on the same data measures the fit, not the
  reconstruction error.

### 9.5 The Runs and the Figures and Tables of the Paper

The checked numbers of Section 5 of the paper come from the runs that `materials/run_section5.m`
makes on a tree with no uncommitted changes: the reference run, two re-executions in the same
MATLAB process and the same case without warm-up. It leaves `results/section5_<id>/manifest.mat`
with their folders and the commit. The runs of Section 6, A0 to A5, are made by
`materials/run_arm.m`, one MATLAB process each, and listed in `results/section6_runs.txt`.

`materials/run_all.m` then regenerates the figures and the checked numbers from those runs into
`results/materials_<id>/`, without re-simulating anything:

```
matlab -sd <repo root> -batch "addpath('<repo root>'); addpath('<repo root>/materials'); run_section5"
matlab -sd <repo root> -batch "addpath('<repo root>'); addpath('<repo root>/materials'); arm = 0; run_arm"
matlab -sd <repo root> -batch "run('materials/run_all.m')"
```

`materials/README.md` lists every script with the file it writes, and which figure or table of
the paper each file feeds.

---

## 10. Quick Reference

### 10.1 Water Reserve

| Variable | Unit | Description |
|---|---:|---|
| `R` / `W_Res` | mm | Root-zone reserve above `theta_wp`. |
| `Rsl` / `W_Res_SL` | mm | Reserve of the surface evaporative layer. |
| `R_RAW` | mm | Threshold reserve. Two things share the name: inside `fao.Water_Reserve_FAO56` it is `(1 - p) TAW`, where the FAO-56 plant model starts reducing transpiration (its Eq. 84); in `day.R_RAW_mm` it is the controller's **set-point**, which `Cs.controlador.raw_mode` may derive from the Feddes stress head instead, and which is built with the evapotranspiration of the previous day (`p_base` or `P2H` on day 1). The controller's choice does not change the plant model's. See `cfg.config_controlador`. |
| `R_FC` | mm | Reserve equivalent to field capacity. |
| `Rmax` | mm | Reserve at saturation. |
| `Dr` | mm | Depletion below field capacity. |
| `De` | mm | Depletion of the evaporative layer. |

### 10.2 Configuration

| Field | Domain | Description |
|---|---|---|
| `Cs.feedback_mode` | simulation | Source that corrects the plant-model state. |
| `Cs.plant_model` | simulation | Selected plant model (`"fao56"`). |
| `Cs.forcing_mode` | simulation | Real/test weather, or custom. |
| `Cs.controlador.tipo` | simulation | Selected controller. |
| `Ch.selector_in.B.soil` | HYDRUS | VG parameters used by HYDRUS. |
| `Ch.selector_in.G.Feddes` | HYDRUS | Root water uptake parameters, set per crop by `cfg.feddes_catalog` unless `"feddes", "fijo"`. |
| `Ch.feddes_catalogo` | HYDRUS | Which catalogue entry was used, its source, and `propio = false` when the crop had no entry and the reserve set was used. |
| `Cf.soil` | FAO | VG parameters used by FAO. |
| `Cf.theta_fc` | FAO | Water content at field capacity. |
| `Cf.theta_wp` | FAO | Water content at permanent wilting point. |
| `Cf.p_mode` | FAO | Daily or hourly variation of `p`. |
| `Cf.delta_Zr_mode` | FAO | Reference water content for root growth. |

### 10.3 Results

| Field | Description |
|---|---|
| `results.FAO56.R_mm` | Hourly plant-model reserve `[n_days x 24]`. |
| `results.FAO56.R_daily` | Plant-model reserve at the end of each day. |
| `results.FAO56.R_sensor_est` | Reserve reconstructed from the sensor, end of day. Filled in **every** mode. |
| `results.horario.R_pred`, `.R_hydrus`, `.R_obs`, `.theta_s` | The day's hourly series `[n_days x 24]`, end of each hour, in every mode: plant-model prediction, reference-plant reserve, observer's daily map hour by hour, accepted readings of the observer's probe (Section 4.5). |
| `results.control.y`, `results.control.y_h` | What the controller received: `y`, and the series `ctx.y_h` that came with it `[n_days x 24]`. |
| `results.FAO56.sensor_rechazo` | Why the day's probe reading was rejected: 0 accepted, 1 outside the physical range, 2 stuck probe, 3 impossible hourly jump, NaN not evaluated. |
| `results.FAO56.residuo_mm` | Absolute residual of the plant model's full daily balance identity [mm]; NaN on days that did not run. |
| `results.hydrus.profiles` | Daily profiles read from HYDRUS. |
| `results.hydrus.ET` | ET components computed from HYDRUS (`T_act_h`, `E_act_h`, `ETc_act_h`, in mm/h). |
| `results.hydrus.coupling.R_mm` | Reference reserve integrated from the HYDRUS profile. |
| `results.hydrus.coupling.DP_rz_mm` | Drainage through the **base of the root zone** [mm/day], positive downwards. |
| `results.hydrus.coupling.DP_mm` | Drainage through the **base of the column** (2 m) [mm/day]. |
| `results.hydrus.coupling.RO_mm` | Surface runoff [mm/day]. |
| `results.hydrus.sensors` | Virtual sensor readings, one cell per day. |
| `results.hydrus.balance` | HYDRUS water-balance closure per day (`WatBalT`, `WatBalR`). |
