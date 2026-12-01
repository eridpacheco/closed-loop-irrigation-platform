%% ================================================================
%  MAIN - Irrigation simulator (FAO-56 plant model + HYDRUS-1D reference plant)
%  ================================================================
%  One season, day by day, as a closed loop:
%    1. Day k: prepare the forcing, decide the irrigation, run HYDRUS
%    2. Read the sensors and the final profile state (theta, h)
%    3. Update the controlled variable, and hand the profile to day k+1
%    4. Repeat until the crop cycle is complete
%
%  The five stages of the daily cycle live in +sim: prepare_daily_forcing,
%  run_controller, run_plant, run_sensing and run_reserve_model. Edit the
%  cfg.config call below to change the case; nothing else in this file needs
%  touching for a normal run.
%  ================================================================

clear all; clc; close all;

%% [1] Configuration
% cfg.config(lugar, v_cultivo, fecha_siembra, controlador, [options])
%   Required arguments:
%     lugar:          "sevilla_bioalverde"
%     v_cultivo:      full list in +cfg/config_crop.m. Categories:
%       Vegetables:    "lechuga","repollo","zanahoria","coliflor","apio",
%                      "ajo","espinaca","rabano","berenjena","alcachofa"
%       Solanaceae:    "tomate","tomate_empalizada","pimiento","pimiento_empalizada"
%       Cucurbits:     "melon","sandia","pepino","calabacin"
%       Onions:        "cebolla_seca","cebolla_verde","cebolla_semilla"
%       Legumes:       "frijol_verde","frijol_seco","garbanzo","haba_fresca",
%                      "haba_seca","guisante_fresco","guisante_seco","soja","mani"
%       Fruit:         "fresa","citricos_70","citricos_50","citricos_20",
%                      "olivo","vid_mesa","vid_vino"
%       Field crops:   "maiz_grano","maiz_dulce","trigo_invierno",
%                      "trigo_primavera","cebada","girasol","papa","algodón"
%       Tropical:      "mandioca_1","mandioca_2","batata","banana_1",
%                      "banana_2","cana_azucar"
%     fecha_siembra:  "dd-MM-yyyy"; must lie inside the site's climate CSV
%                     (sevilla_bioalverde: 01-01-2022 to 31-12-2024)
%     controlador:    "pulse", "manual", "custom", "forecast_rh"
%   Name-value options (all have defaults):
%     "forcing_mode"    : "climate" | "custom"
%     "feedback_mode"   : "open_loop" | "hydrus_state" | "sensor_estimator"
%     "simulation_mode" : legacy alias ("close_loop" -> "hydrus_state")
%     "test_mode"       : false | true
%     "test_days"       : 5 | number of days
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "pulse", ...
                          "forcing_mode", "climate", ...
                          "feedback_mode", "open_loop", ...
                          "test_mode", false, ...
                          "test_days", 5);

%% [2] Entorno de ejecución (carpetas, log, template HYDRUS)
[run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);

%% [3] Datos climáticos
[cl, n_days] = sim.load_and_prepare_climate(Cs, Cf);

%% [4] Curvas del cultivo (Kcb, Zr, fc, parámetros hidráulicos)
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);

%% [5] Inicializar estructura de resultados
results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);

%% [6] Inicializar estado de la simulación
state = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);

%% [7] Spin-up (precalentamiento HYDRUS, opcional)
state = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);

%% [8] Bucle diario principal
for k = 1:n_days
    fprintf('\r  Dia %3d / %d', k, n_days);
    if k == n_days; fprintf('\n'); end

    % Preparar forzamiento del día k (clima, ET potencial, fenología)
    [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);

    % Controlador: decisión de riego basada en el estado actual
    [day, results] = sim.run_controller(k, Cs, Cf, day, state, results);

    % Reference plant (HYDRUS-1D): the physical soil simulation
    [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
    if ~state.simulation_ok; break; end
    [state, results] = sim.run_sensing(k, Cs, day, state, results);

    % Plant model (FAO-56): the hourly water balance
    [day, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results);
end

%% [9] Finalizar (guardar, graficar, README)
sim.finalize(Cs, Ch, Cf, results, state, cl, crop_curves, run_dir, run_id);

fprintf('\nResultados en: %s\n', run_dir);
