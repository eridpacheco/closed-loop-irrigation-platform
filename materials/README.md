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

`run_section5.m` records the commit of the runs and refuses to start without it, so it needs a clone of
the repository with git available; a copy without `.git`, such as the archive of a release, runs `main.m`
and `run_arm.m` but not `run_section5.m` (except its smoke trial).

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
| `fig_fidelity.m` | `fig_fidelity.pdf/.png`, `fidelity_stats.txt` | the prediction of the plant model against the reference plant on the reference run, end-of-day and at the hourly print times |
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
| `check_new_process.m` | `new_process_check.txt` | the reference run of Section 5 against A0, which `run_arm.m` makes in a MATLAB process of its own with the same configuration: the configuration field by field, every numeric field of `results_complete.mat` at zero tolerance, the HYDRUS-1D input files of every day byte by byte and `metrics.txt` line by line |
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

## The runs of Section 6

Section 6 shows the outputs of a run: the figures and `metrics.txt` that `main.m` leaves.
`run_arm.m` makes each of A0-A5 through the route of `main.m`, one per MATLAB process, and appends
each identifier to `results/section6_runs.txt`. The figures of the section are the files in
`results/<run>/plots/` of the run of A0, except `fig_compare`, which `fig_compare.m` draws from the
daily series archived with A0-A4. The table of metrics comes from the `metrics.txt` of each arm.

`results/` is not part of the repository: running the scripts above writes it. `check_arms.m`
compares the last run of each arm in `results/section6_runs.txt` with the first one, so it has
something to compare once an arm has been run twice; with one run of an arm it says so.

The article prints `virtual_sensors_evolution` above the lower panel of `theta_h_evolution_hourly`
at the same width, so their time axes line up only when the two files have the same page width
and the same axis box. The code does not fix the margins: `axes_box.py` measures both files.
