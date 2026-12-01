%% T7_TABULATE_RUNS
%  utils.tabulate_runs writes the control metrics of archived runs side by
%  side without simulating anything. A run closed by sim.finalize on this
%  code carries summary.metrics.control in its results_summary.mat, and the
%  row is that struct.
%
%  1. A run made here on a three-day test-mode season under sensor_estimator
%     with the pulse controller (synthetic weather: it proves the code, not a
%     number): the row's metrics are the archived ones field for field, the
%     numbers printed in the row agree with the Water, Crop, Control and
%     Feddes-split lines of the run's own metrics.txt at the coarser of the
%     two printed precisions, and the identity block prints the feedback
%     mode, the controller with its refill factor, the affine map with the
%     coefficients and the season the run loaded, and the test-mode warning.
%  2. The file written holds the text returned, a bare run identifier resolves
%     under results/, and a folder that is not a run - one that exists without
%     an archive, and one that does not exist - is refused.
%
%  The run of check 1 leaves its folder under results/.

t7_root = fileparts(fileparts(mfilename('fullpath')));
addpath(t7_root);

out = fullfile(tempdir, ['t7_tabulate_runs_' datestr(now, 'yyyymmdd_HHMMSS')]);
mkdir(out);
limpiar = onCleanup(@() rmdir(out, 's')); %#ok<NASGU>

%% 1. A run closed on this code: the row is the archived struct
src = local_correr();
[~, run_id] = fileparts(src);

[txt, tabla] = utils.tabulate_runs(src, out);
f_txt = fullfile(out, 'runs_table.txt');
assert(isfile(f_txt) && isequal(fileread(f_txt), txt), 'sim_riego:test', ...
    't7.1: runs_table.txt is missing from %s or differs from the text returned.', out);
assert(ischar(txt) && numel(tabla.metricas) == 1, 'sim_riego:test', ...
    't7.1: expected a char text and one row, got %s and %d rows.', class(txt), numel(tabla.metricas));

W = load(fullfile(src, 'results_summary.mat'));
Cs1 = W.summary.config.Cs;
c = W.summary.metrics.control;
S = tabla.metricas{1};
assert(string(S.nombre) == string(run_id) && string(S.fuente) == "archived", 'sim_riego:test', ...
    't7.1: the row is labelled "%s" with source "%s"; expected "%s", "archived".', S.nombre, S.fuente, run_id);
for f = string(fieldnames(c))'
    assert(isfield(S, f) && isequaln(S.(f), c.(f)), 'sim_riego:test', ...
        't7.1: field %s of the row differs from summary.metrics.control.', f);
end
assert(string(S.feedback_mode) == "sensor_estimator" && string(S.modelo) == "affine" && ...
       string(S.meta.controlador.tipo) == "pulse" && S.test_mode, 'sim_riego:test', ...
    't7.1: the row does not carry the feedback mode, the map, the controller and the test mode of the run.');
local_fila_contra_metrics(txt, run_id, fullfile(src, 'metrics.txt'), 't7.1');

% The identity block, from the archived configuration of the run.
linea = sprintf("  feedback_mode sensor_estimator | controller pulse (refill %.2f) | soft-sensor map affine (a = %.5f, b = %.5f; coefficients of %s)", ...
                Cs1.controlador.reposicion_factor, Cs1.estimator.a, Cs1.estimator.b, string(Cs1.estimator.meta.season));
L1 = splitlines(string(txt));
assert(any(L1 == linea), 'sim_riego:test', 't7.1: the identity block lacks the line "%s".', linea);
assert(any(startsWith(L1, string(run_id) + "  ")), 'sim_riego:test', ...
    't7.1: the identity block does not open with the folder name.');
assert(any(L1 == "  TEST MODE (synthetic weather): numbers NOT reportable"), 'sim_riego:test', ...
    't7.1: a test-mode run is not flagged as such.');
assert(any(L1 == "  metrics: archived with the run (results_summary.mat, summary.metrics.control)"), 'sim_riego:test', ...
    't7.1: the block does not say the metrics were archived with the run.');

%% 2. Bare identifier, and folders that are not runs
[~, tabla3] = utils.tabulate_runs(run_id, fullfile(out, 'bare'));
assert(string(tabla3.metricas{1}.run_dir) == string(tabla.metricas{1}.run_dir), 'sim_riego:test', ...
    't7.2: the bare identifier "%s" did not resolve to %s.', run_id, src);

vacia = fullfile(out, 'not_a_run');
mkdir(vacia);
for carpeta = [string(vacia), string(fullfile(out, 'does_not_exist'))]
    rechazado = false;
    try
        utils.tabulate_runs(carpeta, out);
    catch err
        rechazado = strcmp(err.identifier, 'sim_riego:tabulate');
        assert(rechazado, 'sim_riego:test', ...
            't7.2: the refusal of %s came with another identifier: %s (%s).', carpeta, err.identifier, err.message);
    end
    assert(rechazado, 'sim_riego:test', 't7.2: %s, which is not a run, was accepted.', carpeta);
end

fprintf('t7_tabulate_runs: PASA. Row of %s equal to its archived metrics and to its metrics.txt, identity block checked; bare identifier resolved; non-run folders refused.\n', ...
        run_id);


function run_dir = local_correr()
%LOCAL_CORRER  The stages of main.m on a three-day test-mode season under
%   sensor_estimator with the pulse controller, closed by sim.finalize, so
%   that the row has a map in the loop and the archived Control section.
global fid_log %#ok<GVMIS>
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "pulse", ...
                          "forcing_mode", "climate", "feedback_mode", "sensor_estimator", ...
                          "test_mode", true, "test_days", 3);
Cs.plots.enabled = false;
[run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
[cl, n_days]      = sim.load_and_prepare_climate(Cs, Cf);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
state   = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);
state   = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);
for k = 1:n_days
    [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
    [day, results] = sim.run_controller(k, Cs, Cf, day, state, results);
    [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
    assert(state.simulation_ok, 'sim_riego:test', 't7: HYDRUS failed on day %d.', k);
    [state, results] = sim.run_sensing(k, Cs, day, state, results);
    [day, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results); %#ok<ASGLU>
end
sim.finalize(Cs, Ch, Cf, results, state, cl, crop_curves, run_dir, run_id);
assert(isequal(fid_log, 1), 'sim_riego:test', 't7: finalize did not return the log to the console.');
run_dir = char(run_dir);
end


function local_fila_contra_metrics(txt, run_id, f_metrics, etiqueta)
%LOCAL_FILA_CONTRA_METRICS  The numbers printed in the two rows of run_id
%   against the lines of its metrics.txt that print the same quantities, at
%   the coarser of the two printed precisions (half a unit of the last digit);
%   NaN and infinite values must be printed as such on both sides. A quantity
%   whose line metrics.txt does not have (an archive from before the Control
%   section) is not compared; the Water and Crop lines must be there.
m = fileread(f_metrics);
L = splitlines(string(txt));
fila1 = local_fila(L, "configuration", "irrig", run_id);   % name irrig event drainRZ T_act defT defW defD d_str RMSEctl
fila2 = local_fila(L, "configuration", "fracDrn", run_id); % name fracDrn ratioT irrig/T d<RAW RMSErec drainBot
assert(numel(fila1) == 10 && numel(fila2) == 7, 'sim_riego:test', ...
    '%s: the rows of %s have %d and %d fields; expected 10 and 7.', etiqueta, run_id, numel(fila1), numel(fila2));

% {value in the row, decimals printed in the row, regex in metrics.txt, decimals there, required}
checks = { ...
    fila1(2), 1, 'Irrigation\s*:\s*(\S+) mm in',            2, true;   % riego_mm
    fila1(3), 0, 'Irrigation\s*:\s*\S+ mm in (\d+) events', 0, true;   % n_eventos
    fila1(4), 1, 'Drainage below root zone\s*:\s*(\S+) mm', 2, true;   % DP_rz_mm
    fila1(5), 1, 'Actual transpiration\s*:\s*(\S+) mm',     2, true;   % T_act_mm
    fila1(6), 4, 'Transpiration deficit\s*:\s*(\S+)',       4, true;   % deficit_T
    fila1(7), 4, 'Wet side, h above POpt\s*:\s*(\S+)',      4, false;  % deficit_humedo
    fila1(8), 4, 'Dry side, h below h3\s*:\s*(\S+)',        4, false;  % deficit_seco
    fila1(9), 0, 'Days under stress\s*:\s*(\d+)',           0, false;  % dias_estres
    fila1(10), 3, 'Controlled-variable error:\s*RMSE\s+(\S+)', 3, false; % RMSE_ctrl
    fila2(2), 4, 'Drainage fraction\s*:\s*(\S+)',           4, false;  % frac_drenaje
    fila2(3), 4, 'Transpiration ratio\s*:\s*(\S+)',         4, false;  % ratio_T
    fila2(4), 4, 'Irrigation per T_act\s*:\s*(\S+)',        4, false;  % riego_por_T
    fila2(5), 0, 'Days below R_RAW\s*:\s*(\S+)',            0, false;  % dias_bajo_RAW
    fila2(6), 3, 'Soft-sensor error\s*:\s*RMSE\s+(\S+)',    3, false;  % RMSE_rec
    fila2(7), 2, 'Drainage at column base\s*:\s*(\S+) mm',  2, true};  % DP_mm
n_comparados = 0;
for i = 1:size(checks, 1)
    tok = regexp(m, checks{i, 3}, 'tokens', 'once');
    if isempty(tok)
        assert(~checks{i, 5}, 'sim_riego:test', '%s: metrics.txt of %s lacks the line /%s/.', etiqueta, run_id, checks{i, 3});
        continue;
    end
    a = str2double(checks{i, 1});
    b = str2double(tok{1});
    tol = 0.5 * 10^(-min(checks{i, 2}, checks{i, 4})) + 1e-9;
    % isequaln covers NaN against NaN and an infinite value against itself.
    assert(isequaln(a, b) || abs(a - b) <= tol, 'sim_riego:test', ...
        '%s: the row of %s prints %s where metrics.txt prints %s (/%s/, tolerance %g).', ...
        etiqueta, run_id, checks{i, 1}, tok{1}, checks{i, 3}, tol);
    n_comparados = n_comparados + 1;
end
assert(n_comparados >= 6, 'sim_riego:test', '%s: only %d quantities of %s could be compared.', etiqueta, n_comparados, run_id);
end


function campos = local_fila(L, primera, segunda, run_id)
%LOCAL_FILA  The fields of the row of run_id in the table whose header starts
%   with the two words given: the lines after that header up to the first
%   empty line, split on blanks.
i0 = find(startsWith(strtrim(L), primera + " ") & contains(L, " " + segunda + " ") , 1);
assert(~isempty(i0), 'sim_riego:test', 'No table with header "%s ... %s".', primera, segunda);
campos = strings(0, 1);
for i = i0 + 1:numel(L)
    if strlength(strtrim(L(i))) == 0; break; end
    t = split(strtrim(L(i)));
    if numel(t) >= 1 && t(1) == string(run_id)
        campos = t;  return;
    end
end
assert(false, 'sim_riego:test', 'No row of %s in the table "%s ... %s".', run_id, primera, segunda);
end
