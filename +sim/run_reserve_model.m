function [day, state, results] = run_reserve_model(k, Cs, Cf, day, state, results)
%RUN_RESERVE_MODEL  Fifth stage of the daily cycle: the plant model and the feedback.
%
%   [day, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results)
%
%   Advances the plant model one day, producing its prediction R_pred of the
%   controlled variable, and then applies whichever feedback the run's
%   feedback_mode calls for. Cs.plant_model selects the model; the default,
%   "fao56", is the hourly FAO-56 water balance (fao.Water_Reserve_FAO56).
%
%   "hydrus_state"     the reserve is overwritten with the reference-plant
%                      value R_HYDRUS, and the surface layer with the
%                      evaporative-layer water of the same profile, bounded
%                      between the air-dry floor and saturation.
%   "sensor_estimator" the reserve is overwritten with the soft-sensor
%                      reconstruction R_est, with no clipping, symmetrically
%                      with the full-state case.
%   "open_loop"        nothing is overwritten; the model runs free.
%
%   The soft-sensor reconstruction is computed WHENEVER there is an accepted
%   reading, in every feedback mode, so that the reconstruction error can be
%   measured under one and the same plant trajectory. Only "sensor_estimator"
%   feeds it back. The observer receives a structure lect: the end-of-day
%   reading and the day's 24 readings of its probe, with the end-of-day and
%   the hourly rooting depth (see local_reconstruir); the two maps shipped
%   read the end-of-day values only.
%
%   Hourly series of the day, element j at the end of hour j, computed in
%   every mode and archived in results.horario: R_pred, the free model
%   prediction (the model's own hourly output is at the START of each hour
%   and is shifted here); R_obs, the observer called at the end of each hour
%   j with what existed then -- the reading and rooting depth of hour j and
%   the readings up to j, later ones NaN -- so it never uses a later reading,
%   and the call of hour 24 receives exactly what the end-of-day call
%   receives, which makes R_obs(24) the end-of-day estimate for any observer
%   whose output depends only on its inputs, as the two maps shipped do
%   (an observer with internal state would see 25 calls a day and break
%   that equality) (NaN(24,1) without an accepted, complete, aligned
%   series). state.y_h is left with the series
%   of the source that has just set state.W_Res_prev, when the controlled
%   variable is R; sim.run_controller passes it on as ctx.y_h.
%
%   Under "sensor_estimator" with no usable reading, the day propagates open
%   loop and a warning is issued once per run. Silence would let a whole season
%   run without the feedback its own feedback_mode declares. The once-per-run
%   guard is kept in a persistent variable rather than by disabling the warning
%   identifier, which would also silence the warnings about coefficients from
%   another crop and about a missing coefficient file.
%
%   Writes the day's row of results.FAO56: hourly reserves, actual E and T,
%   ETc, deep percolation and the daily values.
%
%   See also fao.Water_Reserve_FAO56, fao.estimate_reserve_from_sensors,
%   sim.run_sensing, sim.compute_metrics.

% Control de "avisar una sola vez por corrida" cuando falta la lectura del
% sensor. Se lleva con persistent y NO desactivando el identificador de aviso:
% `warning('off','sim_riego:estimador')` apagaria tambien los avisos de
% coeficientes de otro cultivo y de fichero de coeficientes ausente, que
% comparten identificador.
persistent aviso_sin_lectura

%% (N) Modelo de planta (lazo abierto, para comparar con HYDRUS)
[W_Res_next_mm, W_Res_SL_next, W_Res_next_h, W_Res_SL_next_h, E_FAO56_h, T_FAO56_h, DP_hourly, Rmax_FAO56_h, residuo_mm] = ...
    local_modelo_planta(Cs, Cf, day, state);

state.W_Res_prev    = W_Res_next_mm;
state.W_Res_SL_prev = W_Res_SL_next;
state.Zr_prev_m     = day.Zr_k_m_h(end);

% Series horarias del dia, al FINAL de cada hora (elemento 24 = cierre). La
% prediccion libre del modelo sale de fao.Water_Reserve_FAO56 al INICIO de cada
% hora (su elemento 1 es R_prev), asi que se reordena: horas 2..24 y el cierre.
% y_h_R es la serie de la fuente que fija la reserva que recibira el
% controlador; empieza siendo la prediccion y la cambian las ramas de abajo.
state.horario.R_pred = [W_Res_next_h(2:end); W_Res_next_mm];
state.horario.R_obs  = nan(24, 1);
y_h_R = state.horario.R_pred;

%% (N-bis) Realimentacion: corregir estado FAO-56 con perfil HYDRUS
if Cs.feedback_mode == "hydrus_state" && ~isnan(state.R_hydrus_mm)
    state.W_Res_prev = state.R_hydrus_mm;
    if isfield(state.horario, 'R_hydrus'); y_h_R = state.horario.R_hydrus; else; y_h_R = nan(24, 1); end
    if isfield(day.dep, 'W_evap_actual_mm')
        W_evap_min_mm = 0.5 * Cf.theta_wp * Cf.Ze_m * 1000;
        Rsl_max = 1000 * (Cf.soil.theta_s - 0.5*Cf.theta_wp) * Cf.Ze_m;
        state.W_Res_SL_prev = max(0, min(day.dep.W_evap_actual_mm - W_evap_min_mm, Rsl_max));
    end
end

%% (N-ter) Reserva reconstruida desde el sensor virtual (soft sensor)
% Se calcula SIEMPRE que haya lectura, en cualquier feedback_mode: asi la serie
% queda disponible como diagnostico del error de reconstruccion bajo la misma
% trayectoria de la planta. Solo REALIMENTA en feedback_mode="sensor_estimator".
if isfield(Cs, 'estimator') && ~isnan(state.theta_sensor_eod)
    % Lo que recibe el observador: la lectura de cierre y las 24 del dia de su
    % sonda, con el Zr de cierre y el de cada hora. Los mapas incluidos leen solo
    % el cierre (lect.theta, lect.Zr_m) con sus coeficientes de fin de dia.
    % La serie es state.horario.theta_s: la aceptada y alineada con las horas
    % (sim.run_sensing); NaN(24,1) si no la hay.
    theta_h = state.horario.theta_s(:);
    lect = struct('theta', state.theta_sensor_eod, 'theta_h', theta_h, ...
                  'Zr_m', day.Zr_k_m_h(end), 'Zr_m_h', day.Zr_k_m_h(:));
    R_hat_mm = local_reconstruir(Cs, lect, Cf.theta_wp);
    results.FAO56.R_sensor_est(k) = R_hat_mm;

    if all(isfinite(theta_h))
        % La estimacion del observador al final de cada hora j: el observador
        % llamado como al cierre, pero con lo que habia a esa hora (la lectura y
        % el Zr de la hora j, y las lecturas hasta j; las posteriores, NaN). La
        % llamada de la hora 24 recibe exactamente lo mismo que la del cierre,
        % asi que R_obs(24) == R_hat_mm para cualquier observador cuya salida
        % dependa solo de sus entradas (uno con estado interno ve 25 llamadas).
        Zh = day.Zr_k_m_h(:);
        R_obs = nan(24, 1);
        for j = 1:24
            visto = [theta_h(1:j); nan(24 - j, 1)];
            lect_j = struct('theta', theta_h(j), 'theta_h', visto, 'Zr_m', Zh(j), 'Zr_m_h', Zh);
            r_j = local_reconstruir(Cs, lect_j, Cf.theta_wp);
            assert(isscalar(r_j), 'sim_riego:estimador', ...
                'El observador debe devolver un escalar por llamada; devolvio %d valores.', numel(r_j));
            R_obs(j) = r_j;
        end
        state.horario.R_obs = R_obs;
    end


    if Cs.feedback_mode == "sensor_estimator"
        state.W_Res_prev = R_hat_mm;    % sin recorte (simetrico con hydrus_state)
        y_h_R = state.horario.R_obs;
    end

elseif Cs.feedback_mode == "sensor_estimator"
    % Sin lectura utilizable el dia se propaga en lazo abierto. Se avisa una
    % sola vez por corrida: en silencio, una temporada entera podria correr sin
    % la realimentacion que declara su propio feedback_mode.
    if isempty(aviso_sin_lectura) || k <= 1; aviso_sin_lectura = false; end
    if ~aviso_sin_lectura
        warning('sim_riego:estimador', ...
            ['Dia %d: sin lectura del sensor "%s"; la reserva se propaga sin ' ...
             'realimentacion pese a feedback_mode="sensor_estimator".'], ...
            k, Cs.estimator.sensor_id);
        aviso_sin_lectura = true;
    end
end

%% Serie de la variable controlada cuando es la reserva
% La de la misma fuente que acaba de fijar state.W_Res_prev, que es el y del
% controlador de manana. Con theta o h la deja sim.run_sensing.
if ~isfield(state, 'var_spec') || state.var_spec.name == "R"
    state.y_h = y_h_R;
end

%% Campos añadidos a day
day.W_Res_next_h    = W_Res_next_h;
day.W_Res_SL_next_h = W_Res_SL_next_h;
day.E_FAO56_h       = E_FAO56_h;
day.T_FAO56_h       = T_FAO56_h;
day.DP_hourly       = DP_hourly;
day.Rmax_FAO56_h    = Rmax_FAO56_h;
day.W_Res_next_mm   = W_Res_next_mm;
day.W_Res_SL_next   = W_Res_SL_next;

%% Guardar resultados FAO-56
results.FAO56.R_mm(k,:)       = W_Res_next_h(:)';
results.FAO56.Rsl_mm(k,:)     = W_Res_SL_next_h(:)';
results.FAO56.Rmax_mm(k,:)    = Rmax_FAO56_h(:)';
results.FAO56.T_actual_h(k,:) = T_FAO56_h(:)';
results.FAO56.E_actual_h(k,:) = E_FAO56_h(:)';
results.FAO56.ETc_h(k,:)      = (T_FAO56_h(:) + E_FAO56_h(:))';
results.FAO56.DP_h(k,:)       = DP_hourly(:)';
results.FAO56.R_daily(k)      = W_Res_next_mm;
results.FAO56.Rsl_daily(k)    = W_Res_SL_next;
% Residuo del balance del modelo de planta, en mm y en valor absoluto. Es el del
% modelo LIBRE del dia, antes de cualquier realimentacion.
results.FAO56.residuo_mm(k)   = residuo_mm;

% Las cuatro series horarias del dia, en todos los modos. Lo que el controlador
% recibe de ellas lo filtra feedback_mode en sim.run_controller.
if isfield(results, 'horario')
    for c = {'R_pred', 'R_hydrus', 'R_obs', 'theta_s'}
        if isfield(state.horario, c{1})
            results.horario.(c{1})(k,:) = state.horario.(c{1})(:).';
        end
    end
end

end


function [R_next, Rsl_next, R_h, Rsl_h, E_h, T_h, DP_h, Rmax_h, residuo_mm] = local_modelo_planta(Cs, Cf, day, state)
%LOCAL_MODELO_PLANTA  Dispatches to the configured plant model.
%
%   Cs.plant_model picks the plug-in, validated by cfg.config before day 1.
%   "fao56" is the hourly FAO-56 dual-Kc balance in reserve form,
%   fao.Water_Reserve_FAO56. Adding another means writing its function with
%   the same inputs and the first nine outputs of fao.Water_Reserve_FAO56,
%   adding a case here and its name to the list in cfg.config. A plant model
%   always runs free over the day: the feedback correction is applied
%   afterwards by sim.run_reserve_model, whichever model produced the
%   prediction.
%
%   The internal model of control.controller_forecast_rh is not chosen here:
%   that controller calls fao.Water_Reserve_FAO56 itself, as part of its own
%   design.

if isfield(Cs, 'plant_model'); modelo = string(Cs.plant_model); else; modelo = "fao56"; end

switch modelo
    case "fao56"
        [R_next, Rsl_next, R_h, Rsl_h, E_h, T_h, DP_h, Rmax_h, residuo_mm] = ...
            fao.Water_Reserve_FAO56(state.W_Res_prev, state.W_Res_SL_prev, day.E_pot_h, ...
            day.T_pot_h, Cs, Cf, day.ET0_hourly, day.out, day.p_k_h, day.Prec_hourly, ...
            day.riego_hourly, day.Zr_k_m_h, state.Zr_prev_m);

    otherwise
        error('sim_riego:modelo_planta', ...
            'Cs.plant_model no reconocido: "%s". Opciones: fao56.', modelo);
end
end


function R_hat_mm = local_reconstruir(Cs, lect, theta_wp)
%LOCAL_RECONSTRUIR  Dispatches to the configured reconstruction plug-in.
%
%   The slot accepts several representativeness maps. Cs.estimator.model picks
%   one; adding another means writing its function in +fao/ and a case here.
%   "affine" is a constant-coefficient map and "affine_zr_slope" one whose
%   slope depends on rooting depth (M5, fao.estimate_reserve_from_sensors_zr
%   with d = 0).
%
%   lect is what the observer receives (sim.run_reserve_model):
%     .theta    the probe reading it reconstructs from (the end-of-day reading,
%               or the reading of hour j for the hourly series R_obs)
%     .theta_h  the 24 readings of the day of the same probe, end of each hour;
%               NaN(24,1) when the day has no complete series
%     .Zr_m     the rooting depth that goes with .theta [m]
%     .Zr_m_h   the rooting depth of each hour [m]
%   The two maps shipped read .theta and .Zr_m only. A new plug-in that uses
%   the day's readings reads .theta_h and .Zr_m_h. For the hourly series
%   R_obs the observer is called once per hour j, with .theta and .Zr_m of
%   hour j and .theta_h holding the readings up to j (NaN after); it must
%   return one value per call. Both maps use the coefficients fitted on
%   end-of-day pairs, at the close and hour by hour.

theta_s = lect.theta;
Zr_m    = lect.Zr_m;

E = Cs.estimator;
if isfield(E, 'model'); modelo = string(E.model); else; modelo = "affine"; end

switch modelo
    case "affine"
        R_hat_mm = fao.estimate_reserve_from_sensors(theta_s, Zr_m, theta_wp, E.a, E.b);

    case "affine_zr_slope"
        % M5: solo la pendiente depende de Zr (d = 0 en la funcion).
        assert(isfield(E, 'zr5'), 'sim_riego:estimador', ...
            ['Cs.estimator.model = "affine_zr_slope" sin coeficientes M5 ' ...
             '(Cs.estimator.zr5). Vuelva a ejecutar calibrate_sensor_estimator.m.']);
        p = E.zr5;
        R_hat_mm = fao.estimate_reserve_from_sensors_zr(theta_s, Zr_m, theta_wp, ...
            p.a, p.b, p.c, 0);

    case "funcion"
        % Observador escrito fuera del despachador (pruebas, prototipos): una
        % funcion o un handle en Cs.estimator.funcion que recibe (lect,
        % theta_wp, Cs.estimator) y devuelve la reserva [mm] con la forma de
        % lect.theta.
        assert(isfield(E, 'funcion'), 'sim_riego:estimador', ...
            'Cs.estimator.model = "funcion" exige Cs.estimator.funcion.');
        R_hat_mm = feval(E.funcion, lect, theta_wp, E);

    otherwise
        error('sim_riego:estimador', ...
            'Cs.estimator.model no reconocido: "%s". Opciones: affine, affine_zr_slope, funcion.', modelo);
end
end
