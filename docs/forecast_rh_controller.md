# `forecast_rh`: threshold controller with a forecast set-point and a model-based rainfall credit

Methods note of the forecast-driven controller plug-in, `+control/controller_forecast_rh.m`. It
describes what the code does. If the two ever disagree, the code is right and this note is
wrong.

It is a **reference plug-in**, deliberately simple. Its purpose is to show a controller that
uses the platform's own plant model as its internal model, with a forecast as disturbance
input. It is not a contribution in control design.

---

## 1. What it is, and what it is not

A **rule-based** controller. Each day it projects the next days with the hourly FAO-56
balance of the plant model, `fao.Water_Reserve_FAO56` (dual Kc, Raes drainage, runoff at
saturation), driven by the forecast. It then applies one explicit law.

- **Not model predictive control.** There is no cost function and no optimisation over a
  sequence of controls. There is no terminal constraint, and no stability or recursive
  feasibility is claimed. The state constraint, keeping the reserve above the stress
  set-point, is soft: the trigger pursues it and nothing enforces it.
- **The horizon is not a decision horizon.** The window enters today's decision in exactly
  two places: the rainfall credit, over the whole window, and the one-day projection of
  the trigger and the floor, for today only. The projection of days 2..H is an open-loop
  plan. It is archived and never applied.
- **The forecast is deterministic.** One member is used (the control member of the ECMWF
  TIGGE ensemble), with no discount for lead time or uncertainty.

## 2. Information at decision time

On day *k* the controller knows:

- **The estimated state at the end of day *k−1*.** This is the reserve $\hat R_k$ that the
  run's `feedback_mode` provides, the evaporative-layer reserve $\hat R_{sl,k}$ and the
  rooting depth.
- **The forecast issued on day *k*** for days $k \dots k+H_k-1$: daily rainfall, ET0, 2 m
  wind speed and minimum relative humidity. With `fuente_prevision = "oraculo"`, the
  observed season is served instead, as an experimental arm that bounds the value of the
  forecast information.
- **The phenology.** It does not depend on the weather: tabulated Kcb, crop height,
  whether FAO-56 Eq. 70 applies, and the daily and hourly rooting depth.

$H_k = \min(H, \text{days left})$, with $H$ = `horizonte_dias` (3 by default). The TIGGE
archive reaches 240 h of lead time, that is 10 daily blocks. A larger $H$ is rejected when
the archive is loaded. The archive, its provenance and the treatment of its fields are
described in §9.

Block 1 is the issue day as a whole, 00–24 UTC. The forecast is issued at 00 UTC and the
state is the reserve at the end of the previous day, so the two frames match.

Nothing climate-dependent from the observed record enters the window. Kcb, Kcmax and the
canopy cover are recomputed from the forecast $u_2$ and $RH_{min}$ with
`fao.kcb_climate_adjust` and `fao.calc_fc`. `sim.prepare_daily_forcing` hands the
controller the tabulated Kcb and never the season curves, which were adjusted with the
observed climate.

## 3. The law

**Forcing inside the window.** For each day $j$, rainfall and ET0 are spread flat over
24 h. The potential transpiration and evaporation come from `fao.calc_potential_etc`. The
depletion fraction uses the same expression, in the same order of operations and with the
same `p_mode` branches, as the plant:

$$
p_j = \operatorname{sat}_{[0.1,\,0.8]}\big(p_{base} + 0.04\,[5 - (\hat T_{pot,j} + \hat E_{pot,j})]\big).
$$

Write $F_j(x, I)$ for one day of `fao.Water_Reserve_FAO56` from state $x = (R, R_{sl})$ with
hourly irrigation $I$, under the forecast of day $j$. Write $\Gamma(D)$ for the hourly drip
profile of a depth $D$ (`control.distribute_drip`: full hours at the nominal rate from the
start hour, then a partial hour).

For $j = 1 \dots H_k$, from $x_1 = (\hat R_k, \hat R_{sl,k})$:

$$
\begin{aligned}
TAW_j &= 1000\,(\theta_{FC} - \theta_{WP})\,Z_{r,j} &&\text{daily rooting depth, as } \texttt{pulse}\\
\underline R_j &= (1 - p_j)\,TAW_j &&\text{set-point, from the forecast ETc}\\
R^0_j &= [F_j(x_j, 0)]_R &&\text{end of day without irrigation}\\
\sigma_j &= \mathbb 1[R^0_j < \underline R_j] &&\texttt{"cierre"}\quad(\texttt{"apertura"}: \mathbb 1[R_j < \underline R_j])\\
D^p_j &= f_{rep}\,(TAW_j - R_j) &&\text{the } \texttt{pulse} \text{ dose}\\
\Delta L_j &= \max\big(0,\ L_j(D^p_j) - L_j(0)\big) &&\text{rainfall credit}\\
S_j &= \min\big(D^p_j,\ \underline R_j - R^0_j\big) &&\text{floor}\\
u_j &= \sigma_j \cdot \max\big\{0,\ \max(D^p_j - \Delta L_j,\ S_j)\big\}\\
x_{j+1} &= F_j\big(x_j, \Gamma(u_j)\big)
\end{aligned}
$$

$L_j(D)$ is the Raes drainage plus runoff that the model predicts from day $j$ to $H_k$. It
is taken on the trajectory that applies $\Gamma(D)$ on day $j$ and nothing on days
$j+1 \dots H_k$. $\Delta L_j$ is therefore the part of the `pulse` dose the model expects to
lose, given the forecast rain. The credit is computed only when $\sigma_j = 1$ and
$D^p_j > 0$.

A negative difference is clipped to zero and flagged (`dL_neg`). A negative value is
possible because irrigation wets the evaporative layer and raises evaporation, so a small
dose can end the day with slightly less reserve. `t2_ley` counts how often it happens on
its test grid.

**Applied action:** $\Gamma(u_1)$, exactly the hourly profile the internal model simulated.
The next day everything is recomputed from the new state and the new issue.

**Three readings of the same law**, for today ($j = 1$):

| situation | action |
|---|---|
| no crossing projected ($\sigma_1 = 0$) | nothing |
| crossing projected, no loss predicted ($\Delta L_1 = 0$) | the `pulse` dose, one day early |
| crossing projected, loss predicted | the `pulse` dose minus the predicted loss, but at least the dose that keeps today's projected end-of-day reserve at the set-point (within the drip system's daily capacity) |

## 4. What follows from the law

- **$u \le D^p$.** It never applies more than `pulse` would from the same state with the
  same set-point.
- **In a window without rain the credit is exactly zero.** With $f_{rep} \le 1$,
  irrigation does not lift the reserve above field capacity, and Raes drainage is zero
  below it (`Water_Reserve_FAO56.m`, drainage step). The controller is then `pulse` with a
  trigger one day ahead and a forecast set-point. The credit acts only when rain and
  irrigation cross field capacity inside the window. By this argument, with partial refill
  that takes heavy rain; with full refill, rain larger than about a day's ET is enough.
- **The credit never cuts below the dose that avoids the predicted loss.** This one is an
  argument, not a measurement. Let $G$ be the largest dose with $\Delta L(G) = 0$. By mass
  balance each extra millimetre beyond $G$ can be lost at most once, so
  $D^p - \Delta L(D^p) \ge G$. The argument assumes that more irrigation never ends the
  window with less water, which the code does not check (a small dose can raise
  evaporation, §3). It also ignores the reserve that root growth adds in proportion to the
  state (`delta_Zr_mode = "current"`), a second-order term. The tests check only the
  weaker bound $\Delta L \le D^p$ plus that root gain.
- **The floor keeps today's projected end-of-day reserve at the set-point, to first
  order, within the drip system's daily capacity.** Irrigating raises Ks and
  transpiration, so the projected closing can end slightly below; and
  `control.distribute_drip` truncates a dose that does not fit in the hours left in the day
  and drops a partial hour below 1e-4 mm (with lettuce the floor stays well within the
  64 mm a day of the reference system). `t2_ley` prints every decision of its grid in which
  the floor binds, with the day, the state and how far the projected closing ends below the
  set-point. For scale, one hour of the reference drip system applies 4 mm.
- **With `credito_lluvia = "ninguno"`, $u = \sigma D^p$.** Adding the `"apertura"` trigger
  and the oracle gives the law of `pulse` with the oracle's set-point, $(1 - p_k)\,TAW_k$ from
  the observed ETc of the day: fed with that set-point, `pulse` decides the same, bit for bit.
  This is the plumbing check (§7). It is not the `pulse` controller itself, whose set-point
  uses the ET of the previous day (§6).

## 5. Settings (`Cs.controlador`, block `forecast_rh` of `+cfg/config_controlador.m`)

| field | default | meaning |
|---|---|---|
| `reposicion_factor` | 1 | $f_{rep}$, in (0, 1]. Same field and same default as `pulse`, so that comparing controllers does not also compare refill factors |
| `horizonte_dias` | 3 | $H$, an integer from 1; with TIGGE, at most the archive's 10 daily blocks |
| `disparo` | `"cierre"` | `"cierre"`: projected end of day. `"apertura"`: state at the start of the day, as `pulse`; kept for verification |
| `credito_lluvia` | `"modelo"` | `"modelo"`: the credit above. `"ninguno"`: no credit |
| `fuente_prevision` | `"tigge"` | `"oraculo"`: observed season as forecast (experimental arm) |
| `miembro` | 0 | ensemble member (0 = control) |
| `raw_mode` | `"fao56_p"` | the only value accepted with this controller |
| `fichero_prevision` | `""` | entry point into the TIGGE archive; resolved from the site and sowing year when empty |

A `forecast_rh` run requires the 6 h temperature extremes (`tigge_extremes_<year>.csv`):
`sim.load_and_prepare_climate` refuses it without them, because the loader would fall back to
the instantaneous values, which inflate the minimum humidity and bias ET0 low. The extremes
exist for member 0 only, so `miembro` other than 0 is refused as well.

## 6. Simplifications, with the direction in which each one fails

"Safe" means the controller irrigates more than it would without the simplification;
"unsafe" means it irrigates less.

| simplification | direction |
|---|---|
| Rainfall flat over 24 h | Two effects, both argued, not measured. **Trigger: unsafe.** Concentrated rain would cross field capacity and drain sooner; flat rain is retained, so $R^0$ is higher and the trigger fires later. **Credit: safe.** Less drainage is predicted, so less is cut |
| ET0 flat over 24 h | Unsigned. It acts through the nonlinearities of Ks, Kr and drainage. With `p_mode = "hourly"` (the default) and flat forcing, the hourly p of the internal model does not reach its 0.1 floor at midday, as the plant's does |
| Deterministic forecast, one member, no lead-time discount | Unsafe. Rain forecast and not falling postpones the trigger and cuts the dose. 10 mm three days ahead count as much as 10 mm tomorrow |
| Floor computed with today's forecast rain | Unsafe. Rain forecast for today that does not fall leaves the day below the set-point by up to that amount. Declared, not corrected, by decision |
| Floor of first order | Unsafe. `t2_ley` prints the gap of every decision of its grid in which the floor binds (§4), to be read against the 4 mm of one hour of drip irrigation |
| Losses after the end of the window not counted | Safe. Rain on the last days drains mostly outside the window, so the credit is smaller |
| Counterfactual with no irrigation after day $j$ | Unsigned. The alternative, the plan's own doses, would be circular: tomorrow's dose depends on today's |
| Set-point from the forecast ETc | A forecast error moves the set-point as well as the projection. `pulse` computes its set-point with the ET of the previous day, the last one observed at decision time (`p_base` on day 1) |
| Under `hydrus_state` or `sensor_estimator` the internal model is not the plant | Raes drainage is zero below field capacity while the reference plant drains there: the credit is underestimated, safe. The internal model does not see the wet side of the Feddes curve |
| Evaporative-layer reserve not corrected under `sensor_estimator` | Unsigned. It enters the internal model through Kr |

**Cost per decision:** between $2H_k$ and $\sum_j [3 + 2(H_k - j)]$ one-day evaluations of the
internal model, 6 to 15 with $H = 3$. `plan.n_eval` records the count and
`plan.t_decision_s` the wall-clock time.

## 7. Verification

All in `test_controller_rh/` and `test_prevision/`. None needs HYDRUS.

| test | what it establishes | result |
|---|---|---|
| `t0_distribute_drip` | the drip distributor, `control.distribute_drip`, equals a frozen reference copy of the hourly distribution, on a grid of doses that includes the edges | 645 dose × start-hour pairs identical |
| `t2_ley` | §4 over the canonical season (oracle, 75 days × 12 states × 2 credits): $u \le D^p$; floor; `"ninguno"` = $\sigma D^p$; $0 \le \Delta L \le D^p$ plus root gain; zero credit in a dry window; credit and cut with 40 mm forecast for tomorrow; invalid settings rejected | 1800 decisions; prints the decisions in which the floor binds, with their gap, and the negative credits clipped |
| `t3_humo` | the loop runs with both triggers and both credits; day 1 applied; plan archived, NaN beyond a shortened window; `pulse` issues no plan | test mode, not reportable |
| `t4_sin_fuga` | the plan does not change when the observed climate of future days, or the season curves adjusted with it, are perturbed; it does change when the forecast is | TIGGE, day 20 |
| `t5_oraculo` | the oracle serves exactly what the plant sees: block 1 bit for bit, and the plant's Kcb, Kcmax and cover in every issue-day pair | 222 pairs |
| `t6_apertura_es_pulse` | `"apertura"` + `"ninguno"` + oracle: the set-point is $(1 - p_k)\,TAW_k$ of the observed day, and trigger, dose and hourly irrigation equal those of `pulse` fed with that set-point, bit for bit, also through the dispatcher (until 2026-10-28 it also required `pulse`'s own set-point, which now uses the ET of the previous day) | 3900 decisions |
| `test_prevision/t2_forecast_load` | the loader exports $u_2$ and $RH_{min}$ with the right shape and range | canonical season, block 1: $u_2$ 0.68–4.46 m/s, $RH_{min}$ 11.8–80.8 % |

## 8. Correspondence with the code

| symbol | code |
|---|---|
| $F_j$ | `fao.Water_Reserve_FAO56` (`local_dia`), silenced through `Cs.log.silencio` |
| $\Gamma$ | `control.distribute_drip` |
| $\underline R_j$, $R^0_j$, $\sigma_j$ | `plan.R_inf`, `plan.R0`, `plan.sigma` |
| $D^p_j$, $\Delta L_j$, $S_j$ | `plan.D_p`, `plan.dL`, `plan.S` |
| $u_j$, $R_{j+1}$ | `plan.mm`, `plan.R_fin` |
| $L_j$ | drainage + runoff (outputs 7 and 10 of the plant model), `local_dia` + `local_cola` |
| window, phenology, carried state | `day.ctx` from `sim.prepare_daily_forcing` |
| archive | `results.plan` (`sim.init_results`, `sim.run_controller`); `metricas{i}.plan` in `measure_control_effect.m` |
| forecast controllers, source | `control.usa_prevision`, `control.fuente_prevision` |

## 9. Forecast data: provenance and simplifications

### 9.1 Source and access

Source: `data/clima/<location>/tigge_ensemble_<year>.csv`, ECMWF ensemble forecasts from the
TIGGE archive, written by `utils.download_tigge` (which runs `+utils/tigge_download.py`), plus
the companion file `tigge_extremes_<year>.csv` with the 6-hourly temperature extremes (§9.4),
written by `+utils/download_tigge_extremes.py`.

The archive is served from the ECMWF Data Store (<https://ecds.ecmwf.int>) through the
CDS-API, which both downloaders use. An ECDS account, the accepted TIGGE licence and
`~/.cdsapirc` are required; see the header of each script. GRIB files already downloaded are
skipped, so an interrupted download resumes where it stopped. `perturbed_forecast` delivers
all the perturbed members, so a subset cannot be chosen with `--members`.

**One file per calendar year the season spans.** `cfg.config` resolves the sowing year's file
as the entry point; `clima.load_forecast_tigge` derives the rest from the same folder and
prefix and concatenates them. This matters as soon as a season crosses 31 December: lettuce
sown on `01-11-2022` runs 105 days, ends on 13 February 2023 and needs both files; the loader
names the missing one. The 6-hourly extremes must be present for **every** year of the
season or for none; a mixed source is an error, because it would bias ET0 low over part of
the season without a word.

| property | value |
|---|---|
| members | 51 (0 = control, 1-50 perturbed) |
| issues | daily, 00 UTC |
| lead times | 6 to 240 h, every 6 h |
| coverage available (Seville) | every issue from 2022-01-01 to 2024-12-31; all 51 members from 2022-01-01 to 2022-12-17, the control member only afterwards; 6 h extremes, for the control member, for every issue except 2022-06-15 to 2022-06-30 |
| variables | T, dew point, wind u/v, net solar and thermal radiation, pressure, precipitation |

The coverage in the table was measured on the yearly files with a check that is not part of
the published code.

### 9.2 The control member

By default the controller consumes **a single trajectory**: the control member
(`miembro = 0`), the run without perturbed initial conditions.

The reason for not using the ensemble mean is physical: **the ensemble mean is not a
meteorological scenario**.
Averaging 51 members turns "a 50 % chance of a 20 mm downpour" into "10 mm everywhere",
weather that never occurs; feeding that into a threshold rule is incoherent. The control
member is a physically consistent trajectory.

A deterministic controller **wastes** an ensemble: its value lies not in giving a better
point forecast but in the distribution. Exploiting it is outside the scope of this plug-in.

### 9.3 Lead times, daily blocks and time frame

**Block $j = 1$ is the issue day, 00 to 24 UTC**, not the following day. The forecast is
issued at 00 UTC, and `dia_futuro = ceil(lead_hours/24)` in `clima.load_forecast_tigge`
groups the 6, 12, 18 and 24 h lead times into $j = 1$; $j = 2$ is the next day, and so on.
The state the controller decides on is the reserve at the end of the previous day, so the
projected balance starts at midnight and the two frames match (§2).

**For rainfall the four 6-hourly blocks tile the day exactly.** In TIGGE, precipitation is an
*accumulated* field, and `deaccumulate_and_convert` in `+utils/tigge_download.py` takes the
first step as accumulated from step 0, so the 6 h field **is** the 00-06 UTC total. The
**instantaneous** fields --- temperature, dew point, wind, pressure --- are sampled at
06/12/18/24 UTC and never at 00. Their daily aggregation, and therefore the forecast ET0, is
built from four samples that skip the 00 UTC instant: a sampling detail of the daily value,
not a gap in coverage.

**No temporal leakage.** The decision of day $k$ reads only the issue with `as_of` = $k$: the
loader builds each row from that issue alone, and no interpolation between issues is
performed. `t4_sin_fuga` (§7) checks that the plan does not depend on the observed climate
of future days.

**Coverage, checked in advance.** `clima.load_forecast_tigge` verifies that an issue exists
for **every** day of the season and aborts before simulating if any is missing.
`sim.load_and_prepare_climate` also rejects a window longer than the archive and a block
without data inside the window. A run of several minutes should not die on day 60 for a gap
in the data, and an incomplete series should not pass in silence.

**Time zone.** The TIGGE files and the weather record are both in UTC.

### 9.4 Forecast ET0

TIGGE **does not include ET0**: it has to be derived from the raw variables.
`fao.et0_penman_monteith` applies **Eq. 6 of FAO-56** (daily Penman-Monteith) with the
intermediates of Eqs. 8, 11, 12 and 13 inside the function, plus Eqs. 14 (`ea` from the dew
point) and 47 (wind at 2 m) in the loader, and `G = 0` by Eq. 42.

**Daily step, not sub-daily.** FAO-56 defines the daily equation (Eq. 6) and an **hourly or
shorter** form (Eq. 53). There is no 6-hourly form. Applying the hourly one to 6 h blocks
that mix day and night breaks the treatment of the soil heat flux and of night-time
radiation. The 6-hourly fields are therefore aggregated to daily values and Eq. 6 is
applied, which FAO-56 states to be equivalent to the sum of the hourly ones under most
conditions.

**A single radiation route.** `Rn = ssr + str` is used directly, the net radiation the model
delivers. This is what Eq. 6 asks for, and it avoids two problems: the albedo of 0.23
implicit in solving `Rs = ssr/(1−0.23)`, which no local datum supports, and the calculation
of `Rso`, which needs the elevation --- absent from the header of the TIGGE CSV
(`elevation, NaN`). Limitation to declare: this is the net radiation of the model surface,
not that of the reference grass that defines ET0.

**Wind.** The 6-hourly **speeds** are averaged, `√(u²+v²)` in each interval and then the
mean, rather than the components: averaging components with changing directions
underestimates the speed. The conversion to 2 m is Eq. 47.

**Daily extremes: from the mx2t6/mn2t6 fields, not from the instantaneous values.** FAO-56
requires `es = [e°(Tmax) + e°(Tmin)]/2` with the **extremes of the day**, and warns that using
the mean underestimates the saturation vapour pressure. The four 6-hourly instantaneous
values do not capture the thermal peak of the early afternoon. The bias runs in the
**unsafe** direction --- less projected demand, less irrigation --- so it is corrected at
source rather than declared: TIGGE serves `mx2t6` and `mn2t6`, the maximum and minimum of
each 6 h window, and their maximum and minimum over the four intervals of the day are the
daily extremes of the model. They are downloaded with `+utils/download_tigge_extremes.py`
into the companion file `tigge_extremes_<year>.csv`. **It introduces no fitted parameter**,
unlike a correction calibrated against the weather record.

If the companion file is absent, the loader falls back to the instantaneous values and
records this in `F.fuente_extremas`. `forecast_rh` refuses such an archive
(`sim.load_and_prepare_climate`), and `test_prevision/t2_forecast_load.m` requires
`tigge_6h`, so that losing the file does not silently reintroduce the bias.

**Verification.**

1. **Example 18 of FAO-56**, which tabulates every intermediate and the result (ETo = 3.9
   mm/day): `test_prevision/t1_et0.m`. It anchors the implementation to the primary source,
   not to another provider.
2. **The control member at short lead time against the weather record**, over the canonical
   season: `test_prevision/t2_forecast_load.m`. This is the only test of the complete TIGGE
   chain, including its own conversions (dew point → `ea`, `ssr+str` → `Rn`, `u/v` → wind).
   What is sought is systematic bias, not random error.

Differences against the ET0 of the weather record that do **not** indicate an error: the
daily formulation against the sum of hourly ones, the treatment of the soil heat flux, the
route used to obtain `ea` (dew point against relative humidity) and the provider's radiation
method.
