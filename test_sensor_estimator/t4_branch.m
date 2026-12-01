% t4_branch.m - the sensor_estimator branch runs and produces a finite R_est
% that differs from open_loop
addpath(fileparts(fileparts(mfilename('fullpath'))));

R_ol = local_run("open_loop");
R_se = local_run("sensor_estimator");

assert(all(isfinite(R_se)), 't4a: R_sensor_est tiene no-finitos');
assert(max(abs(R_se - R_ol)) > 1e-6, 't4b: sensor_estimator no cambia la reserva vs open_loop');
fprintf('T4 PASS (max|dR|=%.3f mm)\n', max(abs(R_se - R_ol)));

function Rdaily = local_run(fb)
    [Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-11-2022", "pulse", ...
                              "feedback_mode", fb, "test_mode", true, "test_days", 3);
    [run_id, ~, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
    [cl, n_days] = sim.load_and_prepare_climate(Cs, Cf);
    [crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
    results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
    state = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);
    state = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);
    for k = 1:n_days
        [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
        day = sim.run_controller(k, Cs, Cf, day, state);
        [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
        [state, results] = sim.run_sensing(k, Cs, day, state, results);
        [day, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results);
    end
    Rdaily = results.FAO56.R_daily(:);
end
