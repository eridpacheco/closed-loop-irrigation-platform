%% SWEEP_SENSOR_DEPTH
%  Collects, in ONE run per season, the readings of virtual sensors at several
%  depths together with the reference (the reference plant's mean root-zone
%  water content) and the rooting depth.
%
%  Why: virtual sensors cost no simulation - they are integrated from the same
%  theta(z) profile HYDRUS already computes. Instrumenting a run with N depths
%  costs what one depth costs, and lets the installation depth be decided from
%  data rather than by rule of thumb.
%
%  It deliberately separates COLLECTION, which is expensive and happens here,
%  from ANALYSIS, which is cheap and happens in analyze_sensor_depth.m: new
%  calibration maps can then be tried without repeating a single simulation.
%
%  Output: one .mat per season under results/<run_id>/, and a consolidated copy
%  at the root of results/ under the name given in `salida`.

root = fileparts(which('sweep_sensor_depth'));
if isempty(root); root = pwd; end
addpath(root);

%% --- Configuracion del barrido ---
%  Se puede sobrescribir definiendo `sweep_case` en el workspace antes de
%  llamar al script (util para barrer varios escenarios sin editar el fichero).
%  Campos admitidos: ubicacion, cultivo, controlador, siembras, etiquetas,
%  profundidades_cm, ventana_cm, salida.
sw.ubicacion   = "sevilla_bioalverde";
sw.cultivo     = "lechuga";
sw.controlador = "pulse";
% Temporadas con papeles separados, para no seleccionar sobre el conjunto con el
% que luego se reporta:
%   calibracion -> ajusta los coeficientes del mapa
%   validacion  -> elige profundidad de sensor y variante de mapa
%   test        -> (opcional) se reserva; solo se mira para reportar el resultado
% La sonda se calibra en 01-04-2023 y la temporada que se reporta es
% 01-04-2022, que por eso no entra aqui.
sw.siembras    = ["01-04-2023", "01-04-2024"];
sw.etiquetas   = ["calibracion", "validacion"];
sw.profundidades_cm = [6 9 12 15 17 20 24 28];   % centro del sensor
sw.ventana_cm  = 7.0;                            % igual para todos: la sonda de campo del grupo (cilindro de 7 cm en horizontal)
salida = fullfile(root, 'results', 'sweep_sensor_depth.mat');

if exist('sweep_case', 'var') && isstruct(sweep_case)
    campos = fieldnames(sweep_case);
    for ic = 1:numel(campos)
        if strcmp(campos{ic}, 'salida')
            salida = sweep_case.salida;
        else
            sw.(campos{ic}) = sweep_case.(campos{ic});
        end
    end
end
assert(numel(sw.siembras) == numel(sw.etiquetas), 'sim_riego:barrido', ...
    'siembras y etiquetas deben tener el mismo numero de elementos.');

fprintf('\nBarrido de profundidad de sensor\n');
fprintf('  profundidades: %s cm (ventana %.1f cm)\n', ...
        strjoin(string(sw.profundidades_cm), ', '), sw.ventana_cm);

sweep = struct('config', sw, 'temporadas', struct());

for s = 1:numel(sw.siembras)
    siembra = sw.siembras(s);
    fprintf('\n=== Temporada %s (%s) ===\n', siembra, sw.etiquetas(s));

    [Cs, Ch, Cf] = cfg.config(sw.ubicacion, sw.cultivo, siembra, sw.controlador, ...
                              "forcing_mode", "climate", "feedback_mode", "open_loop");

    % Anadir los sensores del barrido SIN tocar la configuracion de produccion:
    % se inyectan en la copia local de Cs que consume esta corrida.
    n0 = numel(Cs.sensors);
    ids_sweep = strings(1, numel(sw.profundidades_cm));
    for i = 1:numel(sw.profundidades_cm)
        ids_sweep(i) = sprintf("S_sw%02d", sw.profundidades_cm(i));
        Cs.sensors(n0+i).ID       = ids_sweep(i);
        Cs.sensors(n0+i).Depth_cm = sw.profundidades_cm(i);
        Cs.sensors(n0+i).Range_cm = sw.ventana_cm;
    end

    [run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
    [cl, n_days]      = sim.load_and_prepare_climate(Cs, Cf);
    [crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
    results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
    state   = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);
    state   = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);

    nz = numel(sw.profundidades_cm);
    th_s_h   = nan(n_days, 24, nz);   % lectura por [dia, hora, profundidad]
    th_bar_h = nan(n_days, 24);       % referencia: media de zona radicular
    Zr_h     = nan(n_days, 24);       % profundidad radicular horaria [m]
    irr      = zeros(n_days,1);
    prec     = zeros(n_days,1);
    n_done   = 0;

    for k = 1:n_days
        fprintf('\r  Dia %3d / %d', k, n_days);
        [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
        day = sim.run_controller(k, Cs, Cf, day, state);
        irr(k) = sum(day.riego_hourly); prec(k) = sum(day.Prec_hourly);
        [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
        if ~state.simulation_ok; break; end
        [state, results] = sim.run_sensing(k, Cs, day, state, results);
        [day, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results);

        % Lecturas horarias de cada sensor del barrido
        sd = results.hydrus.sensors{k};
        if ~isempty(sd)
            ids = string({sd.ID});
            for i = 1:nz
                j = find(ids == ids_sweep(i), 1);
                if ~isempty(j) && numel(sd(j).values) == 24
                    th_s_h(k,:,i) = sd(j).values(:)';
                end
            end
        end

        % Referencia horaria con el Zr de cada hora
        Zr_h(k,:) = day.Zr_k_m_h(:)';
        nod_file = fullfile(hydrus_work, 'Nod_Inf.out');
        if exist(nod_file, 'file')
            nod_k = hydrus.read_Nod_Inf(nod_file);
            if numel(nod_k.t) >= 24
                idx_h = (numel(nod_k.t)-23):numel(nod_k.t);
                for hh = 1:24
                    th_bar_h(k,hh) = hydrus.calc_theta_mean_rz( ...
                        nod_k.theta(:, idx_h(hh)), nod_k.z, Zr_h(k,hh)*100);
                end
            end
        end
        n_done = k;
    end
    fprintf('\n');

    T = struct();
    T.siembra   = siembra;
    T.etiqueta  = sw.etiquetas(s);
    T.n_done    = n_done;
    T.theta_s_h = th_s_h(1:n_done,:,:);
    T.theta_bar_h = th_bar_h(1:n_done,:);
    T.Zr_h      = Zr_h(1:n_done,:);
    T.irr       = irr(1:n_done);
    T.prec      = prec(1:n_done);
    T.theta_wp  = Cf.theta_wp;
    T.theta_fc  = Cf.theta_fc;
    T.run_id    = run_id;
    T.n_riegos  = nnz(irr(1:n_done) > 0);

    sweep.temporadas.(sprintf('t%d', s)) = T;

    fprintf('  %d dias | riego %.1f mm en %d eventos | lluvia %.1f mm\n', ...
            n_done, sum(T.irr), T.n_riegos, sum(T.prec));
    save(fullfile(run_dir, 'sweep_sensor_depth.mat'), 'sweep');
end

sweep.profundidades_cm = sw.profundidades_cm;
if ~exist(fullfile(root,'results'), 'dir'); mkdir(fullfile(root,'results')); end
save(salida, 'sweep');
fprintf('\nBarrido guardado en %s\n', salida);
fprintf('Analice con: run(''analyze_sensor_depth.m'')\n');
