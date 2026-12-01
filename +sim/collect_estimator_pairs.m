function P = collect_estimator_pairs(ubicacion, cultivo, siembra, controlador)
%COLLECT_ESTIMATOR_PAIRS  Runs a season and collects the sensor/reference pairs.
%
%   P = sim.collect_estimator_pairs(ubicacion, cultivo, siembra, controlador)
%
%   Runs one complete season and returns, paired, the reading of the soft
%   sensor's probe and the mean root-zone water content of the reference plant,
%   at two resolutions:
%
%     DAILY   one pair per day, taken at the end of the day. This is the
%             resolution the loop consumes: the controller decides once a day.
%     HOURLY  24 pairs per day, each with the rooting depth of that hour.
%
%   The season is run in "open_loop" on purpose: the reconstruction is computed
%   but NOT fed back, so the plant trajectory is the same for every set of
%   coefficients one may want to compare on it.
%
%   Output (struct P):
%     .theta_s_d, .theta_bar_d, .Zr_d   columns [n_done x 1], end of day
%     .theta_s_h, .theta_bar_h, .Zr_h   columns [24*n_done x 1]
%     .valid_d, .valid_h                masks of usable pairs
%     .n_done, .n_days                  days completed / planned
%     .Cs, .Cf, .run_dir, .run_id       configuration and run folder
%     .caso                             identity: site, crop, planting date,
%                                       controller and sensor geometry
%
%   End of day is hour 24 of the hourly series, so that both resolutions share
%   exactly the same definition of reference and of rooting depth. A season cut
%   short by a solver failure returns the days completed, with a warning.
%
%   Used by calibrate_sensor_estimator.m and evaluate_sensor_estimator.m, so
%   that both measure exactly the same thing.
%
%   See also fao.estimator_scores, cfg.pick_estimator_coeffs,
%   sim.run_reserve_model.

[Cs, Ch, Cf] = cfg.config(ubicacion, cultivo, siembra, controlador, ...
                          "forcing_mode", "climate", "feedback_mode", "open_loop");

ids_all  = string({Cs.sensors.ID});
j_sensor = find(ids_all == Cs.estimator.sensor_id, 1);
assert(~isempty(j_sensor), 'sim_riego:estimador', ...
    'No existe el sensor del estimador "%s" en la configuracion.', Cs.estimator.sensor_id);

caso = struct('ubicacion', string(ubicacion), 'cultivo', string(cultivo), ...
              'siembra', string(siembra), 'controlador', string(controlador), ...
              'sensor_id', Cs.estimator.sensor_id, ...
              'sensor_depth', Cs.sensors(j_sensor).Depth_cm, ...
              'sensor_range', Cs.sensors(j_sensor).Range_cm);

[run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
[cl, n_days]      = sim.load_and_prepare_climate(Cs, Cf);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
state   = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);
state   = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);

theta_s_h_all   = nan(n_days, 24);
theta_bar_h_all = nan(n_days, 24);
Zr_h_all        = nan(n_days, 24);
theta_s_eod     = nan(n_days, 1);

n_done = 0;
for k = 1:n_days
    fprintf('\r  Dia %3d / %d', k, n_days);
    [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
    day = sim.run_controller(k, Cs, Cf, day, state);
    [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
    if ~state.simulation_ok; break; end
    [state, results] = sim.run_sensing(k, Cs, day, state, results);
    [day, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results);

    % Lecturas horarias del sensor del estimador
    sd = results.hydrus.sensors{k};
    if ~isempty(sd)
        ids = string({sd.ID});
        j = find(ids == Cs.estimator.sensor_id, 1);
        if ~isempty(j) && numel(sd(j).values) == 24
            theta_s_h_all(k,:) = sd(j).values(:)';
            theta_s_eod(k)     = sd(j).values(end);
        end
    end

    % Referencia horaria: media de zona radicular con el Zr de cada hora
    Zr_h_all(k,:) = day.Zr_k_m_h(:)';
    nod_file = fullfile(hydrus_work, 'Nod_Inf.out');
    if exist(nod_file, 'file')
        nod_k = hydrus.read_Nod_Inf(nod_file);
        if numel(nod_k.t) >= 24
            idx_h = (numel(nod_k.t)-23):numel(nod_k.t);   % igual criterio que run_plant
            for hh = 1:24
                theta_bar_h_all(k,hh) = hydrus.calc_theta_mean_rz( ...
                    nod_k.theta(:, idx_h(hh)), nod_k.z, Zr_h_all(k,hh)*100);
            end
        end
    end

    n_done = k;
end
fprintf('\n');

if n_done < n_days
    warning('sim_riego:estimador', ...
        'La temporada se interrumpio en el dia %d de %d; se usan los dias completados.', ...
        n_done, n_days);
end

% Fin de dia = hora 24 de las series horarias, para que ambas resoluciones
% compartan exactamente la misma definicion de referencia y de Zr.
P.theta_s_d   = theta_s_eod(1:n_done);
P.theta_bar_d = theta_bar_h_all(1:n_done, 24);
Zr_d          = Zr_h_all(1:n_done, 24).';
P.Zr_d        = Zr_d(:);

P.theta_s_h   = reshape(theta_s_h_all(1:n_done,:).',   [], 1);
P.theta_bar_h = reshape(theta_bar_h_all(1:n_done,:).', [], 1);
P.Zr_h        = reshape(Zr_h_all(1:n_done,:).',        [], 1);

P.valid_d = isfinite(P.theta_s_d) & isfinite(P.theta_bar_d) & isfinite(P.Zr_d);
P.valid_h = isfinite(P.theta_s_h) & isfinite(P.theta_bar_h) & isfinite(P.Zr_h);

P.n_done  = n_done;
P.n_days  = n_days;
P.Cs      = Cs;
P.Cf      = Cf;
P.run_dir = run_dir;
P.run_id  = run_id;
P.caso    = caso;

end
