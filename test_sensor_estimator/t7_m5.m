% t7_m5.m - the reconstruction plug-in "affine_zr_slope" (M5) is wired as declared
%
%   M5 is theta_bar = (a + c*Zr)*theta_s + b. The test checks the wiring, not
%   the fit, so it uses test mode and coefficients written here, not the
%   library, under sensor feedback (the reconstruction is fed back, so any
%   difference would also change the trajectory):
%     t7a  M5 with c = 0 gives the same season, bit for bit, as "affine" with (a, b);
%     t7b  M5 with c ~= 0 differs from "affine": the Zr term does act;
%     t7c  M5 without its coefficients stops with sim_riego:estimador.
%   test_mode on purpose: the synthetic weather does not matter for wiring.
%   No figure from here is reportable.

addpath(fileparts(fileparts(mfilename('fullpath'))));

A = 0.85;  B = 0.03;  C = 0.40;   % [-], [m3/m3], [1/m]

R5   = local_run("affine_zr_slope", struct('a', A, 'b', B, 'c', C));
R5c0 = local_run("affine_zr_slope", struct('a', A, 'b', B, 'c', 0));
R1   = local_run("affine",          struct('a', A, 'b', B));

assert(all(isfinite(R5.est)), 't7: R_sensor_est de M5 tiene no-finitos');
assert(isequal(R5c0.est, R1.est) && isequal(R5c0.R, R1.R), ...
    't7a: M5 con c = 0 no coincide bit a bit con affine');
assert(max(abs(R5.est - R1.est)) > 1e-6, 't7b: el termino en Zr de M5 no actua');

fallo = false;
try
    local_run("affine_zr_slope", []);
catch err
    fallo = strcmp(err.identifier, 'sim_riego:estimador');
end
assert(fallo, 't7c: M5 sin coeficientes no se rechaza con sim_riego:estimador');

fprintf('T7 PASS (M5 = affine con c = 0, bit a bit; max|M5 - affine| = %.3f mm)\n', ...
    max(abs(R5.est - R1.est)));


function out = local_run(modelo, p)
%LOCAL_RUN Four test-mode days under sensor feedback with the given plug-in.
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2023", "pulse", ...
                          "feedback_mode", "sensor_estimator", "test_mode", true, "test_days", 4);
Cs.estimator.model = modelo;
if isfield(Cs.estimator, 'zr5'); Cs.estimator = rmfield(Cs.estimator, 'zr5'); end
switch modelo
    case "affine"
        Cs.estimator.a = p.a;  Cs.estimator.b = p.b;
    case "affine_zr_slope"
        if ~isempty(p)
            Cs.estimator.zr5 = p;
        end
end
[run_id, ~, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
[cl, n_days] = sim.load_and_prepare_climate(Cs, Cf);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
state = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);
state = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);
for k = 1:n_days
    [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
    [day, results] = sim.run_controller(k, Cs, Cf, day, state, results);
    [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
    [state, results] = sim.run_sensing(k, Cs, day, state, results);
    [day, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results); %#ok<ASGLU>
end
out.est = results.FAO56.R_sensor_est(:);
out.R   = results.FAO56.R_daily(:);
end
