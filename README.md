# Hydrus Irrigation Simulator

A research irrigation simulator that couples MATLAB, FAO-56 and HYDRUS-1D in a daily loop. HYDRUS-1D acts as the **reference plant**, solving water flow through the soil profile; an hourly FAO-56 water balance acts as the **plant model**, a reduced-order description of the same profile that supplies the water reserve, the variable the controller acts upon in the reference configuration.

The repository exists to test irrigation strategies, to compare a reduced-order model against a physically richer numerical solution, and to keep reproducible outputs for later analysis.

## Capabilities

- FAO-56 dual crop coefficient water balance, reformulated from depletion `Dr` to water reserve `R`.
- Hourly resolution within a daily cycle: 24 steps per day for ET0, rainfall, irrigation and potential demand.
- HYDRUS-1D as the reference plant: Richards equation and Feddes root water uptake.
- Controllers `pulse`, `manual`, `custom` and `forecast_rh` (weather-forecast driven, with the plant model as internal model).
- Declarable controlled variable (`Cs.controlador.variable`): the root-zone reserve by default, or the water content or pressure head at a virtual probe, with its source set by `feedback_mode` (see `user_guide.md`, Section 4.5).
- Virtual sensors on the reference-plant profile, each declaring what it measures (`theta` or pressure head `h`) and its measurement model: the average over a configurable sensing volume, as a TDR/FDR probe reads, or the value at one depth, as a tensiometer reads.
- Configuration split across three domains: `Cs` simulation case, `Ch` HYDRUS and `Cf` FAO-56.
- Complete per-run outputs under `results/<run_id>/`, including the configuration used, daily HYDRUS outputs, `.mat` files and figures.

## Documentation

| Document | Use |
|---|---|
| [user_guide.md](user_guide.md) | Operating manual: installation, execution, configuration, data structures and how to extend the simulator. |
| [theory.md](theory.md) | Physical and mathematical basis: hourly FAO-56, water reserve, drainage and coupling to HYDRUS. |
| [README.md](README.md) | Quick entry point to the project. |

## Requirements

- MATLAB R2020b or later.
- HYDRUS-1D v4.xx installed locally.
- The `H1D_CALC.exe` executable reachable from the path configured in `+cfg/config.m`.
- Hourly weather data under `data/clima/<location>/` when `forcing_mode="climate"` is used.

The default path to the executable is set in `+cfg/config.m`:

```matlab
Ch.paths.hydrus_exec = 'C:/Program Files (x86)/PC-Progress/Hydrus-1D 4.xx/H1D_CALC.exe';
```

## Quick Start

From MATLAB, with the repository root as the working directory:

```matlab
main
```

Or headless, from a shell:

```text
matlab.exe -sd <repository root> -batch "addpath('<repository root>'); run('main.m')"
```

`main.m` keeps the flow of the simulator visible: it configures the case, prepares the environment, loads the weather series, computes the crop curves, initialises state and results, runs an optional spin-up, walks through the daily loop and saves the results.

The current configuration call returns three structures:

```matlab
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "pulse", ...
                          "forcing_mode", "climate", ...
                          "feedback_mode", "open_loop", ...
                          "test_mode", true, ...
                          "test_days", 5);
```

> **`test_mode=true` is a smoke test, not a short season.** It replaces the weather with constant
> synthetic series, so results from it are not interpretable. Use it to check that the chain runs,
> then set it to `false` for anything you intend to read.

Required arguments:

| Argument | Example | Description |
|---|---|---|
| `ubicacion` | `"sevilla_bioalverde"` | Folder inside `data/clima/`. |
| `cultivo` | `"lechuga"` | Crop defined in `+cfg/config_crop.m`. |
| `fecha_siembra` | `"01-04-2022"` | Format `dd-MM-yyyy`; the month is extracted automatically. |
| `controlador` | `"pulse"` | `"pulse"`, `"manual"`, `"custom"` or `"forecast_rh"`. |

Name-value options:

| Option | Values | Description |
|---|---|---|
| `"forcing_mode"` | `"climate"` or `"custom"` | Weather source: real/test CSV, or prescribed forcing. |
| `"feedback_mode"` | `"open_loop"`, `"hydrus_state"`, `"sensor_estimator"` | Source that corrects the plant-model state, and source of the controlled variable. |
| `"simulation_mode"` | `"open_loop"`, `"close_loop"`, `"sensor_model"` | Alias of `feedback_mode`. `"close_loop"` maps to `feedback_mode="hydrus_state"`. |
| `"test_mode"` | `true` or `false` | Uses constant synthetic weather for short trial runs. |
| `"test_days"` | integer | Effective number of days when `test_mode=true`. |

## Feedback Modes

`feedback_mode` does not decide whether HYDRUS runs; it decides whether the internal state of the plant model is corrected from an external source at the end of the day. The three modes span the observability of the loop, from no plant state at all to the complete profile.

| `Cs.feedback_mode` | Meaning |
|---|---|
| `"open_loop"` | FAO-56 keeps its own reserve `R` and evaporative layer `Rsl` with no external correction. This is the mode to use when assessing the plant model itself. |
| `"hydrus_state"` | Corrects `W_Res_prev` and `W_Res_SL_prev` with reserves integrated from the HYDRUS profile, that is, from the full state of the reference plant. |
| `"sensor_estimator"` | Corrects `W_Res_prev` with the reserve reconstructed from ONE point virtual sensor (`+fao/estimate_reserve_from_sensors.m`). This is the realistic feedback path: the controller never sees the whole profile, only a reading. |

The plant model itself is a plug-in too: `Cs.plant_model` (option `"plant_model"` of `cfg.config`) selects it, `"fao56"` (the hourly FAO-56 balance, `+fao/Water_Reserve_FAO56.m`) by default, and `sim.run_reserve_model` dispatches it. Whichever model predicts, the feedback above is applied after it.

### Soft-Sensor Reconstruction

`sensor_estimator` reconstructs the root-zone reserve from the end-of-day reading of a dedicated virtual sensor, in two steps:

1. A representativeness transfer function (point reading -> root-zone mean): `theta_bar = a*theta_s + b`.
2. The FAO-56 reserve reformulation: `R = 1000 * Zr * (theta_bar - theta_wp)`.

`R` is not clipped (it may fall outside `[0, TAW]`): it is a reconstructed state, not a physical water content. This is symmetric with `hydrus_state`, which does not clip either.

| Piece | Where |
|---|---|
| Dedicated sensor `S_{est}` (15 cm, 7 cm window) | `+cfg/config_sensores.m` |
| Coefficient library (one set per regime) | `+cfg/sensor_estimator_coeffs.m` (auto-generated) |
| Selection of the set for the current case | `+cfg/pick_estimator_coeffs.m` |
| `affine` plug-in (constant coefficient mapping) | `+fao/estimate_reserve_from_sensors.m` |
| `affine_zr_slope` plug-in (M5, the map the paper calls M2: the slope depends on `Zr`) | `+fao/estimate_reserve_from_sensors_zr.m`, with `d = 0` |
| Plug-in selection | `Cs.estimator.model` (dispatched in `+sim/run_reserve_model.m`) |
| End-of-day reading | `state.theta_sensor_eod`, filled in `+sim/run_sensing.m` |
| The day's 24 readings of the same probe | `state.theta_sensor_h`, same place; passed to the observer with the end-of-day reading and the hourly rooting depth (`lect`), and not read by the two maps shipped |
| Consuming branch | `+sim/run_reserve_model.m` |

The reconstructed reserve is **always** stored in `results.FAO56.R_sensor_est` (one value per day), including in modes that do not feed it back: there it is a passive diagnostic of the reconstruction error under the same plant trajectory, and it is drawn in the `R` evolution figure.

#### Calibration and evaluation

The coefficients are fitted offline by unweighted least squares on **a season other than the one used for evaluation**. They are fitted on **end-of-day pairs**, because the controller decides once a day on the end-of-day reserve; the observer applies the same coefficients hour by hour between closes.

```matlab
run('sweep_sensor_depth.m')           % instruments N depths in a single run
run('analyze_sensor_depth.m')         % picks depth and plug-in (offline, no simulation)
run('calibrate_sensor_estimator.m')   % fits both sets and stores them
run('evaluate_sensor_estimator.m')    % applies them to another season and archives the report
```

**Two plug-ins in the same slot.** `affine` uses constant coefficients; `affine_zr_slope` (M5)
lets the slope depend on rooting depth, `theta_bar = (a + c*Zr)*theta_s + b`. The sensor sits at a
fixed depth while the root zone grows, so a constant mapping averages two geometrically different
situations; over a season `Zr` grows almost linearly with time, so the term in `Zr` also absorbs
the drift of the season. Which is better depends on the regime, and is measured on a held-out
season against the uncalibrated reading. `affine` is the default and `affine_zr_slope` has to be
selected explicitly.

**Three seasons with separate roles.** `sweep_sensor_depth.m` accepts a calibration season (which
fits), a validation season (which decides depth and plug-in) and a test season (looked at only
for the final report). Choosing and reporting on the same season biases the result optimistically;
`analyze_sensor_depth.m` keeps that separation and always contrasts against not calibrating.

**Which metric decides.** The controller acts once a day on the reserve reconstructed at the end
of the previous day, so the metric governing design decisions is the **end-of-day** reconstruction
error. The hourly reconstruction is a diagnostic, not a criterion.

> Full procedure (calibrating another soil, crop, depth or season; decision criteria; known
> pitfalls): **[`docs/calibration_workflow.md`](docs/calibration_workflow.md)**.

Calibration prints the error of each map on the end-of-day pairs (and, as information, on the hourly pairs) and writes `+cfg/sensor_estimator_coeffs.m` atomically. Evaluation archives `evaluation_sensor_estimator.txt` and `.mat` in the run folder, includes an uncalibrated row as a reference, and warns when the season coincides with the calibration season (the numbers would then be in-sample). The case is edited in the leading block of each script; `calibrate_sensor_estimator.m` and `measure_control_effect.m` also honour a case already defined in the workspace (`cal` and `caso` respectively), whereas `evaluate_sensor_estimator.m` always takes the one written in the file.

**The coefficient file is a LIBRARY**, not a single set: it holds one calibration per **crop and sowing month**, and calibrating a new season **merges** rather than overwrites. This is necessary because the coefficients do not transfer between irrigation regimes: the same sensor, crop and soil yield different mappings depending on whether the profile goes through many wetting and drying cycles or stays wet and uniform. The selection is made by `cfg.pick_estimator_coeffs`, which **warns and returns `encontrado = false`** when no set exists for the current case, rather than silently applying one from another regime.

If `+cfg/sensor_estimator_coeffs.m` does not exist, `cfg.config` falls back to the identity (`a=1`, `b=0`) and says so. Changing crop, soil or sensor depth requires recalibration; `cfg.config` warns when the loaded coefficients do not match the current case.

```matlab
run('measure_control_effect.m')   % what the richness of the feedback does to the CONTROL
```

It runs the same season under five sources of the controlled variable (`open_loop`, uncalibrated sensor, `affine`, `affine_zr_slope`, `hydrus_state`) and compares them in the quantities that judge a controller: water applied and number of events, drainage below the root zone, actual transpiration and its deficit against the potential, and the error of the variable the controller consumes when deciding. The report is archived under `results/control_effect_<id>/`. Runs that are already archived, by `main.m` or by any driver, are put side by side on the same metrics with `utils.tabulate_runs` (see Outputs), which simulates nothing.

### Hourly Signals

The controller decides once a day, but it receives the day that has just closed hour by hour, not only its close: with the controlled variable `y`, the series `ctx.y_h` of the same source (`ctx.y_h(24) == y` whenever the series exists; `NaN` on day 1) and, in `ctx.horario`, the hourly series its feedback mode admits --- the plant-model prediction in `open_loop`; also the observer's probe readings and its estimate in `sensor_estimator`; also the reference-plant reserve in `hydrus_state`. The filter is the platform's: a series the mode does not admit is absent from `ctx`. All four series are archived in every mode in `results.horario`. The controllers shipped do not read the new fields, so their decisions are unchanged. Details in `user_guide.md`, Section 4.5.

## Configuration Structures

`cfg.config` builds three structures directly, one per domain:

| Struct | Domain | Examples |
|---|---|---|
| `Cs` | Simulation case | project paths, crop identity in `Cs.crop`, controller, irrigation, sensors, plots, `feedback_mode`, `forcing_mode`, spin-up, test mode. |
| `Ch` | HYDRUS-1D | executable, templates, `SELECTOR.IN`, `ATMOSPH.IN`, `PROFILE.DAT`, `ROOTDIST.IN`, `METEO.IN`, HYDRUS initial conditions. |
| `Cf` | FAO-56 | FAO crop parameters in `Cf.crop`, FAO soil, `theta_fc`, `theta_wp`, `p_mode`, `delta_Zr_mode`, evaporative layer, Raes drainage, FAO initial conditions. |

The separation makes it possible to study, for instance, different van Genuchten soils for HYDRUS and for FAO: `Cf.soil.sync_from_hydrus=true` copies the parameters from HYDRUS; `false` allows `Cf.soil.*` to be prescribed independently.

## Outputs

Every run creates `results/<run_id>/`:

```text
results/<run_id>/
├── config_used/              # Cs, Ch and Cf as used, for reproducibility
├── daily_outputs/            # Daily copy of the HYDRUS outputs
├── hydrus_work/              # HYDRUS working files
├── plots/                    # Post-simulation figures
├── metrics.txt               # Evaluation metrics of the run, human-readable
├── results_complete.mat      # Complete results
├── results_summary.mat       # Compact summary, including summary.metrics
├── simulation_workspace.mat  # Reduced workspace
└── README.txt                # Run summary
```

The figure `plots/fao_reserve_R_evolution.png` is the main view for reading the root-zone reserve, the stress thresholds, the irrigation events and the residual between plant model and reference plant when both are available.

Runs already archived can be put side by side on the control metrics without running anything again:

```matlab
txt = utils.tabulate_runs(["results/<run_id_1>", "results/<run_id_2>"]);   % or a bare run_id, looked up under results/
```

Each folder gives one row of the table of `control_effect.txt`, labelled with its identifier, with a header that says what identifies the run (commit, crop and sowing date, days, feedback mode, controller, soft-sensor map). The metrics come from the archive alone: `summary.metrics.control` of `results_summary.mat` when the run was closed with the `Control` section of `metrics.txt`, or, for runs archived before it existed, `sim.control_metrics` on `results_complete.mat` and the archived HYDRUS outputs. The text goes to `results/runs_table_<id>/runs_table.txt` (or to the folder or `.txt` file given as second argument) with a `.mat` next to it. Nothing is compared or judged.

### Water leaving the domain through its boundaries

`results.hydrus.coupling` stores three daily fluxes, all in mm and positive when water leaves the domain:

| Field | What it measures | What it is for |
|---|---|---|
| `DP_rz_mm` | net flux through the **base of the root zone**, `z = -Zr` | **the percolation loss a controller can avoid** |
| `DP_mm` | flux through the **base of the column** (2 m) | balance of the complete profile |
| `RO_mm` | surface runoff | surface balance |

The distinction is not cosmetic, and **how much the bottom flux tells you depends on the regime**: when the wetting front does not reach the bottom of the column, `DP_mm` says little about the controller; when it does, the bottom responds late and mixes the controller's effect with the draining of the deep profile. This is why controllers are judged with `DP_rz_mm`.

`DP_rz_mm` is computed in `+hydrus/calc_rootzone_drainage.m` by interpolating the nodal flux to the rooting depth at each instant (the root zone grows within the day) and integrating by the trapezoidal rule; its two limitations --- hourly quadrature against the exact cumulative values of HYDRUS, and the absence of a moving-boundary term --- are documented in `theory.md` §7.1. `DP_mm` and `RO_mm` come from the cumulative values in `T_Level.out`.

## Repository Layout

| Path | Role |
|---|---|
| `main.m` | Main script; keeps the daily loop visible. |
| `calibrate_sensor_estimator.m` | Fits the coefficients of one season and merges them into the library. |
| `evaluate_sensor_estimator.m` | Applies the stored coefficients to another season. |
| `sweep_sensor_depth.m` / `analyze_sensor_depth.m` | Choose sensor depth and reconstruction plug-in. |
| `measure_control_effect.m` | Compares the feedback sources, or any set of arms defined in `configs`, in control metrics. |
| `materials/` | `run_section5.m` and `run_arm.m` make the simulations of Sections 5 and 6 of the paper; `run_all.m` regenerates their figures and checked numbers from the archived runs ([`materials/README.md`](materials/README.md)). |
| `+cfg/` | Configuration by domain: soil, HYDRUS, FAO, controller, sensors, plots and custom forcing. |
| `+sim/` | Orchestration: environment, weather, crop curves, state, spin-up, controller, plant, sensing, reserve model and finalisation. |
| `+fao/` | Hourly FAO-56 model: water reserve, potential ET, Kcb, Zr, auxiliary Feddes stress. |
| `+hydrus/` | HYDRUS-1D file interface and execution. |
| `+control/` | Irrigation controllers and hourly distribution. |
| `+plots/` | Post-simulation figure generation. |
| `+utils/` | Post-simulation analysis and weather data download. |
| `data/clima/` | Weather series by location. |
| `ref_templates/` | Base HYDRUS-1D templates. |

## Daily Cycle

The main loop of `main.m` follows this sequence:

1. `sim.prepare_daily_forcing`: phenology, hourly weather, potential ET and thresholds.
2. `sim.run_controller`: irrigation decision.
3. `sim.run_plant`: writing the HYDRUS files, running them, reading the outputs and the depletions.
4. `sim.run_sensing`: virtual sensor readings from the profile of the day.
5. `sim.run_reserve_model`: hourly FAO-56 balance and, where applicable, the `hydrus_state` or `sensor_estimator` feedback.

`day` is the workspace of one daily iteration, `state` persists between days and `results` accumulates the series and profiles.

## Recommended Checks

For a quick check during development:

```matlab
% In main.m, or in the call to cfg.config:
"test_mode", true, "test_days", 5
```

After changes that should not alter the simulation, compare against a baseline:

- `results_complete.mat`, normalising `results.meta.run_id` when only the identifier changes.
- `daily_outputs/day_*/SELECTOR.IN`, `ATMOSPH.IN`, `PROFILE.DAT`, `ROOTDIST.IN`, `METEO.IN` through hashes.

## Extending the Simulator

- New crop: add a `case` in `+cfg/config_crop.m`.
- New location: add a folder under `data/clima/<location>/` with an hourly CSV compatible with `+clima/load_timeseries.m`.
- New controller: create `+control/controller_<name>.m`, add the `case` in `+control/compute_daily_irrigation_mm.m` and the parameter block in `+cfg/config_controlador.m`. It reads the day's hourly series from `ctx.y_h` and `ctx.horario`. A law can also be tried without editing the dispatcher, through `Cs.controlador.tipo = "funcion"` and a handle in `Cs.controlador.funcion`.
- New sensor-based reconstruction plug-in: write the function in `+fao/` and add its `case` to the `local_reconstruir` dispatcher in `+sim/run_reserve_model.m`, which hands it `lect`: the end-of-day reading, the day's 24 readings of the same probe and the rooting depth of the close and of each hour. Other probes, the model prediction and the previous estimate (what a Kalman-type observer would need) do not reach the slot yet. A map can also be tried without editing the dispatcher, through `Cs.estimator.model = "funcion"` and a handle in `Cs.estimator.funcion`. The rest of the wiring --- dedicated sensor, `Cs.estimator`, `state.theta_sensor_eod`, the hourly series and the archiving --- is reused unchanged.
