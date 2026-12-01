function riego_hourly = controller_custom(day_idx, Cs)
%CONTROLLER_CUSTOM  Irrigation schedule prescribed by the user.
%
%   riego_hourly = control.controller_custom(day_idx, Cs)
%
%   Returns a 24x1 vector with the irrigation depth [mm/h] for each hour of day
%   day_idx, from the vectors in Cs.controlador.custom. There is no decision
%   logic: the schedule is applied as given, which is what makes it the tool
%   for staging a controlled experiment.
%
%   Resolution "daily":
%     Reads riego_mm(day_idx) [mm/day], hora_inicio(day_idx) and
%     duracion_h(day_idx), and spreads the depth evenly over the irrigation
%     hours. A NaN in hora_inicio or duracion_h falls back to the irrigation
%     system defaults, Cs.riego.hora_inicio and one hour. A riego_mm of zero or
%     NaN returns zeros. The start hour is clamped to 0 to 23 and the duration
%     to at least 0.01 h.
%
%   Resolution "hourly":
%     Reads row day_idx of the n_days x 24 matrix riego_mm directly; NaN
%     entries become zero.
%
%   In the daily branch the hourly vector is rescaled so that its sum is
%   exactly the prescribed depth. An event that would run past midnight is
%   therefore compressed into the hours left, not truncated, which is the
%   opposite of what distribute_drip does to the other controllers' doses.
%
%   Inputs:
%     day_idx  day index within the season (1-based)
%     Cs       simulation configuration
%
%   Output:
%     riego_hourly  24x1 vector [mm/h]
%
%   See also control.compute_daily_irrigation_mm, cfg.config_controlador.

custom = Cs.controlador.custom;

riego_hourly = zeros(24, 1);

if custom.resolution == "hourly"
    % --- Resolucion horaria: leer fila directamente ---
    riego_hourly = custom.riego_mm(day_idx, :)';
    riego_hourly(isnan(riego_hourly)) = 0;

else
    % --- Resolucion diaria: construir vector horario ---
    dose = custom.riego_mm(day_idx);

    % Si no hay riego o es NaN, devolver ceros
    if isnan(dose) || dose <= 0
        return;
    end

    % Hora de inicio: del vector custom, o default del sistema de riego
    if isfield(custom, 'hora_inicio') && length(custom.hora_inicio) >= day_idx ...
            && ~isnan(custom.hora_inicio(day_idx))
        hora = custom.hora_inicio(day_idx);
    else
        hora = Cs.riego.hora_inicio;
    end

    % Duracion: del vector custom, o default 1 hora
    if isfield(custom, 'duracion_h') && length(custom.duracion_h) >= day_idx ...
            && ~isnan(custom.duracion_h(day_idx))
        dur = custom.duracion_h(day_idx);
    else
        dur = 1;
    end

    % Validar rangos
    hora = max(0, min(23, hora));
    dur  = max(0.01, dur);  % evitar division por cero

    % Tasa uniforme durante el evento de riego [mm/h]
    rate = dose / dur;
    idx_start = floor(hora) + 1;  % MATLAB base-1

    % Horas completas de riego
    n_full = floor(dur);
    frac   = dur - n_full;

    for h = 1:n_full
        idx = idx_start + h - 1;
        if idx <= 24
            riego_hourly(idx) = rate;
        end
    end

    % Ultima hora parcial (si la duracion no es entera)
    if frac > 0
        idx = idx_start + n_full;
        if idx <= 24
            riego_hourly(idx) = rate * frac;
        end
    end

    % Normalizar para garantizar que el total sea exactamente 'dose' [mm]
    total = sum(riego_hourly);
    if total > 0
        riego_hourly = riego_hourly * (dose / total);
    end
end

end
