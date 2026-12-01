%% T1_FINALIZE_INTERRUPTED
%  sim.finalize on a run that stopped before its last day. No HYDRUS.
%
%  Takes the archived workspace of a complete run, cuts it as sim.run_plant
%  leaves it when HYDRUS fails on day k (profiles and balances of days 1..k-1
%  only, state.simulation_ok = false) and calls sim.finalize in a temporary
%  folder. Passes when finalize returns without error, metrics.txt counts k-1
%  completed days, README.txt says INTERRUPTED with that count, no figure is
%  written and the log handle is released.
%
%  finalize compares the number of archived profiles with the days completed,
%  not with n_days: an assertion against n_days would stop it on every
%  interrupted run after saving the .mat files, but before writing README.txt
%  and releasing the log.
%
%  Set src in the workspace to point at another archived complete run.

t1_root = fileparts(fileparts(mfilename('fullpath')));   % test_sim/.. = raiz
addpath(t1_root);
if ~exist('src', 'var')
    % La corrida mas reciente de results/ que termino una temporada de mas de 40
    % dias (las de humo duran 3) y dejo su espacio de trabajo.
    d = dir(fullfile(t1_root, 'results', '2*'));
    d = d([d.isdir] & ~cellfun(@isempty, regexp({d.name}, '^\d{8}_\d{6}$', 'once')));
    [~, o] = sort({d.name});
    src = '';
    for i = numel(o):-1:1
        c = fullfile(t1_root, 'results', d(o(i)).name);
        if ~isfile(fullfile(c, 'simulation_workspace.mat')) || ~isfile(fullfile(c, 'README.txt')) || ...
                ~contains(fileread(fullfile(c, 'README.txt')), 'Status: COMPLETED')
            continue;
        end
        Wc = load(fullfile(c, 'simulation_workspace.mat'), 'results');
        if Wc.results.meta.n_days > 40
            src = c;  break;
        end
    end
    assert(~isempty(src), 'sim_riego:test', ...
        'No hay en results/ ninguna corrida completa de mas de 40 dias. Defina src.');
end
assert(isfile(fullfile(src, 'simulation_workspace.mat')), 'sim_riego:test', ...
    'No hay simulation_workspace.mat en %s.', src);

W = load(fullfile(src, 'simulation_workspace.mat'));
results = W.results;  Cs = W.Cs;  Ch = W.Ch;  Cf = W.Cf;  cl = W.cl;
crop_curves = W.crop_curves;  state = W.state;
n_days = results.meta.n_days;
k_fail = 40;
assert(n_days > k_fail, 'sim_riego:test', 'La corrida de partida tiene %d dias; hacen falta mas de %d.', n_days, k_fail);
assert(state.simulation_ok, 'sim_riego:test', 'La corrida de partida no esta completa.');

% Como deja sim.run_plant una corrida en la que HYDRUS falla el dia k_fail:
% perfil y balance solo de los dias 1..k_fail-1, y la bandera en falso.
results.hydrus.profiles = results.hydrus.profiles(1:k_fail-1);
results.hydrus.balance(k_fail:n_days) = {[]};
state.simulation_ok = false;

run_id  = ['t1_finalize_interrupted_' datestr(now, 'yyyymmdd_HHMMSS')];
run_dir = fullfile(tempdir, run_id);
mkdir(run_dir);  mkdir(fullfile(run_dir, 'plots'));
limpiar = onCleanup(@() rmdir(run_dir, 's'));

global fid_log %#ok<GVMIS>
fid_log = fopen(fullfile(run_dir, 'execution.log'), 'w');
sim.finalize(Cs, Ch, Cf, results, state, cl, crop_curves, run_dir, run_id);

% --- comprobaciones
assert(isequal(fid_log, 1), 'sim_riego:test', 'finalize no devolvio el log a la consola.');
readme = fileread(fullfile(run_dir, 'README.txt'));
assert(contains(readme, 'INTERRUPTED'), 'sim_riego:test', 'README.txt no marca la corrida como INTERRUPTED.');
assert(contains(readme, sprintf('Days completed: %d of %d', k_fail - 1, n_days)), 'sim_riego:test', ...
    'README.txt no cuenta %d dias completados de %d.', k_fail - 1, n_days);
metrics_txt = fileread(fullfile(run_dir, 'metrics.txt'));
assert(contains(metrics_txt, sprintf('%d completed of %d', k_fail - 1, n_days)), 'sim_riego:test', ...
    'metrics.txt no cuenta %d dias completados de %d.', k_fail - 1, n_days);
assert(isempty(dir(fullfile(run_dir, 'plots', '*.png'))), 'sim_riego:test', ...
    'Se escribieron figuras de una corrida interrumpida.');
assert(isfile(fullfile(run_dir, 'results_complete.mat')) && ...
       isfile(fullfile(run_dir, 'results_summary.mat')) && ...
       isfile(fullfile(run_dir, 'simulation_workspace.mat')), 'sim_riego:test', ...
    'Falta alguno de los .mat de la corrida.');
log_txt = fileread(fullfile(run_dir, 'execution.log'));
assert(contains(log_txt, 'INTERRUMPIDA'), 'sim_riego:test', 'El log no dice que la corrida se interrumpio.');

fprintf('t1_finalize_interrupted: OK (corrida cortada en el dia %d de %d; %d dias completados)\n', ...
    k_fail, n_days, k_fail - 1);
