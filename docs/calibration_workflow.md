# Calibrating the reserve reconstruction from a point sensor — procedure

Procedure for repeating the calibration on **other soils, crops, depths and seasons**.

> **Which metric decides.** The controller acts once a day on the reserve reconstructed at
> the **end of the previous day** (`run_controller` reads `state.W_Res_prev`, which the
> reconstruction branch overwrites at the close of the day). The metric that governs the
> design decisions --- sensor depth and mapping variant --- is therefore the **end-of-day
> reconstruction error**, `R_est(k)` against the reference at the same instant. The error on
> the hourly pairs is information, not a selection criterion.

---

## 1. What is calibrated, and why

A moisture sensor measures at **one point**; the water balance needs the **root-zone
mean**. The difference between the two is not instrument error: it is **representativeness
error**, and it depends on the geometry (where the sensor sits relative to the root zone)
and on the state of the profile (drying phase, wetting transients).

Calibration fits a representativeness transfer function:

```
theta_bar = a * theta_sensor + b        →      R = 1000 * Zr * (theta_bar - theta_wp)
```

and the resulting reserve feeds the controller.

**Field precedent:** Hendrickx et al. (SWIM², *Water Resources Research*) do exactly this:
they install sensors at 15 cm to represent the 0-30 cm layer and fit `theta_0-30 = -0.006
+ 1.26 * theta_sensor` (R² = 0.67, RMSE = 0.043 m³/m³) against gravimetric samples. Two
differences from the present case, both important:

- they represent a **fixed layer** (0-30 cm); here the root zone **grows** through the
  cycle;
- their R² and RMSE include instrumental noise and spatial variability; with virtual
  sensors the measured error is **only** the representativeness one, which is why it comes
  out far smaller. Do not compare the two sets of figures without saying so.

---

## 2. The complete workflow

```
sweep_sensor_depth.m      → collects readings at SEVERAL depths (3 seasons)
analyze_sensor_depth.m    → picks depth and mapping variant (offline, no simulation)
        ↓ (set the chosen depth in +cfg/config_sensores.m)
calibrate_sensor_estimator.m → fits M1 and M5 on end-of-day pairs, MERGES the set into the
                               library +cfg/sensor_estimator_coeffs.m
evaluate_sensor_estimator.m  → applies it to another season and archives the report
measure_control_effect.m     → measures what each feedback source does to the CONTROL
```

**The coefficient file is a library, with one set per crop and sowing month.** Calibrating
a new season does not erase the rest: it replaces only the set with the same key. This is
indispensable when working with more than one regime (here: April and November sowings),
because the coefficients **do not transfer between regimes**. The selection is made by
`cfg.pick_estimator_coeffs(crop, month)`, which warns when there is no set for the current
case instead of silently applying another. To calibrate several in a row, set `cal` in the
workspace before each call rather than editing the file.

**The golden rule of the procedure: calibrate and evaluate on DIFFERENT seasons.**
Evaluating on the calibration season measures the fit, not the ability to transfer.
`evaluate_*` detects this and marks the report as `IN-SAMPLE`.

### 2.0 Separation of seasons: calibration / validation / test

| role | what it does | consequence of skipping it |
|-------|----------|--------------------------|
| calibration | fits the coefficients | — |
| validation | **decides** depth and mapping variant | deciding on the test season biases the reported error optimistically (*winner's curse*) |
| test | looked at only for the **final report** | — |

`sweep_sensor_depth.m` accepts all three and `analyze_sensor_depth.m` respects the
separation: it chooses on validation and reports on test, always contrasting against not
calibrating.

When a scenario does not have three seasons (it happens: weather availability rules), it
**inherits the depth and the variant chosen in another scenario** rather than deciding
them on its only season. This is correct as well as practical: installation depth is **a
single decision**, not one per season --- in the field the sensor is buried at one depth
and left there.

### 2.1 Depth sweep

Virtual sensors **cost no simulation**: they are integrated from the `theta(z)` profile
HYDRUS already computes. Instrumenting a run with 8 depths costs the same as with one.
This is why the sweep separates collection (expensive) from analysis (cheap):

```matlab
run('sweep_sensor_depth.m')     % 3 runs; edit the `sw` block at the top
run('analyze_sensor_depth.m')   % seconds; tries variants without simulating again
```

Mapping variants compared by `analyze_sensor_depth.m`:

| id | form | comment |
|----|-------|-----------|
| M0 | `theta_bar = theta_s` | reference: no calibration. **Always include it**: if the mapping does not beat it, calibration buys nothing |
| M1 | `a*theta_s + b` | map `affine`, one of the two maps provided |
| M2 | `a*theta_s + b + c*Zr` | the offset depends on Zr; not provided in the code |
| M3 | `(a + c*Zr)*theta_s + (b + d*Zr)` | interaction; 4 parameters, watch for overfitting; not provided in the code |
| M4 | M1 by thirds of Zr | discontinuous: may cause jumps in `R_est` at the irrigation threshold |
| M5 | `(a + c*Zr)*theta_s + b` | only the slope depends on Zr; map `affine_zr_slope`, the other map provided. The paper calls it M2, which is not the M2 of this table |

**The central lesson: no variant should be presumed to win everywhere.** With many wetting
and drying cycles there may be signal enough to identify the dependence on `Zr`; with few,
the two extra coefficients of M3 can fit noise and do worse than not calibrating. It is a
classic bias-variance trade-off. For a new site: **do not presume the variant, measure it**,
with M0 as the obligatory reference.

### 2.2 Calibration and evaluation

The case is edited in a block at the top of each script (`cal` / `evalc_case`): location,
crop, sowing date, controller.

The coefficients are fitted on **end-of-day pairs**, with the end-of-day `Zr`, because the
controller decides once a day on the end-of-day reserve. Both scripts also print, as
information, the error of the same coefficients on the 24 hourly pairs of each day.

They are stored in the corresponding entry of `+cfg/sensor_estimator_coeffs.m` (`a`,`b` for
M1, `zr5` for M5), written **atomically**, with the identity of the case inside the entry
itself (crop, location, date, sowing month, sensor, depth, window).

---

## 3. Decision criteria

**Reconstruction error is not a control result.** A map can reconstruct worse and
irrigate better, or the other way round: the reconstructed reserve enters the controller
through a threshold, and what counts is which side of the threshold it falls on each day,
not the mean error. To close a design decision one must also measure applied water,
drainage below the root zone, actual transpiration and the deficit against the potential
--- that is `measure_control_effect.m`.

**The state errors of that comparison are not homogeneous across modes.** Each mode
irrigates differently, so each error is measured on its own trajectory. To compare
mappings on equal terms they must be evaluated passively on a single trajectory
(`evaluate_sensor_estimator.m`); the errors from `measure_control_effect.m` describe each
closed loop, they do not rank reconstructions.

**Measuring the value of feedback requires declaring the regime, and the result may not be
to one's liking.** Judge it by the physical criterion, the transpiration deficit measured on
the plant, and do not rationalise a result that contradicts the expected conclusion: "days
below `R_RAW`" measures adherence to the model threshold, not damage to the crop.

**For the loop, bias weighs more than RMSE.** A systematic bias shifts the effective
triggering threshold of the controller (it always irrigates earlier, or always later);
random error averages out across days. This is why the set with the lower **end-of-day
bias** is chosen, even when its RMSE is marginally worse.

**Always compare against M0 (no calibration).** Calibration can reduce the bias and leave
the RMSE almost unchanged, and coefficients from another season can **make things worse**.
Without M0 that goes undetected.

**Declare the autocorrelation.** The 24 hourly samples of one day are not independent: the
effective N is far below the nominal one, so confidence intervals and significance tests
must **not** be derived from that N.

---

## 4. Pitfalls

1. **MATLAB's function cache.** `+cfg/sensor_estimator_coeffs.m` is regenerated, but
   MATLAB keeps the compiled version in memory: an evaluation launched after a calibration
   in the same session can use the **previous** coefficients without warning. The scripts
   call `clear functions; rehash;` for this reason. Repeat this when writing new scripts
   that read freshly generated coefficients.
2. **`test_mode` is NOT "the same season, shorter".** It replaces the weather with
   **constant synthetic** series (`+clima/load_timeseries.m`). It serves to check that the
   code runs; **no result figure may come from a run with `test_mode`**.
3. **The growing root zone.** A sensor at a fixed depth represents the young root zone
   well and the mature one badly: its error grows with `Zr`, and with large `Zr`
   **calibrating can make things worse** than not calibrating. This is the reason for
   variant M2.
4. **The solver's `dtMax`.** Under drip irrigation, a maximum step of 1 h crosses the
   wetting front in one go and degrades mass closure; the default is 15 min
   (`+cfg/config_hydrus.m`). `TolTh`/`TolH` control the change between two iterations
   within a step (HYDRUS manual, Table 12.2), not the discretisation error between steps.
5. **The reconstruction function is vectorised.** `fao.estimate_reserve_from_sensors`
   operates element by element; if hourly series are passed to it, `Zr` must be the hourly
   vector, not a scalar.

---

## 5. What to change for another site

| Change | Where | Does it force recalibration? |
|--------|-------|----------------------|
| Crop | argument of `cfg.config` | **Yes** (changes Zr(t) and the cycle) |
| Soil | `+cfg/config_soil.m` / `config_hydrus.m` | **Yes** (changes retention and drainage) |
| Sensor depth or window | `+cfg/config_sensores.m` | **Yes** |
| Season | argument of `cfg.config` | No, but **evaluate** on it to check transferability |
| Controller | argument of `cfg.config` | Not for the mapping; it does change the wetting pattern |

`cfg.config` **warns** when the loaded coefficients do not match the crop or the sensor
geometry of the current case. The warning does not abort: using coefficients outside their
case may be deliberate in a sensitivity study.

Sowing months supported per crop: see the `switch planting_month` of `+cfg/config_crop.m`
(the phenological stages come from Table 11 of FAO-56, and the length of the cycle depends
on the month).

---

## 6. Automation for many sites

`sweep_sensor_depth.m` is parameterised **without editing it**, by defining `sweep_case`
in the workspace before calling it (it accepts `ubicacion`, `cultivo`, `controlador`,
`siembras`, `etiquetas`, `profundidades_cm`, `ventana_cm`, `salida`). That is the entry
point for sweeping many sites from a master script:

```matlab
sweep_case = struct('cultivo', "lechuga", 'siembras', ["01-04-2022","01-04-2023","01-04-2024"], ...
                    'etiquetas', ["calibracion","validacion","test"], ...
                    'salida', fullfile(root,'results','sweep_example.mat'));
run('sweep_sensor_depth.m')
```

The bottleneck is the simulation, not the fit. To scale:

1. One collection run per (site × season), with **all** the candidate depths instrumented
   at once (`sweep_sensor_depth.m`).
2. All fitting and comparison of variants offline, on the saved `.mat` files.
3. Store per site: coefficients, identity of the case, out-of-sample metrics **and** the
   comparison against M0. Without M0 there is no way to claim that calibration buys
   anything.
