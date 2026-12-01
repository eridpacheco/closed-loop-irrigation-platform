% t3_plumbing.m - checks that state.theta_sensor_eod is filled in by the loop
addpath(fileparts(fileparts(mfilename('fullpath'))));

[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-11-2022", "pulse", ...
                          "feedback_mode", "open_loop", "test_mode", true, "test_days", 2);
[run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
[cl, n_days] = sim.load_and_prepare_climate(Cs, Cf);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
state = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);

assert(isfield(state,'theta_sensor_eod'), 't3a: init_state no crea theta_sensor_eod');
assert(isnan(state.theta_sensor_eod), 't3b: valor inicial debe ser NaN');

state = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);
k = 1;
[day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
day = sim.run_controller(k, Cs, Cf, day, state);
[day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
[state, results] = sim.run_sensing(k, Cs, day, state, results);

v = state.theta_sensor_eod;
assert(isfinite(v) && v > 0 && v < 0.6, 't3c: lectura fin de dia fuera de rango (%.4f)', v);
assert(results.FAO56.sensor_rechazo(k) == 0, ...
       't3d: una lectura buena deberia quedar anotada como aceptada (motivo 0), y vale %g', ...
       results.FAO56.sensor_rechazo(k));
assert(isfinite(state.theta_sensor_hist(end)) && state.theta_sensor_hist(end) == v, ...
       't3e: la lectura aceptada deberia entrar en el historial de sonda pegada');
fprintf('T3 PASS (theta_sensor_eod=%.4f, aceptada)\n', v);

% --- Control de plausibilidad de la sonda -----------------------------------
% Los tres rechazos se fuerzan sobre el MISMO dia ya simulado, manipulando la
% lectura o el historial: no hace falta otra temporada, y asi la prueba no
% depende de que el clima sintetico produzca un fallo de sonda.
V = Cs.estimator.validez;
assert(V.activo && V.theta_max < 1, 't3f: cfg.config no dejo los umbrales de validez');

% (1) fuera del rango fisico: se falsea el perfil para que la sonda lea saturado.
day_mal = day;
day_mal.theta_hourly = day.theta_hourly * 0 + (V.theta_max + 0.05);
[st1, res1] = sim.run_sensing(k, Cs, day_mal, state, results);
assert(isnan(st1.theta_sensor_eod) && res1.FAO56.sensor_rechazo(k) == 1, ...
       't3g: una lectura fuera del rango fisico deberia rechazarse con motivo 1');

% (2) sonda pegada: el historial repite el valor de hoy.
st_peg = state;
st_peg.theta_sensor_hist = repmat(v, numel(state.theta_sensor_hist), 1);
[st2, res2] = sim.run_sensing(k, Cs, day, st_peg, results);
assert(isnan(st2.theta_sensor_eod) && res2.FAO56.sensor_rechazo(k) == 2, ...
       't3h: %d dias con la misma lectura deberian rechazarse con motivo 2', V.dias_pegada);

% (3) salto horario imposible: se mete un escalon en una hora del perfil.
day_salto = day;
day_salto.theta_hourly(:, 12) = min(V.theta_max, day.theta_hourly(:, 12) + 2*V.salto_max_h);
[st3, res3] = sim.run_sensing(k, Cs, day_salto, state, results); %#ok<ASGLU>
assert(res3.FAO56.sensor_rechazo(k) == 3 && isnan(st3.theta_sensor_eod), ...
       't3i: un salto horario mayor que %.3f deberia rechazarse con motivo 3', V.salto_max_h);

% (4) con el control desactivado, la misma lectura mala pasa: el control es
% desactivable.
Cs_off = Cs;  Cs_off.estimator.validez.activo = false;
[st4, res4] = sim.run_sensing(k, Cs_off, day_mal, state, results);
assert(isfinite(st4.theta_sensor_eod) && isnan(res4.FAO56.sensor_rechazo(k)), ...
       't3j: con validez.activo = false no deberia evaluarse ni rechazarse nada');

fprintf('T3 OK: rechazos por rango (1), sonda pegada (2) y salto horario (3); desactivable.\n');
