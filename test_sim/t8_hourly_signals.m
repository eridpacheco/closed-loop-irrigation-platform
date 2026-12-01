%% T8_HOURLY_SIGNALS
%  The observer and the controller receive the hourly readings of the day that
%  has just closed, and the controller receives only the series its feedback
%  mode admits. Real weather (lettuce, sevilla_bioalverde, 01-04-2022), the
%  season cut after the climate is loaded, as in t2 -- never test_mode, whose
%  synthetic weather is not a season.
%
%  Nine arms. The controller of every arm is a TEST-ONLY controller plugged in
%  through Cs.controlador.tipo = "funcion" (local_controlador_prueba below): it
%  records what it receives and, for R, doses 0.1*(R_fc - mean(ctx.y_h)),
%  falling back on y when the series is not complete; for theta and h it doses
%  a fixed 0.5 mm, since there only what it receives is checked.
%    1-3  R under open_loop, sensor_estimator and hydrus_state, shipped
%         observer (affine, M1), four days.
%    4    R under sensor_estimator with a TEST-ONLY observer
%         (Cs.estimator.model = "funcion", local_observador_prueba): the M1
%         coefficients on the MEAN of the readings it has seen, four days.
%    5-6  theta at the observer's probe under sensor_estimator and
%         hydrus_state, four days.
%    7    h at a pressure probe at 12 cm under hydrus_state, four days.
%    8    R under sensor_estimator with salto_max_h = 1e-9, so that every
%         reading is REJECTED by sim.plausible_sensor, four days.
%    9    R under hydrus_state for 23 days: the lettuce's initial stage lasts
%         20 days with a constant rooting depth, so only days 21-23 have a
%         depth that changes within the day (asserted).
%
%  Passes when, on every arm:
%   (a) on day 1 ctx.y_h and every series of ctx.horario are NaN(24,1);
%   (b) ctx holds only H, variable, y_h and horario, and ctx.horario holds
%       exactly the series the mode admits: R_pred in open_loop; R_pred,
%       theta_s and R_obs in sensor_estimator; the four in hydrus_state. So in
%       open loop no hourly series derived from the reference plant or the
%       probe reaches the controller, and under sensor_estimator none derived
%       from the full profile does;
%   (c) from day 2, ctx.y_h(24) == y bit for bit when finite, ctx.y_h is the
%       archived series of the source that set y on the previous day (R_obs,
%       or R_pred when there was no reconstruction; R_hydrus, or R_pred when
%       R_HYDRUS was NaN), and every series of ctx.horario is the archived
%       series of the previous day (NaN-aware comparisons);
%   (d) the four archived series agree with a separate computation: R_pred with
%       the FAO-56 hourly output shifted to the end of each hour (an index
%       check: both come from the same model call); R_hydrus with a
%       trapezoidal integral written here over the profiles of Nod_Inf.out
%       whose PRINT TIME is j/24 (1e-9 mm), not over the last 24 columns, and
%       bit for bit with R_HYDRUS at hour 24; theta_s with the probe's
%       readings when the reading was accepted, NaN otherwise; R_obs, hour by
%       hour, with the M1 map written here, or with the running mean of the
%       test observer (1e-12 relative), and bit for bit with R_est at hour 24;
%       theta and h of arms 5-7 with an interpolation written here over the
%       same time-selected profiles;
%   (e) for R, the test controller's dose equals 0.1*(R_fc - mean of the
%       archived series) and differs on at least one day from the same law on
%       y; the water applied is that dose;
%   (f) the test observer's R_est equals the map on the mean of the archived
%       readings, differs from the map on the end-of-day reading, and is the
%       y the controller receives the next day;
%   (g) arm 8: every reading rejected, and theta_s and R_obs reach the
%       controller as NaN while y_h is the prediction;
%   (h) hydrus.calc_reserve_hourly gives NaN in an hour whose root zone spans
%       fewer than two nodes, and NaN(24,1) without 24 profiles; the
%       "funcion" controller is refused a vector of the wrong length, NaN, a
%       negative dose or a 2x12 matrix.
%
%  Each arm leaves results/<run_id>/t8_results.mat (results, Cs, what the
%  controller received), so every check can be repeated without re-running.

t8_root = fileparts(fileparts(mfilename('fullpath')));
addpath(t8_root);
global T8_REG %#ok<GVMIS>

brazos = struct( ...
    'modo',      {"open_loop", "sensor_estimator", "hydrus_state", "sensor_estimator", ...
                  "sensor_estimator", "hydrus_state", "hydrus_state", "sensor_estimator", "hydrus_state"}, ...
    'variable',  {"R", "R", "R", "R", "theta", "theta", "h", "R", "R"}, ...
    'obs_media', {false, false, false, true, false, false, false, false, false}, ...
    'rechazo',   {false, false, false, false, false, false, false, true, false}, ...
    'dias',      {4, 4, 4, 4, 4, 4, 4, 4, 23});
admitidas = struct('open_loop', {{'R_pred'}}, ...
                   'sensor_estimator', {{'R_obs', 'R_pred', 'theta_s'}}, ...
                   'hydrus_state', {{'R_hydrus', 'R_obs', 'R_pred', 'theta_s'}});

for b = 1:numel(brazos)
    B = brazos(b);
    n_dias = B.dias;
    [Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "manual", ...
                              "forcing_mode", "climate", "feedback_mode", B.modo, "test_mode", false);
    Cs.controlador.tipo    = "funcion";
    Cs.controlador.funcion = @local_controlador_prueba;
    if B.variable == "theta"
        Cs.controlador.variable  = "theta";
        Cs.controlador.sensor_id = Cs.estimator.sensor_id;
    elseif B.variable == "h"
        n = numel(Cs.sensors) + 1;           % tensiometro a 12 cm, como en t2
        Cs.sensors(n).ID = "T_{12cm}"; Cs.sensors(n).Depth_cm = 12;
        Cs.sensors(n).Range_cm = []; Cs.sensors(n).Type = "h";
        Cs.controlador.variable  = "h";
        Cs.controlador.sensor_id = "T_{12cm}";
    end
    if B.obs_media
        Cs.estimator.model   = "funcion";
        Cs.estimator.funcion = @local_observador_prueba;
    end
    if B.rechazo
        Cs.estimator.validez.salto_max_h = 1e-9;
    end
    assert(string(Cs.estimator.model) == "affine" || B.obs_media, 'sim_riego:test', ...
        'El caso no usa el mapa M1; las comprobaciones de R_obs lo suponen.');

    T8_REG = struct('k', {}, 'y', {}, 'ctx', {}, 'R_fc', {}, 'dosis', {});
    r = local_correr(Cs, Ch, Cf, n_dias);
    R = r.results;  reg = T8_REG;
    save(fullfile(r.run_dir, 't8_results.mat'), 'R', 'Cs', 'reg');
    n = numel(reg);
    assert(n == n_dias, 'sim_riego:test', 'Brazo %d: el controlador se llamo %d veces.', b, n);

    % (a) dia 1
    assert(numel(reg(1).ctx.y_h) == 24 && all(isnan(reg(1).ctx.y_h)), 'sim_riego:test', ...
        'Brazo %d: y_h no es NaN(24,1) el dia 1.', b);
    for c = fieldnames(reg(1).ctx.horario)'
        x = reg(1).ctx.horario.(c{1});
        assert(numel(x) == 24 && all(isnan(x)), 'sim_riego:test', 'Brazo %d: %s no es NaN(24,1) el dia 1.', b, c{1});
    end
    assert(all(isnan(R.control.y_h(1,:))), 'sim_riego:test', 'Brazo %d: y_h archivada el dia 1.', b);

    % (b) filtro del modo
    esperadas = admitidas.(char(B.modo));
    for k = 1:n
        assert(isequal(sort(fieldnames(reg(k).ctx))', {'H', 'horario', 'variable', 'y_h'}), ...
            'sim_riego:test', 'Brazo %d, dia %d: ctx lleva campos inesperados: %s', b, k, ...
            strjoin(fieldnames(reg(k).ctx)', ', '));
        assert(isequal(sort(fieldnames(reg(k).ctx.horario))', esperadas), 'sim_riego:test', ...
            'Brazo %d (%s), dia %d: ctx.horario lleva %s; el modo admite %s.', b, B.modo, k, ...
            strjoin(fieldnames(reg(k).ctx.horario)', ', '), strjoin(esperadas, ', '));
    end

    % (c) lo recibido es lo archivado del dia anterior
    for k = 2:n
        yh = reg(k).ctx.y_h;
        assert(numel(yh) == 24, 'sim_riego:test', 'Brazo %d, dia %d: y_h no tiene 24 valores.', b, k);
        if isfinite(yh(24))
            assert(isequal(yh(24), reg(k).y), 'sim_riego:test', ...
                'Brazo %d, dia %d: y_h(24) = %.17g y y = %.17g.', b, k, yh(24), reg(k).y);
        end
        assert(isequaln(yh', R.control.y_h(k,:)), 'sim_riego:test', 'Brazo %d, dia %d: y_h archivada distinta.', b, k);
        fuente = local_fuente(B, R, k - 1);
        if ~isempty(fuente)
            assert(isequaln(yh', R.horario.(fuente)(k-1,:)), 'sim_riego:test', ...
                'Brazo %d, dia %d: y_h no es la serie %s del dia anterior.', b, k, fuente);
            assert(all(isfinite(yh)), 'sim_riego:test', ...
                'Brazo %d, dia %d: la serie de R que recibe el controlador tiene NaN.', b, k);
        end
        for c = esperadas
            assert(isequaln(reg(k).ctx.horario.(c{1})', R.horario.(c{1})(k-1,:)), 'sim_riego:test', ...
                'Brazo %d, dia %d: ctx.horario.%s no es la serie archivada del dia anterior.', b, k, c{1});
        end
    end

    % (d) las cuatro series contra un calculo aparte
    j_est = find(string({Cs.sensors.ID}) == Cs.estimator.sensor_id, 1);
    zr_cambia = false;
    for d = 1:n
        assert(isequal(R.horario.R_pred(d,1:23), R.FAO56.R_mm(d,2:24)) && ...
               isequal(R.horario.R_pred(d,24), R.FAO56.R_daily(d)), 'sim_riego:test', ...
            'Brazo %d, dia %d: R_pred no es la salida FAO-56 al final de cada hora.', b, d);
        Zh = R.forcing.Zr_m_hourly(d,:);
        zr_cambia = zr_cambia || (max(Zh) > min(Zh));
        [th_t, hd_t, z_t] = local_perfiles_por_hora(r.run_dir, d);
        Rh = local_R_hydrus_aparte(th_t, z_t, Cf, Zh);
        assert(max(abs(Rh - R.horario.R_hydrus(d,:))) <= 1e-9, 'sim_riego:test', ...
            'Brazo %d, dia %d: R_hydrus difiere del calculo aparte (%.3g mm).', b, d, ...
            max(abs(Rh - R.horario.R_hydrus(d,:))));
        assert(isequaln(R.horario.R_hydrus(d,24), R.hydrus.coupling.R_mm(d)), 'sim_riego:test', ...
            'Brazo %d, dia %d: R_hydrus(24) no es R_HYDRUS.', b, d);
        aceptada = isfinite(R.FAO56.R_sensor_est(d));
        sd = R.hydrus.sensors{d};
        th = sd(string({sd.ID}) == Cs.estimator.sensor_id).values(:)';
        if aceptada && numel(th) == 24 && all(isfinite(th))
            assert(isequal(R.horario.theta_s(d,:), th), 'sim_riego:test', ...
                'Brazo %d, dia %d: theta_s no son las lecturas de la sonda.', b, d);
            if B.obs_media
                Ro = 1000 * Zh .* (Cs.estimator.a * (cumsum(th) ./ (1:24)) + Cs.estimator.b - Cf.theta_wp);
            else
                Ro = 1000 * Zh .* (Cs.estimator.a * th + Cs.estimator.b - Cf.theta_wp);
            end
            assert(max(abs(Ro - R.horario.R_obs(d,:))) <= 1e-12 * max(abs(Ro)), 'sim_riego:test', ...
                'Brazo %d, dia %d: R_obs difiere del mapa escrito aparte.', b, d);
            assert(isequal(R.horario.R_obs(d,24), R.FAO56.R_sensor_est(d)), 'sim_riego:test', ...
                'Brazo %d, dia %d: R_obs(24) no es R_est.', b, d);
        else
            assert(all(isnan(R.horario.theta_s(d,:))) && all(isnan(R.horario.R_obs(d,:))), 'sim_riego:test', ...
                'Brazo %d, dia %d: una lectura no aceptada llego a theta_s o a R_obs.', b, d);
        end
        if d < n && B.variable ~= "R"
            if B.modo == "hydrus_state"
                if B.variable == "theta"; P = th_t; else; P = hd_t; end
                dep = Cs.sensors(string({Cs.sensors.ID}) == Cs.controlador.sensor_id).Depth_cm;
                esperado = local_en_profundidad(P, z_t, dep);
                assert(max(abs(esperado - reg(d+1).ctx.y_h')) <= 1e-9 * max(1, max(abs(esperado))), ...
                    'sim_riego:test', 'Brazo %d, dia %d: y_h de %s difiere del perfil horario interpolado aparte.', ...
                    b, d, B.variable);
            else
                assert(isequal(reg(d+1).ctx.y_h', th), 'sim_riego:test', ...
                    'Brazo %d, dia %d: y_h de theta no son las lecturas de la sonda.', b, d);
            end
        end
    end
    if n >= 21
        assert(zr_cambia, 'sim_riego:test', 'Brazo %d: ningun dia tuvo Zr variable dentro del dia.', b);
    end

    % (e) el controlador de prueba usa las 24 lecturas
    distinta = false;
    for k = 1:n
        if k == 1 || any(isnan(R.control.y_h(k,:)))
            z = reg(k).y;
        else
            fuente = local_fuente(B, R, k - 1);
            if isempty(fuente); z = mean(R.control.y_h(k,:)); else; z = mean(R.horario.(fuente)(k-1,:)); end
        end
        esperado = max(0, 0.1 * (reg(k).R_fc - z));
        if B.variable ~= "R"; esperado = 0.5; end
        assert(isequal(reg(k).dosis, esperado), 'sim_riego:test', ...
            'Brazo %d, dia %d: dosis %.17g, calculo aparte %.17g.', b, k, reg(k).dosis, esperado);
        assert(abs(R.forcing.Ie_mm(k) - esperado) <= 1e-12, 'sim_riego:test', ...
            'Brazo %d, dia %d: el riego aplicado no es la dosis del controlador.', b, k);
        distinta = distinta || abs(esperado - max(0, 0.1 * (reg(k).R_fc - reg(k).y))) > 1e-6;
    end
    assert(distinta || B.variable ~= "R", 'sim_riego:test', ...
        'Brazo %d: la ley sobre la media no se distingue de la ley sobre y en ningun dia.', b);

    % (f) el observador de prueba usa las 24 lecturas
    if B.obs_media
        distinto = false;
        for d = 1:n
            if ~isfinite(R.FAO56.R_sensor_est(d)); continue; end
            th = R.horario.theta_s(d,:);  Z = R.forcing.Zr_m_hourly(d,24);
            esperado = 1000 * Z * (Cs.estimator.a * mean(th) + Cs.estimator.b - Cf.theta_wp);
            cierre   = 1000 * Z * (Cs.estimator.a * th(24) + Cs.estimator.b - Cf.theta_wp);
            assert(abs(R.FAO56.R_sensor_est(d) - esperado) <= 1e-12 * abs(esperado), 'sim_riego:test', ...
                'Brazo %d, dia %d: R_est %.12g, calculo aparte %.12g.', b, d, R.FAO56.R_sensor_est(d), esperado);
            distinto = distinto || abs(esperado - cierre) > 1e-6;
            if d < n
                assert(isequal(reg(d+1).y, R.FAO56.R_sensor_est(d)), 'sim_riego:test', ...
                    'Brazo %d, dia %d: el controlador no recibio la estimacion del observador.', b, d + 1);
            end
        end
        assert(distinto, 'sim_riego:test', 'Brazo %d: la media no se distingue del cierre.', b);
    end

    % (g) lecturas rechazadas
    if B.rechazo
        assert(all(R.FAO56.sensor_rechazo(1:n) > 0), 'sim_riego:test', ...
            'Brazo %d: se esperaba rechazar todas las lecturas.', b);
        for k = 2:n
            assert(all(isnan(reg(k).ctx.horario.theta_s)) && all(isnan(reg(k).ctx.horario.R_obs)), ...
                'sim_riego:test', 'Brazo %d, dia %d: una lectura rechazada llego al controlador.', b, k);
            assert(isequal(reg(k).ctx.y_h', R.horario.R_pred(k-1,:)), 'sim_riego:test', ...
                'Brazo %d, dia %d: con la lectura rechazada y_h no es la prediccion.', b, k);
        end
    end

    fprintf('  brazo %d (%s, %s%s%s): %d dias, ctx.horario = {%s}, Zr variable en el dia: %d, carpeta %s\n', ...
        b, B.variable, B.modo, repmat(', observador de prueba', 1, B.obs_media), ...
        repmat(', lecturas rechazadas', 1, B.rechazo), n, ...
        strjoin(fieldnames(reg(end).ctx.horario)', ', '), zr_cambia, r.run_dir);
    pause(1.1);   % run_id tiene resolucion de un segundo
end

% (h) casos limite sin simular
[~, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "manual", ...
                         "forcing_mode", "climate", "test_mode", false);
nn = numel(Ch.perfil.z_nodes);
Rz = hydrus.calc_reserve_hourly(0.25 * ones(nn, 24), Ch, Cf, [1e-4 * ones(12, 1); 0.3 * ones(12, 1)]);
assert(all(isnan(Rz(1:12))) && all(isfinite(Rz(13:24))), 'sim_riego:test', ...
    'calc_reserve_hourly: una zona radicular de menos de dos nodos no da NaN.');
assert(all(isnan(hydrus.calc_reserve_hourly(0.25 * ones(nn, 23), Ch, Cf, 0.3 * ones(24, 1)))), ...
    'sim_riego:test', 'calc_reserve_hourly: 23 perfiles no dan NaN(24,1).');
[Cs, ~, ~] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "manual", ...
                        "forcing_mode", "climate", "test_mode", false);
Cs.controlador.tipo = "funcion";
for malo = {ones(23, 1), [nan; ones(23, 1)], NaN, -1, ones(2, 12)}
    Cs.controlador.funcion = @(varargin) malo{1};
    try
        control.compute_daily_irrigation_mm(Cs, 10, 20, 30, 1);
        error('sim_riego:test', 'El controlador "funcion" acepto una salida invalida.');
    catch err
        assert(strcmp(err.identifier, 'sim_riego:controlador'), 'sim_riego:test', ...
            'Error inesperado: %s', err.message);
    end
end
fprintf('t8_hourly_signals: PASA (%d brazos y los casos limite)\n', numel(brazos));


function dosis = local_controlador_prueba(y, ~, R_fc_mm, day_idx, ctx, ~, ~)
%LOCAL_CONTROLADOR_PRUEBA  Test only: doses on the mean of the day's series.
global T8_REG %#ok<GVMIS>
if ctx.variable.name ~= "R"
    dosis = 0.5;   % theta o h: aqui se comprueba lo recibido, no la ley
else
    if all(isfinite(ctx.y_h)); z = mean(ctx.y_h); else; z = y; end
    dosis = max(0, 0.1 * (R_fc_mm - z));
end
T8_REG(end+1) = struct('k', day_idx, 'y', y, 'ctx', ctx, 'R_fc', R_fc_mm, 'dosis', dosis);
end

function R = local_observador_prueba(lect, theta_wp, E)
%LOCAL_OBSERVADOR_PRUEBA  Test only: the M1 map on the mean of the readings seen.
R = 1000 * lect.Zr_m .* (E.a * mean(lect.theta_h, 'omitnan') + E.b - theta_wp);
end

function f = local_fuente(B, R, d)
%LOCAL_FUENTE  The archived series that set y on day d (empty for theta/h, checked apart).
f = '';
if d < 1 || B.variable ~= "R"; return; end
switch B.modo
    case "open_loop";        f = 'R_pred';
    case "sensor_estimator"
        if isfinite(R.FAO56.R_sensor_est(d)); f = 'R_obs'; else; f = 'R_pred'; end
    case "hydrus_state"
        if isnan(R.hydrus.coupling.R_mm(d)); f = 'R_pred'; else; f = 'R_hydrus'; end
end
end

function [th, hd, z] = local_perfiles_por_hora(run_dir, d)
%LOCAL_PERFILES_POR_HORA  The profiles of Nod_Inf.out printed at t = j/24, j = 1..24.
%   Chosen by their print time, not by position, so a missing or extra print
%   would make this fail instead of shifting the hours.
nod = hydrus.read_Nod_Inf(fullfile(run_dir, 'daily_outputs', sprintf('day_%03d', d), 'Nod_Inf.out'));
th = zeros(size(nod.theta, 1), 24);  hd = th;
for j = 1:24
    i = find(abs(nod.t - j/24) < 1e-3);
    assert(numel(i) == 1, 'sim_riego:test', 'Dia %d: %d impresiones en t = %d/24.', d, numel(i), j);
    th(:, j) = nod.theta(:, i);  hd(:, j) = nod.head(:, i);
end
z = abs(nod.z(:));
end

function Rh = local_R_hydrus_aparte(th, z, Cf, Zr_m_h)
%LOCAL_R_HYDRUS_APARTE  Hourly reserve, trapezoidal rule written here.
[z, o] = sort(z);  th = th(o, :);
Rh = nan(1, 24);
for j = 1:24
    Zc = Zr_m_h(j) * 100;
    m  = z <= Zc;
    if sum(m) < 2; continue; end
    zz = z(m);  tt = th(m, j);
    if zz(end) < Zc
        i = find(z > Zc, 1);
        tt(end+1) = th(i-1, j) + (Zc - z(i-1)) * (th(i, j) - th(i-1, j)) / (z(i) - z(i-1)); %#ok<AGROW>
        zz(end+1) = Zc; %#ok<AGROW>
    end
    W = 0;
    for i = 1:numel(zz) - 1
        W = W + 0.5 * (tt(i) + tt(i+1)) * (zz(i+1) - zz(i));
    end
    Rh(j) = W * 10 - Cf.theta_wp * Zc * 10;
end
end

function v = local_en_profundidad(P, z, depth_cm)
%LOCAL_EN_PROFUNDIDAD  Each column of P at one depth, linear between nodes.
[z, o] = sort(z);  P = P(o, :);
i = find(z <= depth_cm, 1, 'last');
if z(i) == depth_cm; v = P(i, :); return; end
w = (depth_cm - z(i)) / (z(i+1) - z(i));
v = P(i, :) + w * (P(i+1, :) - P(i, :));
end

function r = local_correr(Cs, Ch, Cf, n_dias)
%LOCAL_CORRER  The stages of main.m, with the season cut after loading the climate.
global fid_log %#ok<GVMIS>
[run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf); %#ok<ASGLU>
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
r = struct('results', results, 'run_dir', run_dir);
end

function local_cerrar_log()
global fid_log %#ok<GVMIS>
if ~isempty(fid_log) && fid_log > 2; fclose(fid_log); end
fid_log = 1;
end
