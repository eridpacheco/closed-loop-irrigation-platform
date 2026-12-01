% t2_config.m - checks the dedicated sensor and the soft-sensor configuration
addpath(fileparts(fileparts(mfilename('fullpath'))));

[Cs, ~, ~] = cfg.config("sevilla_bioalverde", "lechuga", "01-11-2022", "pulse", ...
                        "feedback_mode", "sensor_estimator", ...
                        "test_mode", true, "test_days", 2);

ids = string({Cs.sensors.ID});
j = find(ids == "S_{est}", 1);
assert(~isempty(j), 't2a: falta el sensor dedicado S_{est}');
assert(abs(Cs.sensors(j).Depth_cm - 15) < 1e-9, 't2b: profundidad != 15 cm');
assert(abs(Cs.sensors(j).Range_cm - 7) < 1e-9, 't2b: ventana != 7 cm');

assert(isfield(Cs,'estimator'), 't2c: falta Cs.estimator');
assert(Cs.estimator.sensor_id == "S_{est}", 't2d: sensor_id incorrecto');
assert(isfinite(Cs.estimator.a) && isfinite(Cs.estimator.b), 't2e: (a,b) no finitos');

fprintf('T2 PASS (a=%.4f, b=%.4f)\n', Cs.estimator.a, Cs.estimator.b);
