function [state, results] = run_sensing(k, Cs, day, state, results)
%RUN_SENSING  Fourth stage of the daily cycle: the virtual sensor readings.
%
%   [state, results] = sim.run_sensing(k, Cs, day, state, results)
%
%   Sits between the reference plant and the update of the controlled variable.
%   It is a stage of the loop in its own right - what the controller could ever
%   measure - and not a by-product of the plant: the full profile exists inside
%   the simulation, but only these point readings are available for feedback.
%
%   Consumes the hourly profile that sim.run_plant leaves in day.theta_hourly
%   and the node depths in day.z_profile_cm.
%
%   Updates:
%     state.theta_sensor_eod   end-of-day reading of the soft sensor's probe
%     state.theta_sensor_h     hourly series of that same probe
%     state.theta_sensor_hist  the last accepted end-of-day readings, which the
%                              stuck-probe check needs
%     results.hydrus.sensors{k}   readings of every configured sensor
%     results.FAO56.sensor_rechazo(k)  why the reading was rejected, if it was
%     state.y_eod   end-of-day value of a controlled variable read at a probe,
%                   theta or h, from the source feedback_mode admits
%                   (control.variable_spec); NaN when the variable is R
%     state.y_h     its 24 values over the day, end of each hour, unfiltered
%                   like y_eod; y_h(24) == y_eod when the day has 24 aligned
%                   values, NaN(24,1) otherwise. When the variable is R,
%                   sim.run_reserve_model sets it afterwards
%     state.horario.theta_s  the day's readings of the soft sensor's probe if
%                   the day's reading was accepted, the 24 fall at the end of
%                   hours 1 to 24 (day.horas_ok) and all are finite; NaN(24,1)
%                   otherwise. Accepted means the close passed
%                   sim.plausible_sensor; each hour is not range-checked
%
%   The readings are invalidated BEFORE any attempt to recompute them, so that
%   a day without a profile cannot leave yesterday's values alive.
%
%   PLAUSIBILITY CONTROL of the probe. Without it the loop would discard only a
%   NaN, so a STUCK probe -- a constant value, or one outside the soil's
%   physical range -- would pass the filter and be fed back; it is the
%   commonest failure of a field probe. Three checks, in sim.plausible_sensor,
%   with thresholds in Cs.estimator.validez (cfg.config): the physical range of
%   the case's soil, a window of days with no variation, and an impossible
%   hour-to-hour jump. A reading that fails is REJECTED -- left as NaN, so the
%   day propagates in open loop through the no-reading branch of
%   sim.run_reserve_model -- and never clipped. The warning is raised once per
%   run; the per-day reason is archived in results.FAO56.sensor_rechazo.
%
%   See also hydrus.calc_virtual_sensors, sim.run_reserve_model,
%   cfg.config_sensores, sim.plausible_sensor, sim.init_results.

global fid_log
logf = @(varargin) fprintf(fid_log, varargin{:});

% El aviso de rechazo sale UNA vez por corrida, como el de sim.run_reserve_model:
% el conteo por dia vive en results.FAO56.sensor_rechazo, que es donde la
% evidencia existe. Se rearma en el dia 1 de cada corrida.
persistent aviso_rechazo
if isempty(aviso_rechazo) || k <= 1; aviso_rechazo = false; end

% Las lecturas del estimador se invalidan ANTES de intentar recalcularlas: si
% este dia no hay perfil, no deben quedar vivas las del dia anterior.
state.theta_sensor_eod = NaN;
state.theta_sensor_h   = nan(24,1);
state.y_eod            = NaN;
state.y_h              = nan(24,1);
state.horario.theta_s  = nan(24,1);

if ~isfield(day, 'theta_hourly') || isempty(day.theta_hourly)
    results.hydrus.sensors{k} = [];
    return;
end

h_hourly = [];
if isfield(day, 'h_hourly'); h_hourly = day.h_hourly; end
sensors_day = hydrus.calc_virtual_sensors(Cs, day.theta_hourly, day.z_profile_cm, h_hourly);
results.hydrus.sensors{k} = sensors_day;

% Lectura de FIN DE DIA del sensor del estimador (feedback_mode="sensor_estimator").
% Se usa el ultimo valor horario para alinearlo con el perfil de fin de dia.
if ~isempty(sensors_day) && isfield(Cs,'estimator') && isfield(Cs.estimator,'sensor_id')
    ids_est = string({sensors_day.ID});
    j_est = find(ids_est == Cs.estimator.sensor_id, 1);
    if ~isempty(j_est) && ~isempty(sensors_day(j_est).values)
        theta_eod = sensors_day(j_est).values(end);
        theta_h   = nan(24,1);
        if numel(sensors_day(j_est).values) == 24
            theta_h = sensors_day(j_est).values(:);
        end

        % CONTROL DE PLAUSIBILIDAD. Sin el, una sonda pegada o fuera de rango
        % pasaria el filtro ~isnan de sim.run_reserve_model y realimentaria. Aqui
        % se RECHAZA -la lectura queda en NaN y el dia se propaga en lazo
        % abierto, por la rama sin lectura de sim.run_reserve_model-, nunca se
        % recorta.
        % El historial puede no existir en un estado construido a mano: la misma
        % guarda que usa la rama de aceptacion de abajo.
        if isfield(state, 'theta_sensor_hist'); hist_eod = state.theta_sensor_hist; else; hist_eod = []; end
        [motivo, detalle] = sim.plausible_sensor(Cs, theta_eod, theta_h, hist_eod);
        if isfield(results, 'FAO56') && isfield(results.FAO56, 'sensor_rechazo')
            results.FAO56.sensor_rechazo(k) = motivo;
        end
        % NaN es "no evaluado" (sin control configurado o desactivado) y ACEPTA:
        % si cayera en la rama de rechazo, la lectura se perderia en silencio,
        % que es exactamente el fallo que este control evita.
        if isnan(motivo) || motivo == 0
            state.theta_sensor_eod  = theta_eod;
            state.theta_sensor_h    = theta_h;
            % Lecturas en bruto, solo si se aceptan, si las 24 caen al final de
            % cada hora (day.horas_ok, sim.run_plant) y si las 24 son finitas: el
            % control de plausibilidad mira el cierre y el salto entre horas
            % finitas, no cada hora, asi que una hora NaN no lo hace fallar.
            if isfield(day, 'horas_ok') && day.horas_ok && all(isfinite(theta_h))
                state.horario.theta_s = theta_h;
            end
            if isfield(state, 'theta_sensor_hist') && isfinite(theta_eod)
                state.theta_sensor_hist = [state.theta_sensor_hist(2:end); theta_eod];
            end
        else
            logf('    [Sensor %s] lectura RECHAZADA el dia %d: %s\n', ...
                 Cs.estimator.sensor_id, k, detalle);
            if ~aviso_rechazo
                warning('sim_riego:sensores', ...
                    ['Dia %d: lectura del sensor "%s" rechazada por el control de ' ...
                     'plausibilidad (%s). Ese dia se propaga sin realimentacion; ' ...
                     'results.FAO56.sensor_rechazo lleva la cuenta de todos.'], ...
                    k, Cs.estimator.sensor_id, detalle);
                aviso_rechazo = true;
            end
        end
    end
end

% Variable controlada que no es la reserva: su valor de CIERRE del dia, de la
% fuente que admite feedback_mode (control.variable_spec). Lo lee el controlador
% del dia siguiente. La reserva sigue su propio camino, por
% state.W_Res_prev en sim.run_reserve_model.
if isfield(state, 'var_spec') && state.var_spec.name ~= "R"
    [state.y_eod, state.y_h] = local_variable_cierre(state.var_spec, sensors_day, ...
        results.hydrus.profiles(k), day);
end

if ~isempty(sensors_day)
    mean_val = mean(sensors_day(1).values);
    logf('    [Sensor %s]: media diaria %.3f (Rango %.1f-%.1f cm)\n', ...
        sensors_day(1).ID, mean_val, ...
        Cs.sensors(1).Depth_cm - Cs.sensors(1).Range_cm/2, ...
        Cs.sensors(1).Depth_cm + Cs.sensors(1).Range_cm/2);
end

end


function [y, y_h] = local_variable_cierre(spec, sensors_day, perfil, day)
%LOCAL_VARIABLE_CIERRE  End-of-day value of a controlled variable read at a probe,
%   and its series over the day.
%   "sensor": the probe's last hourly reading, and its 24 hourly readings.
%   "reference_plant": the end-of-day profile of the reference plant at the
%   probe depth, and each hourly profile at that depth. y_h follows the
%   convention of the probe, element j at the end of hour j, so y_h(24) == y.
%   NaN when there is none, never zero; y_h is NaN(24,1) unless the day has
%   24 hourly values at the end of hours 1 to 24 (day.horas_ok).
y = NaN;
y_h = nan(24, 1);
switch spec.source
    case "sensor"
        if isempty(sensors_day); return; end
        j = find(string({sensors_day.ID}) == spec.sensor_id, 1);
        if ~isempty(j) && ~isempty(sensors_day(j).values)
            y = sensors_day(j).values(end);
            if numel(sensors_day(j).values) == 24 && isfield(day, 'horas_ok') && day.horas_ok
                y_h = sensors_day(j).values(:);
            end
        end
    case "reference_plant"
        if spec.name == "theta"; p = perfil.theta; else; p = perfil.h; end
        if isempty(p) || isempty(perfil.z_cm); return; end
        y = hydrus.profile_value_at_depth(p(:), perfil.z_cm, spec.depth_cm);
        if spec.name == "theta"; campo = 'theta_hourly'; else; campo = 'h_hourly'; end
        if isfield(day, campo) && size(day.(campo), 2) == 24 && isfield(day, 'z_profile_cm') ...
                && isfield(day, 'horas_ok') && day.horas_ok
            y_h = hydrus.profile_value_at_depth(day.(campo), day.z_profile_cm, spec.depth_cm).';
        end
end
end
