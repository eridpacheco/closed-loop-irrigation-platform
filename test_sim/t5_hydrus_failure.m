%% T5_HYDRUS_FAILURE
%  Fault injection: the two ways a day of the reference plant can fail, on a
%  real-weather season (lettuce, sevilla_bioalverde, 01-04-2022, pulse, open
%  loop) cut to four days, with HYDRUS-1D replaced on day 3 by a stand-in
%  executable reached through Ch.paths.hydrus_exec. No code of the simulator
%  is changed to inject the fault.
%
%  A. The solver fails: the stand-in exits with code 1. sim.run_plant sets
%     state.simulation_ok = false, the loop breaks as in main.m, and
%     sim.finalize closes the run: README.txt says INTERRUPTED with 2 of 4
%     days, metrics.txt counts 2 completed days, no figure is written, the
%     three .mat files are saved, day 3 is not archived in daily_outputs and
%     the log handle is released.
%  B. The solver returns without error but stops short of the end of the day:
%     the stand-in leaves a Nod_Inf.out cut before t = 0.5 d, taken from day 2
%     of run A. The run ends as in A, without reading or archiving the day,
%     and the log says why, with the day and the time reached. sim.run_plant
%     must not raise an error here: it would stop main.m before sim.finalize,
%     which writes README and metrics and releases the log handle.
%
%  A batch arm gets past neither: measure_control_effect.m asserts that every
%  day of the season completed. Each run leaves its folder under results/.

t5_root = fileparts(fileparts(mfilename('fullpath')));
addpath(t5_root);
n_dias = 4;  k_fallo = 3;
tmp = fullfile(tempdir, ['t5_hydrus_failure_' datestr(now, 'yyyymmdd_HHMMSS')]);
mkdir(tmp);
limpiar = onCleanup(@() rmdir(tmp, 's')); %#ok<NASGU>

%% A. El solver falla
stub_a = local_stub(fullfile(tmp, 'falla.cmd'), {'@echo off', 'exit /b 1'});
[Cs, Ch, Cf] = local_caso();
A = local_correr(Cs, Ch, Cf, n_dias, k_fallo, stub_a, true);

local_cerrada(A, 't5a', k_fallo);

%% B. El solver vuelve sin error pero no completa el dia
nod_src = fullfile(A.run_dir, 'daily_outputs', sprintf('day_%03d', k_fallo - 1), 'Nod_Inf.out');
[nod_corto, t_corte] = local_cortar_nod(nod_src, fullfile(tmp, 'Nod_Inf_corto.out'), 0.5);
stub_b = local_stub(fullfile(tmp, 'incompleto.cmd'), ...
    {'@echo off', ['copy /y "' nod_corto '" Nod_Inf.out >nul'], 'exit /b 0'});
[Cs, Ch, Cf] = local_caso();
B = local_correr(Cs, Ch, Cf, n_dias, k_fallo, stub_b, true);

local_cerrada(B, 't5b', k_fallo);
log_b = fileread(fullfile(B.run_dir, 'execution.log'));
assert(contains(log_b, sprintf('HYDRUS INCOMPLETO en dia %d', k_fallo)) && ...
       contains(log_b, sprintf('t=%.4f', t_corte)), 'sim_riego:test', ...
    't5b: el log no nombra el dia %d y el tiempo alcanzado (%.4f).', k_fallo, t_corte);

fprintf(['t5_hydrus_failure: PASA. A (solver falla el dia %d) y B (dia cortado en t = %.4f): ' ...
         'cerradas como INTERRUPTED, %d de %d dias, sin figuras, dia %d sin archivar, log liberado ' ...
         '(%s; %s).\n'], k_fallo, t_corte, k_fallo - 1, A.n_days, k_fallo, A.run_dir, B.run_dir);

function [Cs, Ch, Cf] = local_caso()
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "pulse", ...
                          "forcing_mode", "climate", "feedback_mode", "open_loop", ...
                          "test_mode", false);
end

function r = local_correr(Cs, Ch, Cf, n_dias, k_fallo, stub, finalizar)
%LOCAL_CORRER  The stages of main.m on a season cut to n_dias days, with the
%   HYDRUS executable replaced by the stand-in on day k_fallo.
global fid_log %#ok<GVMIS>
[run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
r = struct('run_dir', string(run_dir), 'state', [], 'n_days', NaN, 'err', [], ...
           'fid_log_tras', NaN);
cierre = onCleanup(@local_cerrar_log); %#ok<NASGU>
[cl, n_days] = sim.load_and_prepare_climate(Cs, Cf);
n_days = min(n_dias, n_days);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
state = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);
state = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);
Ch_fallo = Ch;
Ch_fallo.paths.hydrus_exec = stub;
try
    for k = 1:n_days
        if k == k_fallo; Ch_k = Ch_fallo; else; Ch_k = Ch; end
        [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
        [day, results] = sim.run_controller(k, Cs, Cf, day, state, results);
        [day, state, results] = sim.run_plant(k, Cs, Ch_k, Cf, day, hydrus_work, state, results);
        if ~state.simulation_ok; break; end
        [state, results] = sim.run_sensing(k, Cs, day, state, results);
        [~, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results);
    end
catch err
    r.err = err;
end
r.state = state;
r.n_days = n_days;
if finalizar && isempty(r.err)
    sim.finalize(Cs, Ch, Cf, results, state, cl, crop_curves, run_dir, run_id);
    r.fid_log_tras = fid_log;
end
end

function f = local_stub(f, lineas)
fid = fopen(f, 'w');
for i = 1:numel(lineas); fprintf(fid, '%s\r\n', lineas{i}); end
fclose(fid);
end

function [destino, t_corte] = local_cortar_nod(origen, destino, t_max)
%LOCAL_CORTAR_NOD  Copies a Nod_Inf.out keeping only the print times below t_max.
lin = regexp(fileread(origen), '\r\n|\n', 'split');
tok = regexp(lin, '^\s*Time:\s+([0-9.]+)\s*$', 'tokens', 'once');
es_t = ~cellfun(@isempty, tok);
idx = find(es_t);
t = cellfun(@(c) str2double(c{1}), tok(es_t));
j = find(t >= t_max, 1);
assert(~isempty(j) && j > 1, 'sim_riego:test', 'Nod_Inf.out sin tiempos a ambos lados de %.2f.', t_max);
t_corte = t(j - 1);
fid = fopen(destino, 'w');
fprintf(fid, '%s\r\n', lin{1:idx(j) - 1});
fclose(fid);
end

function local_cerrada(r, id, k_fallo)
%LOCAL_CERRADA  The run stopped on day k_fallo and sim.finalize closed it.
assert(isempty(r.err), 'sim_riego:test', ...
    '%s: la corrida aborto con un error en vez de cerrarse: %s', id, local_msg(r.err));
assert(~r.state.simulation_ok, 'sim_riego:test', '%s: simulation_ok sigue en true tras el fallo.', id);
assert(isequal(r.fid_log_tras, 1), 'sim_riego:test', '%s: finalize no devolvio el log a la consola.', id);
readme = fileread(fullfile(r.run_dir, 'README.txt'));
assert(contains(readme, 'INTERRUPTED') && ...
       contains(readme, sprintf('Days completed: %d of %d', k_fallo - 1, r.n_days)), 'sim_riego:test', ...
    '%s: README.txt no marca la corrida como INTERRUPTED con %d de %d dias.', id, k_fallo - 1, r.n_days);
metrics_txt = fileread(fullfile(r.run_dir, 'metrics.txt'));
assert(contains(metrics_txt, sprintf('%d completed of %d', k_fallo - 1, r.n_days)), 'sim_riego:test', ...
    '%s: metrics.txt no cuenta %d dias completados de %d.', id, k_fallo - 1, r.n_days);
assert(isempty(dir(fullfile(r.run_dir, 'plots', '*.png'))), 'sim_riego:test', ...
    '%s: se escribieron figuras de una corrida interrumpida.', id);
for f = ["results_complete.mat", "results_summary.mat", "simulation_workspace.mat"]
    assert(isfile(fullfile(r.run_dir, f)), 'sim_riego:test', '%s: falta %s.', id, f);
end
assert(isequal(local_dias(r.run_dir), compose("day_%03d", (1:k_fallo-1)')), 'sim_riego:test', ...
    '%s: daily_outputs no contiene exactamente los dias 1 a %d.', id, k_fallo - 1);
end

function d = local_dias(run_dir)
x = dir(fullfile(run_dir, 'daily_outputs', 'day_*'));
d = sort(string({x.name}))';
end

function s = local_msg(err)
if isempty(err); s = ''; else; s = err.message; end
end

function local_cerrar_log()
global fid_log %#ok<GVMIS>
if ~isempty(fid_log) && fid_log > 2; fclose(fid_log); end
fid_log = 1;
end
