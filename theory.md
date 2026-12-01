# Physical and Mathematical Basis of the Closed-Loop Irrigation Platform

This document sets out the equations and modelling decisions that underpin the simulator. The operating manual is in [user_guide.md](user_guide.md); what is documented here is the physical meaning of the calculations.

## Contents

1. [Overview](#1-overview)
2. [Dual Crop Coefficient FAO-56 Model](#2-dual-crop-coefficient-fao-56-model)
3. [Reformulation as a Water Reserve](#3-reformulation-as-a-water-reserve)
4. [Hourly Time Step](#4-hourly-time-step)
5. [Root Growth and Root Distribution](#5-root-growth-and-root-distribution)
6. [Surface Evaporative Layer](#6-surface-evaporative-layer)
7. [Raes Deep Drainage](#7-raes-deep-drainage)
8. [Coupling to HYDRUS-1D](#8-coupling-to-hydrus-1d)
9. [Feedback into the Plant Model](#9-feedback-into-the-plant-model)
10. [Spin-Up](#10-spin-up)
11. [Units and Conventions](#11-units-and-conventions)
12. [Limitations](#12-limitations)
13. [References](#13-references)

---

## 1. Overview

The simulator combines three levels:

- **HYDRUS-1D**: the physically based reference model, built on the Richards equation.
- **Hourly FAO-56**: a reduced-order model of water reserve and evapotranspiration, adapted from a daily to an hourly time step.
- **Controller**: the irrigation decision rule, which acts on its controlled variable: the available reserve in the reference configuration, or the water content or pressure head at a virtual probe.

HYDRUS is read as the reference plant and FAO-56 as the plant model. The separation makes it possible to analyse the error of the reduced-order model and to assess controllers without confusing the physical dynamics of the soil with the control logic.

---

## 2. Dual Crop Coefficient FAO-56 Model

FAO-56 splits crop evapotranspiration into basal transpiration and soil evaporation:

$$
ET_c = (K_{cb} + K_e) ET_0
$$

where:

- $K_{cb}$ is the basal crop coefficient.
- $K_e$ is the soil evaporation coefficient.
- $ET_0$ is the reference evapotranspiration.

Under water stress:

$$
ET_{c,act} = (K_s K_{cb} + K_e) ET_0
$$

The simulator computes daily curves of $K_{cb}$, $K_{c,max}$, crop height, effective cover fraction $f_c$ and rooting depth $Z_r$. The tabulated parameters are held in `Cf.crop`, set from `+cfg/config_crop.m`, and the curves are built in `+fao/`.

The basal coefficient is adjusted for climate in the FAO-56 form:

$$
K_{cb,adj} = K_{cb,tab} + [0.04(u_2 - 2) - 0.004(RH_{min} - 45)] \left(\frac{h}{3}\right)^{0.3}
$$

The adjustment is applied to $K_{cb,mid}$ and $K_{cb,end}$ only, each only when its tabulated value is at least 0.45, never to $K_{cb,ini}$. It is an empirical regression, so its arguments are first clipped to the ranges FAO-56 gives for it: $1 \le u_2 \le 6$ m/s, $20 \le RH_{min} \le 80$ % and $0.1 \le h \le 10$ m. FAO-56 asks for these limits to be checked; clipping is this implementation's way of doing so, and the number of clipped days is written to the run log. The implementation is `fao.kcb_climate_adjust`.

The upper limit, with the same clipped adjustment:

$$
K_{c,max} = \max(1.2 + adj,\; K_{cb} + 0.05)
$$

The effective cover fraction:

$$
f_c = \left(\frac{K_{cb} - K_{cb,min}}{K_{c,max} - K_{cb,min}}\right)^{1 + 0.5h}
$$

---

## 3. Reformulation as a Water Reserve

FAO-56 uses the depletion $D_r$ below field capacity:

$$
D_r = 1000(\theta_{FC} - \bar{\theta})Z_r
$$

The total available water is:

$$
TAW = 1000(\theta_{FC} - \theta_{WP})Z_r
$$

The simulator works instead with the **water reserve**:

$$
\boxed{R = 1000(\bar{\theta} - \theta_{WP})Z_r = TAW - D_r}
$$

This variable is more direct for control: it grows when more water is available and falls with transpiration, evaporation and drainage.

The reserve at field capacity:

$$
R_{FC} = TAW
$$

The maximum reserve, at saturation:

$$
R_{max} = 1000(\theta_s - \theta_{WP})Z_r
$$

The stress onset threshold follows from the readily available water:

$$
RAW = p \cdot TAW
$$

Since stress begins when $D_r > RAW$, in the reserve domain:

$$
\boxed{R_{RAW} = TAW - RAW = (1-p)TAW}
$$

The stress coefficient is then:

$$
K_s =
\begin{cases}
1, & R \ge R_{RAW} \\
\dfrac{R}{R_{RAW}}, & R < R_{RAW}
\end{cases}
$$

---

## 4. Hourly Time Step

Although the phenological stages are daily, the balance runs with 24 hourly steps per day.

With native hourly series:

$$
ET_{0,day} = \sum_{h=1}^{24} ET_{0,h}
$$

The simulator distributes the potential transpiration and evaporation according to the available hourly ET0:

$$
T_{pot,h} = K_{cb} ET_{0,h}
$$

$$
E_{pot,h} = K_{e,pot} ET_{0,h}
$$

The parameter $p$ may vary according to `Cf.p_mode`:

- `"daily"`: a single $p_k$ computed from the daily $ET_{c,pot}$.
- `"hourly"`: $p_h$ adjusted hour by hour, projecting the hourly demand to its daily equivalent.

Hourly form:

$$
p_h = p_{base} + 0.04[5 - 24(T_{pot,h}+E_{pot,h})]
$$

bounded by:

$$
0.1 \le p_h \le 0.8
$$

---

## 5. Root Growth and Root Distribution

Rooting depth follows from `Cf.crop.Zr_min_m`, `Cf.crop.Zr_max_m` and the stages in `Cf.crop.stage`:

$$
Z_r(d) =
\begin{cases}
Z_{r,min}, & d \le L_{ini} \\
Z_{r,min} + (Z_{r,max}-Z_{r,min})\dfrac{d-L_{ini}}{L_{dev}}, & L_{ini}<d\le L_{ini}+L_{dev} \\
Z_{r,max}, & d > L_{ini}+L_{dev}
\end{cases}
$$

Within a day it is interpolated smoothly between $Z_r(k)$ and $Z_r(k+1)$:

$$
Z_{r,h} = Z_r(k) + \frac{h}{24}[Z_r(k+1)-Z_r(k)]
$$

The spatial distribution of uptake, $b(z)$, is computed by `hydrus.root_beta` from `Ch.rootdist_in` and written every day into the **Beta column of `PROFILE.DAT`**, which is where HYDRUS-1D reads the root water uptake distribution when its own root growth model is off (manual 4.17; with root growth on, it applies its own distribution, Eq. 2.17). The same function writes `ROOTDIST.IN`, which is kept as a readable copy but is not an input HYDRUS-1D reads. HYDRUS's own root growth model is switched off (`lRoot = false`): the simulator already sets $Z_r(t)$ and rewrites $b(z)$ each day, and all nodes with $b > 0$ form the root zone the solver sees. `analyze_root_uptake.m` checks on any archived run that the uptake band follows $Z_r$. Implemented models, all normalised so that $b$ integrates to 1 over $[0, Z_r]$:

| Model | Interpretation |
|---|---|
| `"linear"` | Maximum uptake near the surface, decreasing linearly. |
| `"uniform"` | Uniform uptake throughout the root zone. |
| `"hoffman_vg"` | Square-root profile, $b = \frac{3}{2Z_r}\sqrt{1 - z/Z_r}$; density falls slowly near the surface and steeply towards $Z_r$, and the upper half of the root zone holds 65 % of it (75 % for the linear model). The identifier is a label, not an attribution: the uptake functions of Hoffman and van Genuchten (1983, Table 2) are exponential, trapezoidal and 40-30-20-10, none of them this form. |
| `"vrugt"` | Exponential distribution governed by `z_star_frac`. |

---

## 6. Surface Evaporative Layer

The evaporative layer has thickness `Cf.Ze_m`. Its reserve is defined by analogy with the root zone:

$$
R_{sl} = 1000(\bar{\theta}_{sl} - 0.5\,\theta_{WP})Z_e
$$

The factor $0.5\,\theta_{WP}$ is the air-dry condition FAO-56 assumes for a bare soil surface: the evaporative layer dries below the wilting point, which the root zone does not. The same factor sets its two thresholds, $\mathrm{TEW} = 1000(\theta_{FC} - 0.5\,\theta_{WP})Z_e$ and $R_{sl,max} = 1000(\theta_s - 0.5\,\theta_{WP})Z_e$.

The evaporation reduction coefficient $K_r$ depends on the state of this layer and on the parameters `REW_mm` and `TEW_mm`. TEW is the expression above (FAO-56 Eq. 73). REW follows `Cf.rew_method`: by default AquaCrop 7.1 Eq. 3.9b, $\mathrm{REW} = 1000(\theta_{FC} - 0.5\,\theta_{WP})Z_{e,surf}$ with $Z_{e,surf}$ = 0.04 m, the same two water contents as TEW over the thinner layer in direct contact with the air; `"table"` uses a blend of the boxes of FAO-56 Table 19.

The fraction wetted by irrigation is set through `Cf.fw_irrig` and combined with the effective cover to obtain the surface that is both exposed and wetted:

$$
f_{ew} = \min(1-f_c,\; f_w)
$$

With drip emitters under the canopy (`Cs.riego.bajo_follaje = true`, the default), the wetted soil is shaded and receives less energy, so $f_w$ is first multiplied by $[1 - \tfrac{2}{3} f_c]$, the general procedure FAO-56 proposes for drip irrigation and applies in its Example 34.

---

## 7. Raes Deep Drainage

Drainage is modelled with an exponential law of the Raes/AquaCrop type: water in excess of field capacity drains at a rate governed by `Cf.tau`, never instantaneously. Whenever $R > \mathrm{TAW}$,

$$
DP_h = \frac{\tau}{24}\,(R_{max} - \mathrm{TAW})\;
       \frac{e^{(R - \mathrm{TAW})/(1000\,Z_r)} - 1}
             {e^{(R_{max} - \mathrm{TAW})/(1000\,Z_r)} - 1},
\qquad DP_h \le R - \mathrm{TAW}
$$

and $DP_h = 0$ otherwise. The ratio of exponentials normalises the current excess against the largest excess the profile can hold, so the drainage rate grows with the degree of saturation and vanishes at field capacity; the factor $\tau/24$ converts the daily characteristic to the hourly step. The surface evaporative layer drains by the same expression, with $(R_{sl},\ \mathrm{TEW},\ R_{sl,max},\ Z_e)$ in place of $(R,\ \mathrm{TAW},\ R_{max},\ Z_r)$.

**The drainage characteristic $\tau$** is, in AquaCrop, the dimensionless fraction of the drainable water (between saturation and field capacity) that a saturated layer loses in one day of free drainage; it ranges from 0 (impermeable) to 1 (complete drainage in a day) and is a property of the soil. By default (`Cf.tau_mode = "ksat"`) it is derived from the saturated hydraulic conductivity of the soil the plant model sees, with the relation AquaCrop uses (reference manual 7.1, Chapter 3, Eq. 3.7b):

$$
\tau = 0.0866\,K_{sat}^{0.35}, \qquad 0 \le \tau \le 1, \qquad K_{sat}\ \text{in mm/day}
$$

For the reference soil (`sandy_clay_loam`, $K_{sat}$ = 31.44 cm/day) this gives $\tau = 0.648$. It is one value for the whole profile and for both the root zone and the evaporative layer, an effective parameter of a lumped model; `Cf.tau_mode = "manual"` fixes it to `Cf.tau`, which is how a value calibrated for a particular soil is used.

### 7.1 Drainage measured on the reference plant

The above is the drainage **of the FAO model**. On the HYDRUS side it is not modelled but **measured** on the Richards solution, by integrating the Darcy flux crossing a horizontal surface. For the base of the root zone, whose depth $Z_r(t)$ grows through the day:

$$
DP_{rz} = -\int_{t_k}^{t_k+1} q\bigl(z = -Z_r(t),\, t\bigr)\, dt
$$

with $q$ the nodal flux HYDRUS writes to `Nod_Inf.out` (column *Flux*, in cm/day, negative downwards). The sign is reversed so that $DP_{rz} > 0$ means water **leaving** the root zone; a negative value is net capillary rise into it. The integral is evaluated by the trapezoidal rule over the hourly records, and $q$ is interpolated linearly between nodes to the rooting depth of each instant. The implementation is `+hydrus/calc_rootzone_drainage.m`.

**Why at the base of the root zone and not at the base of the column.** The water a controller can waste is the water that crosses the lower boundary of the zone explored by the roots: beyond it, the crop can no longer recover it. The flux through the lower boundary of the domain (2 m, free drainage) reported by `BALANCE.OUT` and `T_Level.out` measures something else --- the emptying of the deep profile, governed by the initial state and by the unit gradient at the bottom --- and reaches that depth late, if at all.

How much that bottom flux says about the controller **depends on the regime, and has to be measured in each scenario rather than assumed**. When the wetting front does not reach the bottom of the column, the bottom flux carries little information about the controller; when it does, it responds with a delay, mixing the controller's effect with the draining of the profile. This is why the flux below the roots is the one used to judge controllers.

**Two limitations of the measurement, to be declared whenever the number is quoted.** First, the **quadrature**: the integral is evaluated over 25 hourly snapshots, whereas the internal cumulative values of HYDRUS are exact at every internal time step; under drip pulses of one or two hours there are sub-hourly transients that the trapezoidal rule may bias. It serves to compare configurations under the same discretisation, not as an absolute reference value. Second, the **moving boundary**: the expression integrates the flux through the instantaneous base of the root zone, without the Leibniz term $(dZ_r/dt)\,\theta(-Z_r)$ associated with the advance of that boundary. Water crossing $-Z_r(t)$ today may lie inside the root zone tomorrow as the roots grow, so the value **overestimates** the water definitively lost; the bias is small under slow root growth, but it is not zero.

---

## 8. Coupling to HYDRUS-1D

HYDRUS requires files in its own units:

- Length: cm.
- Time: days.

MATLAB works mainly in mm, m and hours for the FAO balance. The conversions are handled in the `+hydrus/` interface.

Each day:

1. MATLAB prepares `ATMOSPH.IN`, `PROFILE.DAT` (initial profile and the day's root distribution) and `ROOTDIST.IN`. `SELECTOR.IN` is not among them: it is written once, when the environment is set up, because the solver and soil settings do not change within a season.
2. HYDRUS runs one day of simulation.
3. MATLAB reads the final profiles from `Nod_Inf.out` and the auxiliary outputs.
4. The final profile becomes the initial condition of the following day.

The upper boundary condition combines precipitation and irrigation, and prescribes potential evaporation and transpiration as hourly fluxes. The conversion from mm/h to cm/d uses:

$$
q[cm/d] = q[mm/h]\frac{1 cm}{10 mm}\frac{24 h}{1 d} = 2.4q[mm/h]
$$

---

## 9. Feedback into the Plant Model

The source of the correction is set by `Cs.feedback_mode`:

| Mode | Mathematical effect |
|---|---|
| `"open_loop"` | The plant-model state evolves solely through its own balance. |
| `"hydrus_state"` | At the end of the day, `W_Res_prev` and `W_Res_SL_prev` are replaced by reserves integrated from the HYDRUS profile. |
| `"sensor_estimator"` | At the end of the day, `W_Res_prev` is replaced by the reserve reconstructed from a point sensor reading. |

In `open_loop`, FAO-56 runs as a free-running model:

$$
R_{pred,k+1} = f(R_{pred,k}, ET_0, I, P, Z_r, soil_{FAO})
$$

In `hydrus_state`, at the close of the day:

$$
R_{pred,k+1}^{corr} = R_{HYDRUS,k+1}
$$

This does not change the physics of HYDRUS. It changes the initial condition of the plant model for the following day, and therefore limits the accumulation of the reduced-order model's error.

`sensor_estimator` corrects **only** the root-zone reserve: the reserve of the surface evaporative layer, $R_{sl}$, keeps the plant model's own value, because a single probe below the surface layer carries no information about it. It is a declared limitation of the reconstruction, not a correction left out by mistake.

In `sensor_estimator`, at the close of the day:

$$
R_{est,k+1} = 1000 \, Z_{r,k} \, (a \, \theta^{s}_{k} + b - \theta_{WP})
$$

where $\theta^{s}_{k}$ is the last hourly reading of the dedicated virtual sensor and $(a, b)$ are the coefficients of the representativeness transfer function, which converts a **point** water content into the **root-zone mean**. The second half of the expression is the same reserve reformulation of Section 3, applied to that reconstructed mean.

The three modes rank the information available for control: no measurement (`open_loop`), one point measurement (`sensor_estimator`), the complete state (`hydrus_state`). The last is not realisable in the field; it serves as a bound.

**Calibration of $(a, b)$.** Offline unweighted least squares on a season other than the one used for evaluation, taking as reference the root-zone mean integrated from the HYDRUS profile:

$$
(a, b) = \arg\min \sum_k \left( \bar{\theta}^{H}_{k} - (a \, \theta^{s}_{k} + b) \right)^2
$$

This is a **representativeness** transfer function, not a metrological calibration: sensor and reference share the same Richards physics, with no independent instrument in between. $\bar{\theta}^{H}$ is the reference under a common datum, not field truth. The residual is autocorrelated, because the relation between a point reading and the profile mean depends on the phase of the drying cycle, and a static affine mapping cannot reproduce that dependence.

The coefficients are fitted on end-of-day pairs (with the end-of-day $Z_r$), because the controller decides once a day on the end-of-day reserve.

OLS with an intercept forces a zero mean residual over its own fitting set, so the fit is **unbiased by construction only on the pairs it was fitted on**: at the end of the day, the instant the controller reads. Between closes the observer applies the same coefficients hour by hour, outside the pairs they were fitted on. For control, bias matters more than scatter: a systematic bias shifts the effective triggering threshold of the controller, whereas random error averages out across days.

The evaluation (`evaluate_sensor_estimator.m`) always reports not calibrating ($a=1$, $b=0$) beside the fit. The remaining error depends on the state of the profile and lies beyond the reach of a static affine mapping.

> **Statistical note.** The 24 hourly pairs of each day are strongly autocorrelated and the effective sample size is far smaller than the nominal one. The OLS estimator remains unbiased and the $R^2$ is interpretable as the fraction of variance explained, but no confidence intervals or significance tests should be derived from that $N$. The same applies, to a lesser degree, to the daily pairs: irrigation cycles last several days.

### Mapping dependent on rooting depth

The sensor sits at a **fixed** depth while the root zone **grows** through the cycle. Early on the sensor covers almost the whole root zone and by the end only its upper part, so a mapping with constant coefficients averages two geometrically different situations and its error grows with $Z_r$. The `affine_zr_slope` variant (M5) makes the slope depend on rooting depth:

$$
\bar{\theta} = (a + c\,Z_r)\,\theta^{s} + b
$$

It remains **linear in the parameters**, so it is fitted by the same unweighted least squares, with regressors $[\theta^{s},\,1,\,Z_r\theta^{s}]$. With $c=0$ it reduces exactly to the affine mapping. Over a season $Z_r$ grows almost linearly with time, so the term in $Z_r$ also absorbs the drift of the season.

Which of the two mappings is preferable **depends on the water regime**, and it is an empirical question: under frequent irrigation, the many wetting and drying cycles may provide enough signal to identify $c$; in a rainfall-dominated regime, with few irrigation events and a profile that stays wet and uniform, that signal is scarce and the additional coefficient can fit noise. It is a bias-variance trade-off, and this is why the comparison is always made against the uncalibrated reconstruction and on a held-out season.

$R_{est}$ is not clipped to $[0, TAW]$, as in `hydrus_state`: it is a reconstructed state, not a water content.

**Plausibility of the reading.** Before it is used, the end-of-day reading passes three checks (`sim.plausible_sensor`): it must lie within the physical range of the soil, it must not repeat the same value for several days, and the hourly series must not jump by more than a declared amount between two consecutive hours. A reading that fails is rejected, not clipped, and that day the plant model propagates in open loop. The thresholds are declared, not calibrated against a physical probe; the reason for each rejection is archived in `results.FAO56.sensor_rechazo`.

`simulation_mode` is an input alias of `feedback_mode`:

- `simulation_mode="open_loop"` -> `feedback_mode="open_loop"`.
- `simulation_mode="close_loop"` -> `feedback_mode="hydrus_state"`.
- `simulation_mode="sensor_model"` -> `feedback_mode="sensor_estimator"`.

---

## 10. Spin-Up

The spin-up phase hands the main cycle a profile that has already been through the forcing of day 1, instead of the uniform profile of the configuration, which starts at field capacity (`user_guide.md`, Section 4.4). What it changes on the reference season is measured by running the same case with and without spin-up (`materials/run_section5.m`), and reported by `materials/spinup_evidence.m`.

With `Cs.spinup.enabled=true`, HYDRUS runs for several days before the main cycle, using the forcing of day 1 and no irrigation. The final profile is then used as the actual initial condition.

Options:

| Field | Effect |
|---|---|
| `Cs.spinup.days` | Number of warm-up days. |
| `Cs.spinup.sync_fao` | If `true`, recomputes the FAO reserve from the HYDRUS profile after the spin-up. |

---

## 11. Units and Conventions

| Quantity | MATLAB/FAO | HYDRUS |
|---|---|---|
| Rooting depth | m or cm depending on context | cm |
| Water depth | mm | cm/d for fluxes |
| Time | hours/days | days |
| Volumetric water content | m3/m3 | m3/m3 |

Conventions:

- `z=0` at the surface.
- Depth negative downwards.
- A day contains 24 hours.
- `results.FAO56.R_mm` has dimensions `[n_days x 24]`.
- `results.FAO56.R_daily(k)` is the final value of day `k`.

---

## 12. Limitations

- The soft-sensor reconstruction uses **a single** sensor and a static affine mapping, with no measurement noise: it isolates the representativeness error (point reading against profile mean), not the instrumental error. Its residual is autocorrelated and the coefficients depend on crop, soil and sensor depth.
- Because the domain is 1D and homogeneous, the **lateral** representativeness of a sensor with respect to the drip bulb lies outside the scope.
- The comparison between plant model and reference plant depends on the consistency of soil parameters, Feddes parameters, initial conditions and spin-up.
- HYDRUS may fail to converge in extreme scenarios. A time step flagged `F` in `Run_Inf.out` does not stop the run: `hydrus.run_hydrus` raises the warning `hydrus:noConvergence` and writes it to the execution log.
- The hourly balance of the plant model clips the reserve to $[0, R_{max}]$ after the outflows are subtracted. When the outflows of an hour exceed the available water, the clip adds water that is not booked as an input. The surface layer is clipped too, after its inputs (the overflow is removed without being booked) and after its outflows. The daily balance residual, archived in `results.FAO56.residuo_mm`, is where such an excess would show.
- With `p_mode = "hourly"` the plant model evaluates stress with an hourly depletion fraction, while the `pulse` set-point uses the daily one, so the controller can let the model's state enter its own stress zone.
- The `pulse` set-point of day $k$ uses the daily depletion fraction of day $k-1$ ($p_{base}$ on day 1), because the controller decides at the start of the day, before that day's evapotranspiration is known. The plant model evaluates the day with its own $p$, so even with `p_mode = "daily"` the set-point is not the model's stress onset of that day when the demand changes from one day to the next.
- $\tau$ is a single effective value for the whole profile and for both layers of the plant model.

---

## 13. References

- Allen, R. G., Pereira, L. S., Raes, D., & Smith, M. (1998). *Crop evapotranspiration: Guidelines for computing crop water requirements*. FAO Irrigation and Drainage Paper 56.
- Raes, D., Steduto, P., Hsiao, T. C., & Fereres, E. (2012). *AquaCrop Version 4.0 Reference Manual*. FAO.
- Raes, D., Steduto, P., Hsiao, T. C., & Fereres, E. (2023). *AquaCrop Reference Manual, Version 7.1*. FAO.
- Šimůnek, J., Šejna, M., Saito, H., Sakai, M., & van Genuchten, M. Th. (2013). *The HYDRUS-1D Software Package for Simulating the One-Dimensional Movement of Water, Heat, and Multiple Solutes in Variably-Saturated Media, Version 4.17*.
- Carsel, R. F., & Parrish, R. S. (1988). Developing joint probability distributions of soil water retention characteristics. *Water Resources Research*, 24(5), 755-769.
- Twarakavi, N. K. C., Sakai, M., & Simunek, J. (2009). An objective analysis of the dynamic nature of field capacity. *Water Resources Research*, 45, W10410.
