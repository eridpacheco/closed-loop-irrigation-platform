%% run_arm.m -- One of the runs of Section 6, through the route of main.m
% Each arm is written below in full: the controller, the feedback mode and every setting that
% defines it, so that a later change of a default of +cfg/config_controlador.m cannot change an
% arm in silence. check_arms.m compares each run with the archived run of the same arm.
%
%   A0  pulse, open loop                       01-04-2022
%   A1  forecast_rh, open loop                 01-04-2022
%   A2  pulse, virtual sensor and map M1       01-04-2022
%   A3  pulse, virtual sensor and map M2       01-04-2022
%   A4  pulse, full state                      01-04-2022
%   A5  pulse, open loop                       01-11-2023
%
% All six: lettuce in sevilla_bioalverde, drip, real weather, refill factor 1.0, the FAO-56
% depletion fraction p as the threshold. A1: rainfall credit from the plant model, TIGGE
% forecast (control member), horizon of 3 days, "cierre" trigger. M1 is the map "affine" and
% M2 the map "affine_zr_slope", both with the coefficients cfg.config selects from the library.
%
% Set arm = 0..5 in the workspace. Appends "A<arm> <run_id>" to results/section6_runs.txt,
% or to the file named by `registro` if it is set in the workspace: a re-run that only checks
% reproducibility must not become the run check_arms.m reads as the arm's. Run each arm in its
% own MATLAB process, as the README of this folder says: in a shared session `registro` stays
% set for the arms that follow.

assert(exist('arm', 'var') && isscalar(arm) && any(arm == 0:5), 'run_arm:arm', ...
    'Set arm = 0..5 in the workspace.');
A = local_arm(arm);
fprintf('=== A%d: %s (%s, %s), %s\n', arm, A.nombre, A.controlador, A.feedback_mode, A.siembra);

[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", A.siembra, A.controlador, ...
                          "forcing_mode", "climate", "feedback_mode", A.feedback_mode);
Cs = A.ajuste(Cs);

[run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
[cl, n_days] = sim.load_and_prepare_climate(Cs, Cf);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
state = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);
state = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);
for k = 1:n_days
    [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
    [day, results] = sim.run_controller(k, Cs, Cf, day, state, results);
    [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
    assert(state.simulation_ok, 'The season stopped on day %d.', k);
    [state, results] = sim.run_sensing(k, Cs, day, state, results);
    [day, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results);
end
sim.finalize(Cs, Ch, Cf, results, state, cl, crop_curves, run_dir, run_id);

if ~exist('registro', 'var'); registro = fullfile(Cs.paths.root_dir, 'results', 'section6_runs.txt'); end
fid = fopen(registro, 'a');
fprintf(fid, 'A%d %s\n', arm, run_id);
fclose(fid);
fprintf('RUN A%d %s\n', arm, run_id);


%% ================== local functions ==================

function A = local_arm(arm)
%LOCAL_ARM The definition of arm A0..A5: name, sowing date, controller, feedback mode and
%   the function applied to Cs after cfg.config.
switch arm
    case 0
        A = local_def('open_loop', "01-04-2022", "pulse", "open_loop", @(Cs) local_pulse(Cs));
    case 1
        A = local_def('forecast_rh open_loop', "01-04-2022", "forecast_rh", "open_loop", ...
                      @(Cs) local_rh(Cs));
    case 2
        A = local_def('sensor affine', "01-04-2022", "pulse", "sensor_estimator", ...
                      @(Cs) local_map(local_pulse(Cs), "affine"));
    case 3
        A = local_def('sensor affine_zr_slope', "01-04-2022", "pulse", "sensor_estimator", ...
                      @(Cs) local_map(local_pulse(Cs), "affine_zr_slope"));
    case 4
        A = local_def('hydrus_state', "01-04-2022", "pulse", "hydrus_state", @(Cs) local_pulse(Cs));
    case 5
        A = local_def('open_loop', "01-11-2023", "pulse", "open_loop", @(Cs) local_pulse(Cs));
end
end

function A = local_def(nombre, siembra, controlador, feedback_mode, ajuste)
A = struct('nombre', nombre, 'siembra', string(siembra), 'controlador', string(controlador), ...
           'feedback_mode', string(feedback_mode), 'ajuste', ajuste);
end

function Cs = local_pulse(Cs)
%LOCAL_PULSE Threshold controller at full refill.
assert(string(Cs.controlador.tipo) == "pulse", 'run_arm:arm', ...
    'The arm is a pulse arm and the configuration comes with "%s".', string(Cs.controlador.tipo));
Cs.controlador.reposicion_factor = 1.0;
Cs.controlador.raw_mode = "fao56_p";
end

function Cs = local_rh(Cs)
%LOCAL_RH Forecast-driven controller, with every setting written.
assert(string(Cs.controlador.tipo) == "forecast_rh", 'run_arm:arm', ...
    'The arm is a forecast_rh arm and the configuration comes with "%s".', string(Cs.controlador.tipo));
Cs.controlador.reposicion_factor = 1.0;
Cs.controlador.horizonte_dias    = 3;
Cs.controlador.disparo           = "cierre";
Cs.controlador.credito_lluvia    = "modelo";
Cs.controlador.fuente_prevision  = "tigge";
Cs.controlador.miembro           = 0;
Cs.controlador.raw_mode          = "fao56_p";
end

function Cs = local_map(Cs, nombre)
%LOCAL_MAP Map of the observer, with the coefficients cfg.config loaded. M2 needs the
%   coefficients of the slope that varies with the rooting depth (field zr5).
Cs.estimator.model = nombre;
if nombre == "affine_zr_slope"
    assert(isfield(Cs.estimator, 'zr5'), 'run_arm:map', ...
        'The coefficients do not include the map %s.', nombre);
end
end
