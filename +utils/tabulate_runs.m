function [txt, tabla] = tabulate_runs(dirs, out)
%TABULATE_RUNS  The control metrics of archived runs side by side, nothing simulated.
%
%   txt = utils.tabulate_runs(dirs)
%   txt = utils.tabulate_runs(dirs, out)
%   [txt, tabla] = utils.tabulate_runs(...)
%
%   dirs lists run folders results/<run_id>/ as a string array, a cell array
%   of char or a single path; a bare identifier is looked up under the
%   simulator's results/, and every path is made absolute. Each folder gives
%   one row, in the order given, labelled with the folder name (the archived
%   run identifier is printed next to it when the folder was renamed), and
%   its metrics come from the archive alone. A run closed by sim.finalize on
%   this code carries summary.metrics.control in results_summary.mat, and that
%   struct is the row, the one its metrics.txt printed. A run archived before
%   the Control section existed is summarised again with sim.control_metrics
%   from results_complete.mat (results, Cs, Ch, Cf) over the days it
%   completed, reading the HYDRUS outputs it archived for the Feddes split.
%   The header says which rows were
%   summarised again. Nothing is compared or judged: the numbers are put side
%   by side.
%
%   The table is the one of control_effect.txt, composed by
%   utils.control_metrics_table, the same code behind
%   utils.report_control_effect, called without the range of the drainage
%   fluxes across the rows that the control-effect report adds: nothing is
%   computed between runs. Above it, one block per run says
%   what identifies it: its folder; the simulator commit it ran on, from
%   config_used/config.mat; crop, location and sowing date; days completed of
%   those planned, INTERRUPTED when fewer; rainfall; the feedback mode; the
%   controller as it ran, type and refill factor and, for forecast_rh,
%   trigger, rainfall credit and forecast source, and the controlled variable
%   when it is not the reserve; the soft-sensor map when it governs the loop
%   (feedback_mode sensor_estimator), with the season of its coefficients and,
%   for the affine map, the values a and b the loop used (affine_zr_slope
%   uses the coefficient set zr5, which travels in tabla, not in the text); and a warning when the run was made in test
%   mode, whose synthetic weather makes its numbers not reportable.
%
%   out, optional, is where the text goes: a path ending in .txt is the file,
%   written as given with a .mat of the same name next to it; any other path
%   is a folder, created if needed, holding runs_table.txt and runs_table.mat.
%   Without it the two files go to results/runs_table_<yyyymmdd_HHMMSS>/ under
%   the simulator root. The .mat holds tabla, so that the two tables can be
%   rewritten (utils.control_metrics_table(tabla.metricas)) and every number
%   read back without opening the archives again.
%
%   Outputs:
%     txt    the text written, as char
%     tabla  .dirs      the folders, absolute, as a string column
%            .metricas  one struct per run, in that order: sim.control_metrics
%                       plus the identity fields measure_control_effect.m gives
%                       its arms - nombre, run_id, run_dir, feedback_mode,
%                       modelo and coef (the map and the coefficient set it used
%                       when it governs the loop), meta (controlador,
%                       coef_season, fc_method, theta_fc, and opciones, always
%                       empty: a run's archive does not record the options of
%                       its cfg.config call) - and caso (crop, location and
%                       sowing date), fuente ("archived" or "recomputed"), git
%                       (the run's commit), n_dias_planificados and test_mode
%            .git       the commit of this code when the table was written
%            .fichero   the text file written
%            .fecha     when
%
%   A folder that does not exist, or has neither results_summary.mat with
%   summary.metrics.control nor a results_complete.mat with results (with
%   the archived balances and meta) and Cs, stops the function
%   (sim_riego:tabulate).
%
%   See also utils.control_metrics_table, utils.report_control_effect,
%   sim.control_metrics, sim.compute_metrics, measure_control_effect, compare_runs.

root = fileparts(fileparts(mfilename('fullpath')));   % +utils/.. = raiz
dirs = local_carpetas(dirs, root);

M = cell(numel(dirs), 1);
for i = 1:numel(dirs)
    M{i} = local_fila(dirs(i));
end

% El .mat se compone ANTES del texto y este se redacta a partir de aquel, como
% en measure_control_effect.m: lo archivado contiene todo lo que el texto usa.
tabla = struct('dirs', dirs, 'metricas', {M}, 'git', utils.git_commit(root), ...
               'fichero', "", 'fecha', string(datestr(now, 'yyyy-mm-dd HH:MM:SS')));

%% --- Texto ---
L = strings(0,1);
L(end+1) = "Control metrics of archived runs, side by side";
L(end+1) = sprintf("written: %s | nothing simulated: the metrics of each run come from its archive", tabla.fecha);
g = tabla.git;
if g.sucio; marca = " (UNCOMMITTED CHANGES in tracked files)"; else; marca = ""; end
L(end+1) = sprintf("code that wrote this table: commit %s%s", g.corto, marca);
n_arch = nnz(cellfun(@(S) S.fuente == "archived", M));
L(end+1) = sprintf("runs: %d (%d with the Control section archived in results_summary.mat, %d recomputed from results_complete.mat and daily_outputs/ with sim.control_metrics)", ...
                   numel(M), n_arch, numel(M) - n_arch);
L(end+1) = "";
for i = 1:numel(M)
    L = [L(:); local_identidad(M{i})]; %#ok<AGROW>
end
L(end+1) = "";
% Sin el rango entre filas del informe de una medida: aqui no se calcula nada
% entre corridas, solo se ponen lado a lado.
L = [L(:); utils.control_metrics_table(M, "", false)];

txt = char(strjoin(L, newline) + newline);

%% --- Ficheros ---
if nargin < 2; out = ""; end
out = string(out);
assert(isscalar(out), 'sim_riego:tabulate', 'La salida tiene que ser una sola ruta.');
if strlength(out) == 0
    out = string(fullfile(root, 'results', ['runs_table_' datestr(now, 'yyyymmdd_HHMMSS')]));
end
out = char(out);
[carpeta, nombre, ext] = fileparts(out);
if strcmpi(ext, '.txt')
    if ~isempty(carpeta) && ~isfolder(carpeta); mkdir(carpeta); end
    f_txt = out;
    f_mat = fullfile(carpeta, [nombre '.mat']);
else
    if ~isfolder(out); mkdir(out); end
    f_txt = fullfile(out, 'runs_table.txt');
    f_mat = fullfile(out, 'runs_table.mat');
end
tabla.fichero = string(f_txt);
fid = fopen(f_txt, 'w');
assert(fid > 0, 'sim_riego:tabulate', 'No se puede escribir %s.', f_txt);
fprintf(fid, '%s', txt);
fclose(fid);
save(f_mat, 'tabla');

end


function dirs = local_carpetas(dirs, root)
%LOCAL_CARPETAS  La lista como columna de cadenas, cada carpeta existente y en
%   ruta absoluta; un identificador suelto se busca bajo results/ del simulador.
if iscell(dirs); dirs = string(dirs); end
dirs = reshape(string(dirs), [], 1);
assert(~isempty(dirs) && all(strlength(dirs) > 0), 'sim_riego:tabulate', ...
       'La lista de carpetas esta vacia o tiene una entrada vacia.');
for i = 1:numel(dirs)
    d = regexprep(dirs(i), '[\\/]+$', '');
    if ~isfolder(d) && isfolder(fullfile(root, 'results', d))
        d = string(fullfile(root, 'results', d));
    end
    assert(isfolder(d), 'sim_riego:tabulate', ...
           'No existe la carpeta %s (ni results/%s bajo el simulador).', dirs(i), dirs(i));
    % Ruta absoluta: dir() de una carpeta la devuelve en .folder.
    info = dir(d);
    dirs(i) = string(info(1).folder);
end
end


function S = local_fila(run_dir)
%LOCAL_FILA  Las metricas de control de una corrida archivada, con lo que la
%   identifica. De results_summary.mat si la corrida se cerro con la seccion
%   Control; si no, recalculadas con sim.control_metrics desde
%   results_complete.mat y las salidas de HYDRUS archivadas. No simula nada.
run_dir = char(run_dir);
nombre  = regexp(run_dir, '[^\\/]+$', 'match', 'once');   % el ultimo tramo, con sus puntos
f_sum = fullfile(run_dir, 'results_summary.mat');
f_com = fullfile(run_dir, 'results_complete.mat');

S = [];
if isfile(f_sum)
    W = load(f_sum, 'summary');
    if isfield(W, 'summary') && isfield(W.summary, 'metrics') && isfield(W.summary.metrics, 'control')
        S  = W.summary.metrics.control;
        Cs = W.summary.config.Cs;
        Cf = W.summary.config.Cf;
        n_plan = W.summary.metrics.run.n_days_planificados;
        run_id = string(W.summary.metrics.run.run_id);
        fuente = "archived";
    end
end
if isempty(S)
    assert(isfile(f_com), 'sim_riego:tabulate', ...
           ['La carpeta %s no tiene results_summary.mat con summary.metrics.control ni ' ...
            'results_complete.mat: no es una corrida cerrada por sim.finalize.'], run_dir);
    % Solo las variables que el fichero trae: un archivo antiguo no avisa.
    vars = intersect({'results', 'Cs', 'Ch', 'Cf'}, who('-file', f_com));
    R = load(f_com, vars{:});
    completo = isfield(R, 'results') && isfield(R, 'Cs') && ...
               isfield(R.results, 'hydrus') && isfield(R.results.hydrus, 'balance') && ...
               isfield(R.results, 'meta') && isfield(R.results.meta, 'n_days');
    assert(completo, 'sim_riego:tabulate', ...
           ['results_complete.mat de %s no contiene results (con hydrus.balance y ' ...
            'meta.n_days) y Cs: no se pueden rehacer sus metricas.'], run_dir);
    Ch = [];  Cf = [];
    if isfield(R, 'Ch'); Ch = R.Ch; end
    if isfield(R, 'Cf'); Cf = R.Cf; end
    % Dias completados: el balance solo se archiva si HYDRUS corrio, y son un
    % prefijo 1..n (sim.compute_metrics cuenta igual).
    n = nnz(~cellfun(@isempty, R.results.hydrus.balance));
    S  = sim.control_metrics(R.Cs, R.results, n, Ch, Cf, run_dir);
    Cs = R.Cs;
    n_plan = R.results.meta.n_days;
    run_id = string(nombre);
    if isfield(R.results.meta, 'run_id'); run_id = string(R.results.meta.run_id); end
    fuente = "recomputed";
end

% Lo que identifica a la corrida sin ser un resultado, como lo guarda
% measure_control_effect.m en cada brazo.
S.nombre  = string(nombre);
S.run_id  = run_id;
S.run_dir = string(run_dir);
S.feedback_mode = local_texto(Cs, 'feedback_mode');
S.meta = struct('controlador', Cs.controlador, 'coef_season', "", 'opciones', {{}}, ...
                'fc_method', "", 'theta_fc', NaN);
if isstruct(Cf)
    S.meta.fc_method = local_texto(Cf, 'fc_method');
    if isfield(Cf, 'theta_fc'); S.meta.theta_fc = Cf.theta_fc; end
end
if isfield(Cs, 'estimator') && isfield(Cs.estimator, 'meta') && isfield(Cs.estimator.meta, 'season')
    S.meta.coef_season = string(Cs.estimator.meta.season);
end
% El plug-in solo se anota cuando gobierna el lazo: en los demas modos la
% reconstruccion es un diagnostico pasivo. El juego de coeficientes es el que
% usa sim.run_reserve_model para ese mapa: a y b para affine, zr5 para
% affine_zr_slope.
S.modelo = "-";
if S.feedback_mode == "sensor_estimator" && isfield(Cs, 'estimator')
    S.modelo = local_texto(Cs.estimator, 'model');
    switch S.modelo
        case "affine"
            S.coef = struct('a', local_numero(Cs.estimator, 'a'), 'b', local_numero(Cs.estimator, 'b'));
        case "affine_zr_slope"
            S.coef = local_campo(Cs.estimator, 'zr5');
        otherwise
            S.coef = [];
    end
end
S.caso = "case not recorded";
if isfield(Cs, 'crop')
    S.caso = sprintf("%s, %s, sowing %s", local_texto(Cs.crop, 'name'), ...
                     local_texto(Cs.crop, 'location'), local_texto(Cs.crop, 'planting_date'));
end
S.fuente = fuente;
S.n_dias_planificados = n_plan;
S.test_mode = isfield(Cs, 'test_mode') && isfield(Cs.test_mode, 'enabled') && logical(Cs.test_mode.enabled);
S.git = local_git(run_dir);
end


function L = local_identidad(S)
%LOCAL_IDENTIDAD  El bloque de cabecera de una corrida: lo que la identifica.
L = strings(0,1);
primera = sprintf("%s  %s", S.nombre, S.run_dir);
if S.run_id ~= S.nombre
    primera = primera + sprintf("  (run_id %s)", S.run_id);
end
L(end+1) = primera;
if S.n_dias == S.n_dias_planificados
    dias = sprintf("%d of %d days", S.n_dias, S.n_dias_planificados);
else
    dias = sprintf("INTERRUPTED: %d of %d days", S.n_dias, S.n_dias_planificados);
end
L(end+1) = sprintf("  code: commit %s%s | %s | %s | rainfall %.1f mm", ...
                   S.git.corto, S.git.marca, S.caso, dias, S.lluvia_mm);
c = S.meta.controlador;
ctrl = local_texto(c, 'tipo');
if isfield(c, 'reposicion_factor'); ctrl = ctrl + sprintf(" (refill %.2f)", c.reposicion_factor); end
if startsWith(ctrl, "forecast_rh")
    ctrl = ctrl + sprintf(", trigger %s, rainfall credit %s, forecast %s", ...
                          local_texto(c, 'disparo'), local_texto(c, 'credito_lluvia'), local_texto(c, 'fuente_prevision'));
end
if isfield(c, 'variable') && string(c.variable) ~= "R"
    ctrl = ctrl + sprintf(", on %s at %s", string(c.variable), local_texto(c, 'sensor_id'));
end
temporada = S.meta.coef_season;
if strlength(temporada) == 0; temporada = "not recorded"; end
if S.modelo == "-"
    mapa = "soft-sensor map not in the loop";
elseif S.modelo == "affine" && isstruct(S.coef)
    mapa = sprintf("soft-sensor map affine (a = %.5f, b = %.5f; coefficients of %s)", ...
                   S.coef.a, S.coef.b, temporada);
else
    mapa = sprintf("soft-sensor map %s (coefficients of %s)", S.modelo, temporada);
end
L(end+1) = sprintf("  feedback_mode %s | controller %s | %s", S.feedback_mode, ctrl, mapa);
if S.fuente == "archived"
    L(end+1) = "  metrics: archived with the run (results_summary.mat, summary.metrics.control)";
else
    L(end+1) = sprintf("  metrics: recomputed from results_complete.mat and daily_outputs/ (sim.control_metrics over the %d days completed)", S.n_dias);
end
if S.test_mode
    L(end+1) = "  TEST MODE (synthetic weather): numbers NOT reportable";
end
L = L(:);
end


function g = local_git(run_dir)
%LOCAL_GIT  El commit con que corrio la corrida, de config_used/config.mat.
g = struct('corto', "not recorded", 'marca', "");
f = fullfile(run_dir, 'config_used', 'config.mat');
if ~isfile(f); return; end
% Solo si el fichero trae la variable: un archivo antiguo sin git no avisa.
if ~any(strcmp(who('-file', f), 'git')); return; end
W = load(f, 'git');
if isfield(W.git, 'corto')
    g.corto = string(W.git.corto);
    if isfield(W.git, 'sucio') && W.git.sucio; g.marca = " (uncommitted changes)"; end
end
end


function t = local_texto(S, campo)
%LOCAL_TEXTO  Un campo de texto, o "not recorded" si el archivo no lo trae.
if isstruct(S) && isfield(S, campo); t = string(S.(campo)); else; t = "not recorded"; end
end

function v = local_numero(S, campo)
%LOCAL_NUMERO  Un campo numerico, o NaN si el archivo no lo trae.
if isstruct(S) && isfield(S, campo); v = S.(campo); else; v = NaN; end
end

function v = local_campo(S, campo)
%LOCAL_CAMPO  Un campo cualquiera, o [] si el archivo no lo trae.
if isstruct(S) && isfield(S, campo); v = S.(campo); else; v = []; end
end
