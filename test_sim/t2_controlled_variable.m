%% T2_CONTROLLED_VARIABLE
%  The controller slot receives the controlled variable declared in
%  Cs.controlador.variable, from the source feedback_mode admits. Real weather
%  (lettuce, sevilla_bioalverde, 01-04-2022), six days per arm: the season is
%  cut after the climate is loaded, as main.m would run it, never with
%  test_mode, whose synthetic weather is not a season.
%
%  Four arms, all with the manual controller, which ignores the variable, so
%  the check is on what the slot DELIVERS:
%    theta at the soft-sensor probe S_{est}   under sensor_estimator
%    h at a pressure probe T_{12cm}           under sensor_estimator
%    h at T_{12cm}                            under hydrus_state
%    theta at S_{est}                         under hydrus_state
%  Passes when results.control.y is NaN on day 1 (no day has closed yet) and,
%  on every later day, equals the previous day's closing value from the right
%  source: the probe's last hourly reading, or the reference-plant profile
%  interpolated at the probe depth, computed here independently. Then four
%  configurations that must be refused at start-up: open_loop with theta, pulse
%  with h, h without sensor_id, and h on a water-content probe.
%
%  Each arm leaves results/<run_id>/t2_results.mat (results and Cs), so the
%  values checked here can be read back without re-running.

t2_root = fileparts(fileparts(mfilename('fullpath')));
addpath(t2_root);
n_dias = 6;
brazos = struct('variable', {"theta", "h", "h", "theta"}, ...
                'modo', {"sensor_estimator", "sensor_estimator", "hydrus_state", "hydrus_state"});

for b = 1:numel(brazos)
    [Cs, Ch, Cf] = local_caso("manual", brazos(b).modo);
    Cs.controlador.variable  = brazos(b).variable;
    Cs.controlador.sensor_id = local_sonda(brazos(b).variable);
    r = local_correr(Cs, Ch, Cf, n_dias);
    y = r.results.control.y;
    assert(isnan(y(1)), 'sim_riego:test', 'Brazo %d: el dia 1 recibe un valor sin cierre previo.', b);
    assert(all(isfinite(y(2:end))), 'sim_riego:test', 'Brazo %d: faltan valores.', b);
    j = find(string({Cs.sensors.ID}) == Cs.controlador.sensor_id, 1);
    for k = 2:n_dias
        if brazos(b).modo == "sensor_estimator"
            sd = r.results.hydrus.sensors{k-1};
            esperado = sd(string({sd.ID}) == Cs.controlador.sensor_id).values(end);
        else
            p = r.results.hydrus.profiles(k-1);
            if brazos(b).variable == "theta"; col = p.theta(:); else; col = p.h(:); end
            [zz, orden] = sort(-p.z_cm(:));
            esperado = interp1(zz, col(orden), Cs.sensors(j).Depth_cm, 'linear');
        end
        assert(abs(y(k) - esperado) <= 1e-12 * max(1, abs(esperado)), 'sim_riego:test', ...
            'Brazo %d, dia %d: y = %.12g, se esperaba %.12g.', b, k, y(k), esperado);
    end
    assert(r.results.control.variable.name == brazos(b).variable, 'sim_riego:test', ...
        'Brazo %d: la variable archivada no es la declarada.', b);
    fprintf('  brazo %d (%s, %s): %d dias correctos, y = %s [%s], carpeta %s\n', b, ...
        brazos(b).variable, brazos(b).modo, n_dias - 1, mat2str(y', 5), ...
        r.results.control.variable.units, r.run_dir);
    pause(1.1);   % run_id tiene resolucion de un segundo
end

% --- configuraciones que deben rechazarse al arrancar
[Cs, ~, ~] = local_caso("manual", "open_loop");
Cs.controlador.variable = "theta";  Cs.controlador.sensor_id = "S_{est}";
local_espera_error(@() control.variable_spec(Cs));
[Cs, ~, ~] = local_caso("pulse", "sensor_estimator");
Cs.controlador.variable = "h";  Cs.controlador.sensor_id = "T_{12cm}";
local_espera_error(@() control.variable_spec(Cs));
[Cs, ~, ~] = local_caso("manual", "sensor_estimator");
Cs.controlador.variable = "h";  Cs.controlador.sensor_id = "";
local_espera_error(@() control.variable_spec(Cs));
[Cs, ~, ~] = local_caso("manual", "sensor_estimator");
Cs.controlador.variable = "h";  Cs.controlador.sensor_id = "S_{est}";
local_espera_error(@() control.variable_spec(Cs));

fprintf('t2_controlled_variable: PASA (4 brazos, 4 rechazos)\n');


function [Cs, Ch, Cf] = local_caso(controlador, modo)
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", controlador, ...
                          "forcing_mode", "climate", "feedback_mode", modo, ...
                          "test_mode", false);
n = numel(Cs.sensors) + 1;           % sonda de presion (tensiometro) a 12 cm
Cs.sensors(n).ID       = "T_{12cm}";
Cs.sensors(n).Depth_cm = 12;
Cs.sensors(n).Range_cm = [];
Cs.sensors(n).Type     = "h";
end

function id = local_sonda(variable)
if variable == "theta"; id = "S_{est}"; else; id = "T_{12cm}"; end
end

function r = local_correr(Cs, Ch, Cf, n_dias)
%LOCAL_CORRER  The stages of main.m, with the season cut after loading the climate.
global fid_log %#ok<GVMIS>
[run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
cierre = onCleanup(@local_cerrar_log); %#ok<NASGU>
[cl, n_days] = sim.load_and_prepare_climate(Cs, Cf);
n_days = min(n_dias, n_days);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
state = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);
state = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);
for k = 1:n_days
    [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
    [day, results] = sim.run_controller(k, Cs, Cf, day, state, results);
    [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
    assert(state.simulation_ok, 'sim_riego:test', 'HYDRUS no convergio el dia %d.', k);
    [state, results] = sim.run_sensing(k, Cs, day, state, results);
    [~, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results);
end
% El archivo de la corrida es la evidencia: sin sim.finalize (figuras de una
% temporada de seis dias), results y la configuracion se guardan aqui.
save(fullfile(run_dir, 't2_results.mat'), 'results', 'Cs');
r = struct('results', results, 'run_dir', run_dir);
end

function local_cerrar_log()
global fid_log %#ok<GVMIS>
if ~isempty(fid_log) && fid_log > 2; fclose(fid_log); end
fid_log = 1;
end

function local_espera_error(f)
try
    f();
catch err
    assert(strcmp(err.identifier, 'sim_riego:variable'), 'sim_riego:test', ...
        'Error con identificador inesperado: %s (%s)', err.identifier, err.message);
    return;
end
error('sim_riego:test', 'Se esperaba un error sim_riego:variable.');
end
