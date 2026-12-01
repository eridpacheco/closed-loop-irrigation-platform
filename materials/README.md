# Materials of the paper

Scripts that make the simulations of Sections 5 and 6 of the paper and regenerate, from the
archived runs, every figure and checked number of those sections.

Two scripts simulate:

- `run_section5.m` runs `main.m` as it stands three times in one MATLAB process (the reference run
  and two re-executions), compares the re-executions with the first, and runs the same case once
  more without warm-up. It refuses a tree with uncommitted changes to tracked files and leaves
  `results/section5_<id>/` with `manifest.mat` (the commit and the run folders),
  `reproducibility_check.txt` and the log of the process.
- `run_arm.m` runs one of A0-A5 through the route of `main.m` and appends its identifier to
  `results/section6_runs.txt`. Each arm is written in full in the script.

Every other script only reads, and takes its inputs from `section5_sources.m`, which reads the
manifest of `run_section5.m` and the last run of each arm in `results/section6_runs.txt`. No run
identifier, folder or commit is typed by hand in any script. Outputs go to
`results/materials_<id>/`.

```
matlab -sd <root> -batch "addpath('<root>'); addpath('<root>/materials'); run_section5"
matlab -sd <root> -batch "addpath('<root>'); addpath('<root>/materials'); arm = 0; run_arm"   % arm = 0..5, one process each
matlab -sd <root> -batch "run('materials/run_all.m')"                                         % most recent section5_<id>
matlab -sd <root> -batch "s5_id = 'section5_<id>'; run('materials/run_all.m')"                % a given one
```

`run_section5.m` with `smoke = true` set in the workspace makes a 3-day trial on synthetic
weather in `results/section5smoke_<id>/`, to check that the scripts run; `run_all.m` reads it with
`s5_id` set to that folder and `humo = true`, and nothing it writes is reportable.

| script | writes | what |
|---|---|---|
| `run_section5.m` | `results/section5_<id>/`, four run folders | the runs of Section 5 |
| `run_arm.m` | `results/section6_runs.txt`, one run folder per arm | A0-A4 in the season of 01-04-2022: `pulse` in open loop, `forecast_rh` in open loop, `pulse` with the sensor and M1 (`affine`), with the sensor and M2 (`affine_zr_slope`), and with the full state. A5: `pulse` in open loop in the season of 01-11-2023 |
| `run_all.m` | | runs every script below, in order |
| `verification_s5.m` | `verification_s5.txt`, `readers_log.txt` | the verification table of the reference run and its reproducibility |
| `fig_fidelity.m` | `fig_fidelity.pdf/.png`, `fidelity_stats.txt` | plant-model fidelity on the reference run, end-of-day and at the hourly print times |
| `fidelity_balance.m` | `fidelity_balance.txt` | seasonal terms of the root-zone balance in each account (plant model, reference plant) on the reference run |
| `dump_config.m` | `config_dump.txt` | configuration of the reference run, as archived |
| `season_dump.m` | `season_dump.txt` | per sowing date: crop calendar, hCritA and the mean humidity and temperature it comes from, and the observer coefficients the library selects; calendar and hCritA checked across every run of Sections 5 and 6 |
| `check_mesh.m` | `mesh_check.txt` | mesh of the reference run, zone by zone |
| `check_final.m` | `check_final_output.txt` | per run of Sections 5 and 6: balance residual, probe readings rejected, split closure, commit |
| `hydrus_version.m` | `hydrus_version.txt` | the version banner of the HYDRUS-1D computational module in every day of every run of Sections 5 and 6 |
| `atmosph_forcing.m` | `atmosph_forcing.txt` | a solver time level on every `ATMOSPH.IN` record, with the forcing held constant within each hour |
| `spinup_evidence.m` | `spinup_evidence.txt` | days 1-5 with and without the warm-up |
| `above_fc.m` | `above_fc.txt` | how far the reference plant's reserve rises above field capacity on the reference run |
| `check_arms.m` | `section6_runs.txt`, `section6_table.txt` | the last run of each arm against the first one in `results/section6_runs.txt` (the run archived for the article): every numeric field of `results_complete.mat` and of the control metrics at zero tolerance; then the side-by-side table of `utils.tabulate_runs` |
| `fig_compare.m` | `fig_compare.pdf/.png` | A0-A4 side by side, from the daily series archived with each run; nothing simulated |

The reading scripts never change a run: correcting one changes how a figure is drawn or a number
is extracted.

## Where each figure and table of the paper comes from

Files without a folder are in `results/materials_<id>/`, and `section5_<id>/` is the folder that
`run_section5.m` writes. How every quantity is computed is in `user_guide.md`, Section 6.4.

| element of the paper | numbers from | written by |
|---|---|---|
| verification table | `verification_s5.txt` (sections B-H), `section5_<id>/reproducibility_check.txt`, `hydrus_version.txt`, `atmosph_forcing.txt`, `mesh_check.txt`, `spinup_evidence.txt`, `check_final_output.txt` | `verification_s5.m`, `run_section5.m`, `hydrus_version.m`, `atmosph_forcing.m`, `check_mesh.m`, `spinup_evidence.m`, `check_final.m` |
| warm-up paragraph of the Supplementary Material | `spinup_evidence.txt` | `spinup_evidence.m` |
| reference plant above field capacity | `above_fc.txt` | `above_fc.m` |
| observer coefficients | `+cfg/sensor_estimator_coeffs.m` at the commit of the runs, and `season_dump.txt` | `calibrate_sensor_estimator.m` |
| case parameters, hydraulic thresholds, mesh and solver | `config_dump.txt`, `mesh_check.txt` (TAW at the maximum rooting depth is 1000 (theta_FC - theta_WP) Zr_max) | `dump_config.m`, `check_mesh.m` |
| hCritA, crop calendar and observer coefficients of each season | `season_dump.txt` | `season_dump.m` |
| figures and table of metrics of Section 6 | `results/<run>/plots/` and `metrics.txt` of each arm, `section6_table.txt`, `fig_compare.pdf` | `run_arm.m`, `check_arms.m`, `fig_compare.m` |
| machine and MATLAB release (Section 5) | `machine.txt`, captured by hand; the file says how and on which date | |

## The runs of Section 6

Section 6 shows the outputs of a run: the figures and `metrics.txt` that `main.m` leaves.
`run_arm.m` makes each of A0-A5 through the route of `main.m`, one per MATLAB process, and appends
each identifier to `results/section6_runs.txt`; `check_arms.m` then compares the last run of each
arm with the archived one.

The figures of the section are the files in `results/<run>/plots/` of those runs, except
`fig_compare`, which `fig_compare.m` draws from the daily series archived with A0-A4. The table of
metrics comes from their `metrics.txt`. The runs are from `f82a493` (tag `v1.0.0`), made on
01-12-2026 and listed in `results/section6_runs.txt` after the runs of 01-11-2026 (`793dadd`)
that `check_arms.m` compares them with. The figures copied to the article are the ones written at
the close of the run of A0, and `fig_compare.pdf` of `results/materials_<id>/`; none was redrawn.
A figure can be redrawn from an archived run, with nothing simulated (`user_guide.md`
section 9.3).

The vector export of MATLAB R2025b places each letter on a grid and sometimes leaves a gap
inside a word of a title ("w ater"); the gap changes from one drawing to the next with the same
code and data. Every figure used in the article is checked letter by letter in the PDF before it
is copied. On 01-12-2026 no part of the six that the article prints has a gap inside a word, and
no two letters are more than 0.38 to 0.75 pt apart, depending on the figure.
`theta_h_evolution_hourly` has one in the title of its upper panel ("Volumetric w ater
content"), which the article crops off and does not print.

The article prints `virtual_sensors_evolution` above the lower panel of `theta_h_evolution_hourly`
at the same width, so their time axes line up only when the two files have the same page width
and the same axis box. The two boxes coincide because the labels of their vertical axes have the
same width with the data of A0; the code does not fix the margins. Each time the two files are
drawn, `axes_box.py` measures their page width and axis boxes in the PDF before they are copied
to the article (01-12-2026: 481 pt, and 33.75 to 478.5 pt in both).

SHA-256 of the six files copied to the article on 01-12-2026:

| file | from | SHA-256 |
|---|---|---|
| `water_inputs_hourly.pdf` | A0 `20261201_072652` | `2742411d3c8cff1545c1db679efab46a776f7cb82a3b009719f7e0bbb59a1090` |
| `fao_reserve_R_evolution.pdf` | A0 `20261201_072652` | `86d0a2c49ef19b667f935d6f3af39b9fe0ce58075d87888e682a11df8959d9f9` |
| `virtual_sensors_evolution.pdf` | A0 `20261201_072652` | `0611dadb38a191b8267be80e1fe8fe378482a890cab1cc733edcce00b4e2392d` |
| `theta_h_evolution_hourly.pdf` | A0 `20261201_072652` | `74ab8395d630d3610194a39053d22d0584cfe725947439869d94a7e993152646` |
| `theta_profiles.pdf` | A0 `20261201_072652` | `6fcf98b30b82fa7555e6d838d9f3484523636ee327f5c1e57383324b7825b32f` |
| `fig_compare.pdf` | `materials_section5_20261201_071535` | `949be478b7a1b2bda4f22b56130f9237a2fdf6056c7c488a0b7b3aa06bb0637e` |
