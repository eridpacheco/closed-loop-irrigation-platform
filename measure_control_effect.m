%% MEASURE_CONTROL_EFFECT
%  Measures what the richness of the feedback does to the CONTROL.
%
%  The soft sensor's RECONSTRUCTION error of the reserve is not a control
%  result: a reconstruction can be worse and still irrigate better, or the other
%  way round. This script runs the same season under different sources of
%  feedback and compares what actually judges an irrigation controller: water
%  applied, crop stress, deep percolation and efficiency.
%
%  Configurations - same controller, weather, soil and crop throughout; the
%  only thing that changes is where the controlled variable comes from:
%
%    open_loop          FAO-56 plant model in open loop, no measurement
%    sensor uncalibrated  virtual sensor with the identity map (a=1, b=0)
%    sensor affine      virtual sensor with the calibrated affine map
%    sensor affine_zr_slope  virtual sensor with the map whose slope depends on
%                       rooting depth (M5)
%    hydrus_state       the reference plant's full profile, the upper bound
%
%  Reconstruction metric: the error of the variable the controller CONSUMES
%  when it decides, that is, the previous day's END-OF-DAY reconstruction
%  against the reserve integrated from the reference plant. Not the error of
%  the propagated FAO trajectory, which the hourly balance damps and which is
%  in any case not comparable across modes.
%
%  Outputs: a table on screen and a folder results/control_effect_<id>/ holding
%  the text report and the data as .mat. Each arm's metrics are
%  sim.control_metrics, the same code that writes the Control section of every
%  run's metrics.txt, so this script only tabulates: water applied, drainage,
%  the transpiration deficit and its split into the wet and dry sides of
%  Feddes (hydrus.split_uptake_deficit), the probe readings rejected and the
%  daily series behind them. The .mat also carries the simulator commit
%  (control_effect.git) and, for a forecast controller, each arm's archived
%  plan (metricas{i}.plan). Under metricas{i}.meta go the controller settings
%  the arm ran with and the season of the soft-sensor coefficients its run
%  loaded.

%% --- Caso y opciones (editar aqui) ---
% Ambas variables se respetan si ya existen en el workspace, para poder repetir
% la medida en otra temporada sin editar el fichero.
if ~exist('caso', 'var')
    caso = struct('ubicacion',   "sevilla_bioalverde", ...
                  'cultivo',     "lechuga", ...
                  'siembra',     "01-04-2024", ...
                  'controlador', "pulse");
end

% Corrida de humo: 3 dias por configuracion para comprobar que el script corre.
% ATENCION: test_mode SUSTITUYE el clima por series sinteticas constantes, asi
% que ninguna cifra de una corrida de humo es reportable.
if ~exist('smoke', 'var')
    smoke = false;
end

%% --- Preparacion ---
root = fileparts(which('measure_control_effect'));
if isempty(root); root = pwd; end
addpath(root);

% El fichero de coeficientes se REGENERA al calibrar, pero MATLAB conserva en
% memoria la version ya compilada: sin refrescar se usarian los antiguos.
clear functions;  %#ok<CLFUNC>
rehash;
% La biblioteca guarda un juego por regimen (cultivo + mes de siembra): se pide
% el del caso que se mide, y se declara si ha habido que recurrir a otro.
mes_caso = month(datetime(caso.siembra, 'InputFormat', 'dd-MM-yyyy'));
[a_cal, b_cal, meta_cal, cal_propia] = cfg.pick_estimator_coeffs(caso.cultivo, mes_caso);

if smoke
    aviso = ' [SMOKE RUN: synthetic weather, NOT reportable]';
else
    aviso = '';
end
fprintf('\n=== Effect of feedback on control ===\n');
fprintf('Case: %s, %s, sowing %s, controller %s%s\n', caso.ubicacion, ...
        caso.cultivo, caso.siembra, caso.controlador, aviso);
fprintf('Coefficients calibrated on: %s (a=%.5f, b=%.5f)\n', ...
        string(meta_cal.season), a_cal, b_cal);
if cal_propia
    fprintf('  set matched to the regime (same crop and sowing month)\n\n');
else
    fprintf(['  WARNING: set from ANOTHER regime. The comparison also measures ' ...
             'the transfer\n  of the coefficients, not feedback alone.\n\n']);
end

%% --- Configuraciones a comparar ---
% Por defecto se comparan las cinco fuentes de la variable controlada. La lista
% se puede sustituir desde el workspace con `configs` para comparar cualquier
% otra cosa bajo la misma temporada y las mismas metricas — por ejemplo un
% barrido de un parametro del controlador. Cada elemento necesita:
%   .nombre        etiqueta para el informe
%   .feedback_mode "open_loop" | "sensor_estimator" | "hydrus_state"
%   .ajuste        funcion Cs -> Cs que aplica lo que distingue a esa corrida
%   .controlador   (opcional) controlador de ESE brazo; vacio o ausente, el del
%                  caso. Con el, cada brazo pasa por cfg.config con su propio
%                  controlador, en vez de declararse con uno y devolverse a otro
%                  dentro de `ajuste`.
%   .opciones      (opcional) pares nombre-valor que se anaden a la llamada a
%                  cfg.config de ESE brazo, para lo que se deriva dentro de
%                  cfg.config y un `ajuste` posterior no alcanzaria (p. ej. la
%                  capacidad de campo). Se archivan en metricas{i}.meta.
% La variable opcional `etiqueta` (texto) se archiva con la medida: dice a que
% bloque de una tanda pertenece.
if exist('configs', 'var') && ~isempty(configs)
    C = configs;
    if ~isfield(C, 'controlador'); [C.controlador] = deal(""); end
    if ~isfield(C, 'opciones'); [C.opciones] = deal({}); end
else
    C = struct('nombre', {}, 'feedback_mode', {}, 'ajuste', {}, 'controlador', {}, 'opciones', {});

    C(1).nombre        = 'open_loop';
    C(1).feedback_mode = "open_loop";
    C(1).ajuste        = @(Cs) Cs;

    C(2).nombre        = 'uncalibrated sensor';
    C(2).feedback_mode = "sensor_estimator";
    C(2).ajuste        = @local_identidad;

    C(3).nombre        = 'sensor affine';
    C(3).feedback_mode = "sensor_estimator";
    C(3).ajuste        = @(Cs) local_modelo(Cs, "affine");

    C(4).nombre        = 'sensor affine_zr_slope';
    C(4).feedback_mode = "sensor_estimator";
    C(4).ajuste        = @(Cs) local_modelo(Cs, "affine_zr_slope");

    C(5).nombre        = 'hydrus_state';
    C(5).feedback_mode = "hydrus_state";
    C(5).ajuste        = @(Cs) Cs;
end

%% --- Corridas ---
M = cell(numel(C), 1);
for i = 1:numel(C)
    fprintf('--- [%d/%d] %s ---\n', i, numel(C), C(i).nombre);
    t0 = tic;
    caso_i = caso;
    if ~isempty(C(i).controlador) && strlength(string(C(i).controlador)) > 0
        caso_i.controlador = string(C(i).controlador);
    end
    M{i} = local_correr_temporada(caso_i, C(i).feedback_mode, C(i).ajuste, smoke, C(i).opciones);
    M{i}.nombre  = C(i).nombre;
    M{i}.runtime = toc(t0);
    fprintf('    %d days in %.0f s  |  irrigation %.1f mm in %d events\n\n', ...
            M{i}.n_dias, M{i}.runtime, M{i}.riego_mm, M{i}.n_eventos);
end

%% --- Informe ---
% El .mat se compone ANTES de escribir el informe y este se redacta a partir de
% aquel, no de las variables sueltas: asi el fichero archivado contiene todo lo
% que el informe necesita y `utils.report_control_effect` puede rehacerlo mas
% tarde sin repetir las simulaciones.
control_effect = struct('caso', caso, 'calibration_meta', meta_cal, ...
                        'smoke', smoke, 'metricas', {M});
if exist('etiqueta', 'var') && strlength(string(etiqueta)) > 0
    control_effect.etiqueta = string(etiqueta);
end
% El commit con que se corrio la tanda, preguntado al terminar. Si alguien
% confirma cambios mientras corre, el commit de cada brazo, que queda en su
% config_used/config.mat, lo delata.
control_effect.git = utils.git_commit(root);

texto = utils.report_control_effect(control_effect);
fprintf('%s', texto);

out_dir = fullfile(root, 'results', ['control_effect_' datestr(now,'yyyymmdd_HHMMSS')]);
mkdir(out_dir);
fid = fopen(fullfile(out_dir, 'control_effect.txt'), 'w');
if fid > 0; fprintf(fid, '%s', texto); fclose(fid); end
save(fullfile(out_dir, 'control_effect.mat'), 'control_effect');
fprintf('\nReport and data in: %s\n', out_dir);


%% ================== funciones locales ==================

function Cs = local_identidad(Cs)
%LOCAL_IDENTIDAD Sensor sin calibrar: se supone que la lectura puntual ES la
%   media de la zona radicular. Es la referencia contra la que se mide lo que
%   aporta calibrar.
Cs.estimator.model = "affine";
Cs.estimator.a     = 1.0;
Cs.estimator.b     = 0.0;
end

function Cs = local_modelo(Cs, nombre)
%LOCAL_MODELO Selecciona el plug-in de reconstruccion con los coeficientes ya
%   cargados por cfg.config.
Cs.estimator.model = nombre;
campo = struct('affine_zr_slope', 'zr5');
if isfield(campo, nombre)
    assert(isfield(Cs.estimator, campo.(nombre)), 'sim_riego:control', ...
        ['Los coeficientes no incluyen el modelo %s. Vuelva a ejecutar ' ...
         'calibrate_sensor_estimator.m.'], nombre);
end
end

function S = local_correr_temporada(caso, feedback_mode, ajuste, smoke, opciones_brazo)
%LOCAL_CORRER_TEMPORADA Corre una temporada completa y devuelve sus metricas.
%   Replica el bucle diario de main.m: aqui hace falta control sobre la
%   configuracion de cada corrida y sobre lo que se recoge dia a dia.

% Cerrar el log de la corrida anterior para no acumular ficheros abiertos, y
% dejar el identificador en la salida estandar: cfg.config escribe en el log
% ANTES de que setup_environment abra el de esta corrida.
global fid_log %#ok<GVMIS>
if ~isempty(fid_log) && fid_log > 2
    fclose(fid_log);
end
fid_log = 1;

if nargin < 5; opciones_brazo = {}; end
opciones = {"forcing_mode", "climate", "feedback_mode", feedback_mode};
if smoke
    opciones = [opciones, {"test_mode", true, "test_days", 3}];
end
opciones = [opciones, opciones_brazo];
[Cs, Ch, Cf] = cfg.config(caso.ubicacion, caso.cultivo, caso.siembra, ...
                          caso.controlador, opciones{:});
Cs = ajuste(Cs);

[run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
[cl, n_days]      = sim.load_and_prepare_climate(Cs, Cf);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
state   = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);
state   = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);

n_done = 0;
for k = 1:n_days
    fprintf('\r    Day %3d / %d', k, n_days);
    [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);

    % El valor sobre el que decide el controlador queda en results.control.y
    % (sim.run_controller), de donde lo lee sim.control_metrics.
    [day, results] = sim.run_controller(k, Cs, Cf, day, state, results);
    [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
    if ~state.simulation_ok; break; end
    [state, results] = sim.run_sensing(k, Cs, day, state, results);
    [day, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results); %#ok<ASGLU>

    n_done = k;
end
fprintf('\n');

if ~smoke
    assert(n_done == n_days, 'sim_riego:control', ...
        ['La temporada se interrumpio en el dia %d de %d. Ninguna metrica de ' ...
         'una temporada incompleta es comparable con las demas.'], n_done, n_days);
end

% Las metricas del brazo salen del archivo de la corrida con el mismo codigo
% que escribe el metrics.txt de cualquier corrida: una sola implementacion.
S = sim.control_metrics(Cs, results, n_done, Ch, Cf, run_dir);
S.run_id  = run_id;
S.run_dir = run_dir;
S.feedback_mode = feedback_mode;
% Lo que identifica al brazo sin ser un resultado: el controlador tal como
% corrio y la temporada de los coeficientes de la sonda que cargo ESTA corrida
% (el commit no delata una cache de funciones caducada; esto si). Va bajo
% `meta`, que compare_runs no recorre, para que dos brazos con controladores
% distintos puedan seguir comparandose campo a campo.
S.meta = struct('controlador', Cs.controlador, 'coef_season', "", ...
                'opciones', {opciones_brazo}, 'fc_method', string(Cf.fc_method), ...
                'theta_fc', Cf.theta_fc);
if isfield(Cs, 'estimator') && isfield(Cs.estimator, 'meta') && isfield(Cs.estimator.meta, 'season')
    S.meta.coef_season = string(Cs.estimator.meta.season);
end
% El plan del controlador con prevision. Este script no llama a sim.finalize,
% asi que sin esto se perderia al terminar la temporada.
if isfield(results, 'plan')
    S.plan = results.plan;
end
% El plug-in solo se anota cuando de verdad gobierna el lazo: en open_loop y en
% hydrus_state la reconstruccion se calcula igual, pero como diagnostico pasivo,
% y registrarla como "el modelo de la corrida" induciria a error al leer el .mat.
S.modelo = "-";
if feedback_mode == "sensor_estimator" && isfield(Cs, 'estimator')
    S.modelo = string(Cs.estimator.model);
    S.coef   = struct('a', Cs.estimator.a, 'b', Cs.estimator.b);
end
end

