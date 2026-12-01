%% T6_CONTROL_METRICS
%  sim.control_metrics is the single implementation behind the Control
%  section of every run's metrics.txt and the arms of
%  measure_control_effect.m. Two of its series are not archived as such and
%  are rebuilt from the archive: the set-point R_RAW (from the previous day's
%  p or potential transpiration - p_base or P2H on day 1 -, the rooting depth
%  and the FAO soil, as sim.prepare_daily_forcing builds it) and the value the
%  controller received, R_ctrl (results.control.y).
%
%  Runs the stages of main.m on a three-day test-mode season (synthetic
%  weather: it proves the code, not a number), once per raw_mode of the
%  pulse controller ("fao56_p" and "theta_P2H"), capturing in the loop
%  day.R_RAW_mm and state.W_Res_prev before the controller is called - what
%  measure_control_effect.m captured itself before the function existed - and
%  checks that summary.metrics.control.series.R_RAW and .R_ctrl of the
%  finalised run are identical bit for bit, that metrics.txt carries the
%  Control section and the Feddes split over every hour of the run, and that
%  the earlier forms of sim.compute_metrics still work: without Ch and Cf the
%  set-point count is NaN and the split is not computed, with
%  Cs.metrics.reparto_feddes = false the split is skipped, and a controller on
%  theta gives NaN for the controlled-variable error, an archive from before
%  the soft-sensor series and the balance residual existed still summarises
%  (NaN where they are needed), and a run folder without archived days leaves
%  the split NaN.
%
%  Each run leaves its folder under results/.

t6_root = fileparts(fileparts(mfilename('fullpath')));
addpath(t6_root);

modos = ["fao56_p", "theta_P2H"];
runs  = cell(1, numel(modos));
for i = 1:numel(modos)
    r = local_correr(modos(i), i > 1);
    W = load(fullfile(r.run_dir, 'results_summary.mat'));
    c = W.summary.metrics.control;
    assert(isequal(c.series.R_RAW, r.R_RAW), 'sim_riego:test', ...
        't6 (%s): R_RAW rebuilt from the archive differs from the loop''s (max |d| = %.3e).', ...
        modos(i), max(abs(c.series.R_RAW - r.R_RAW)));
    assert(isequal(c.series.R_ctrl, r.R_ctrl), 'sim_riego:test', ...
        't6 (%s): R_ctrl read from results.control.y differs from the loop''s (max |d| = %.3e).', ...
        modos(i), max(abs(c.series.R_ctrl - r.R_ctrl)));
    assert(c.dias_bajo_RAW == nnz(c.series.R_ref < r.R_RAW), 'sim_riego:test', ...
        't6 (%s): dias_bajo_RAW is not the count against the loop''s R_RAW.', modos(i));
    assert(c.horas_feddes == 24 * r.n_days && isempty(c.saltados_feddes), 'sim_riego:test', ...
        't6 (%s): the Feddes split covers %d hours of %d, %d day(s) left out.', ...
        modos(i), c.horas_feddes, 24 * r.n_days, numel(c.saltados_feddes));
    txt = fileread(fullfile(r.run_dir, 'metrics.txt'));
    for s = ["[dias_estres]", "[dias_bajo_RAW]", "[frac_drenaje]", "[ratio_T]", "[riego_por_T]", ...
             "[RMSE_ctrl, bias_ctrl]", "[RMSE_rec, bias_rec]", "[n_rechazos]", ...
             "[deficit_humedo]", "[deficit_seco]", "[cierre_feddes, saltados_feddes]", ...
             "WARNING: each feedback mode irrigates differently"]
        assert(contains(txt, s), 'sim_riego:test', 't6 (%s): metrics.txt lacks "%s".', modos(i), s);
    end
    runs{i} = r;
end

%% The earlier forms of sim.compute_metrics
R  = load(fullfile(runs{1}.run_dir, 'results_complete.mat'));
M1 = load(fullfile(runs{1}.run_dir, 'results_summary.mat')).summary.metrics;
c1 = M1.control;
tmp = fullfile(tempdir, ['t6_control_metrics_' datestr(now, 'yyyymmdd_HHMMSS')]);
mkdir(tmp);
limpiar = onCleanup(@() rmdir(tmp, 's')); %#ok<NASGU>

m2 = sim.compute_metrics(R.Cs, R.results);                 % computes only
m3 = sim.compute_metrics(R.Cs, R.results, tmp);            % writes metrics.txt
assert(isnan(m2.control.dias_bajo_RAW) && m2.control.horas_feddes == 0 && isnan(m2.control.deficit_humedo), ...
    'sim_riego:test', 't6: without Ch and Cf the set-point count and the split must be NaN.');
assert(isequaln(m2.control, m3.control), 'sim_riego:test', 't6: the two-argument and three-argument forms differ.');
txt3 = fileread(fullfile(tmp, 'metrics.txt'));
assert(contains(txt3, 'not computed: sim.compute_metrics was called without Ch and Cf'), ...
    'sim_riego:test', 't6: metrics.txt without Ch and Cf does not say the split was not computed.');
for f = ["riego_mm", "n_eventos", "DP_rz_mm", "deficit_T", "dias_estres", "frac_drenaje", ...
         "ratio_T", "riego_por_T", "RMSE_ctrl", "bias_ctrl", "RMSE_rec", "bias_rec", "n_rechazos"]
    assert(isequaln(m2.control.(f), c1.(f)), 'sim_riego:test', ...
        't6: %s differs between the form without Ch and Cf and the full one.', f);
end
for f = ["fidelity", "balance", "balance_fao", "water", "crop", "sensor"]
    assert(isequaln(m2.(f), M1.(f)), 'sim_riego:test', ...
        't6: family %s changed with the arguments.', f);
end

Cs_off = R.Cs;  Cs_off.metrics.reparto_feddes = false;
m4 = sim.compute_metrics(Cs_off, R.results, tmp, R.Ch, R.Cf);
assert(m4.control.horas_feddes == 0 && isnan(m4.control.deficit_humedo) && ...
       m4.control.dias_bajo_RAW == c1.dias_bajo_RAW, 'sim_riego:test', ...
    't6: with reparto_feddes = false the split must be skipped and nothing else change.');
assert(contains(fileread(fullfile(tmp, 'metrics.txt')), 'not computed: Cs.metrics.reparto_feddes is false'), ...
    'sim_riego:test', 't6: metrics.txt does not say the split was switched off.');

res_t = R.results;  res_t.control.variable.name = "theta";
m5 = sim.compute_metrics(R.Cs, res_t);
assert(isnan(m5.control.RMSE_ctrl) && isnan(m5.control.bias_ctrl) && all(isnan(m5.control.series.R_ctrl)), ...
    'sim_riego:test', 't6: a controller on theta must give NaN for the controlled-variable error.');

% An archive from before results.FAO56.R_sensor_est, residuo_mm and
% sensor_rechazo existed, and one without the control block: the public
% two-argument form must still summarise it.
res_v = R.results;
res_v.FAO56 = rmfield(res_v.FAO56, {'R_sensor_est', 'residuo_mm', 'sensor_rechazo'});
res_v = rmfield(res_v, 'control');
m6 = sim.compute_metrics(R.Cs, res_v, tmp);
assert(isnan(m6.control.RMSE_rec) && m6.control.n_rechazos == 0 && isnan(m6.control.RMSE_ctrl) && ...
       all(isnan(m6.control.series.residuo_mm)) && isequaln(m6.control.riego_mm, c1.riego_mm), ...
    'sim_riego:test', 't6: an archive without the soft-sensor series, the residual or the control block must still summarise.');

% A run folder without archived days: the split stays NaN and metrics.txt says so.
m7 = sim.compute_metrics(R.Cs, R.results, tmp, R.Ch, R.Cf);
assert(m7.control.horas_feddes == 0 && isnan(m7.control.deficit_humedo) && isnan(m7.control.cierre_feddes), ...
    'sim_riego:test', 't6: without archived days the split must stay NaN.');
assert(contains(fileread(fullfile(tmp, 'metrics.txt')), 'not computed: no complete archived day'), ...
    'sim_riego:test', 't6: metrics.txt does not say that no archived day was found.');

fprintf(['t6_control_metrics: PASA. R_RAW and R_ctrl rebuilt bit for bit on %d days under %s; ' ...
         'split over %d hours; earlier forms of compute_metrics kept (%s; %s).\n'], ...
        runs{1}.n_days, strjoin(modos, ' and '), c1.horas_feddes, runs{1}.run_dir, runs{2}.run_dir);


function r = local_correr(raw_mode, sin_figuras)
%LOCAL_CORRER  The stages of main.m on a three-day test-mode season, capturing
%   in the loop the set-point and the value the controller decides on.
global fid_log %#ok<GVMIS>
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "pulse", ...
                          "forcing_mode", "climate", "feedback_mode", "open_loop", ...
                          "test_mode", true, "test_days", 3);
Cs.controlador.raw_mode = raw_mode;
if sin_figuras; Cs.plots.enabled = false; end
[run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
[cl, n_days]      = sim.load_and_prepare_climate(Cs, Cf);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
state   = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);
state   = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);
R_RAW  = nan(n_days, 1);
R_ctrl = nan(n_days, 1);
for k = 1:n_days
    [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
    % Lo que ve el controlador el dia k: el estado con que cerro el dia k-1,
    % anotado ANTES de llamarlo, y la consigna del dia.
    R_ctrl(k) = state.W_Res_prev;
    R_RAW(k)  = day.R_RAW_mm;
    [day, results] = sim.run_controller(k, Cs, Cf, day, state, results);
    [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
    assert(state.simulation_ok, 'sim_riego:test', 't6 (%s): HYDRUS failed on day %d.', raw_mode, k);
    [state, results] = sim.run_sensing(k, Cs, day, state, results);
    [day, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results); %#ok<ASGLU>
end
sim.finalize(Cs, Ch, Cf, results, state, cl, crop_curves, run_dir, run_id);
assert(isequal(fid_log, 1), 'sim_riego:test', 't6: finalize did not return the log to the console.');
r = struct('run_dir', string(run_dir), 'R_RAW', R_RAW, 'R_ctrl', R_ctrl, 'n_days', n_days);
end
