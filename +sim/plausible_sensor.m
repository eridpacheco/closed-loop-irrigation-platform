function [motivo, detalle] = plausible_sensor(Cs, theta_eod, theta_h, hist)
%PLAUSIBLE_SENSOR  Is this probe reading usable?
%
%   [motivo, detalle] = sim.plausible_sensor(Cs, theta_eod, theta_h, hist)
%
%   Without this check the loop would discard only a NaN reading, so a STUCK
%   probe -- a constant value, or one outside the soil's physical range -- would
%   pass the filter and be fed back into the controlled variable. It is the
%   commonest failure of a field probe.
%
%   INPUTS
%     Cs         simulation configuration; the thresholds are Cs.estimator.validez
%                (written by cfg.config from the case's own van Genuchten soil,
%                never from literals)
%     theta_eod  end-of-day reading of the soft sensor's probe [m3/m3]
%     theta_h    hourly series of that same probe, 24x1, NaN where missing
%     hist       the last ACCEPTED end-of-day readings, oldest first
%                (state.theta_sensor_hist); the stuck-probe check needs history,
%                since no single day shows zero variance
%
%   OUTPUT motivo
%     NaN  not evaluated: no thresholds configured (no Cs.estimator.validez),
%          validez.activo = false, or no reading at all. The
%          caller ACCEPTS in this case; treating it as a rejection would
%          silently drop readings, which is the very failure this check exists
%          to prevent.
%     0    accepted
%     1    outside the soil's physical range
%     2    stuck probe: today's reading and the last validez.dias_pegada - 1
%          ACCEPTED ones within validez.tol_pegada; after a rejection those
%          readings are not from consecutive days
%     3    impossible jump between two consecutive hours
%   detalle is a one-line reason for the log and the warning.
%
%   IT REJECTS, IT DOES NOT CLIP. The caller (sim.run_sensing) leaves a rejected
%   reading as NaN and the day propagates in open loop, through the no-reading
%   branch of sim.run_reserve_model. The reconstruction is NOT clipped
%   to a physical ceiling: high excursions of the reading can be real wettings.
%   Rejecting a reading and clipping one are not the same thing.
%
%   The thresholds are declared, not calibrated against a physical probe.
%
%   It lives in its own file, and not inside sim.run_sensing, so that it can be
%   audited on its own: an archived season can be passed through it to count
%   how many good readings it would reject.
%
%   See also sim.run_sensing, cfg.config, sim.init_results.

motivo = NaN;  detalle = "";
if ~isfield(Cs, 'estimator') || ~isfield(Cs.estimator, 'validez'); return; end
V = Cs.estimator.validez;
if isfield(V, 'activo') && ~V.activo; return; end
if ~isfinite(theta_eod); return; end   % sin lectura: rama sin lectura de run_reserve_model

motivo = 0;

% (1) Rango fisico del suelo, con el margen declarado en cfg.config.
if theta_eod < V.theta_min || theta_eod > V.theta_max
    motivo  = 1;
    detalle = sprintf('fuera del rango fisico [%.3f, %.3f]: %.4f', ...
                      V.theta_min, V.theta_max, theta_eod);
    return;
end

% (2) Sonda pegada: los ultimos dias ACEPTADOS mas el de hoy, todos iguales.
% hist solo guarda las lecturas aceptadas (sim.run_sensing), asi que tras un
% rechazo los dias comparados no son consecutivos.
n = V.dias_pegada;
if n >= 2 && numel(hist) >= n - 1
    ult = [hist(end-(n-2):end); theta_eod];
    if all(isfinite(ult)) && (max(ult) - min(ult)) <= V.tol_pegada
        motivo  = 2;
        detalle = sprintf('sonda pegada: %d dias con variacion <= %.1e (%.4f)', ...
                          n, V.tol_pegada, theta_eod);
        return;
    end
end

% (3) Salto entre dos horas consecutivas. Solo si hay serie horaria.
% DOS LIMITES DECLARADOS: al filtrar los NaN, dos horas separadas por un hueco se
% comparan como si fueran consecutivas; y no se mira el salto de una noche a
% otra, entre el cierre de ayer y la apertura de hoy, que para una sonda real es
% tan buen sitio para un escalon instrumental como cualquier otro.
d = abs(diff(theta_h(isfinite(theta_h))));
if ~isempty(d) && max(d) > V.salto_max_h
    motivo  = 3;
    detalle = sprintf('salto horario %.4f > %.3f', max(d), V.salto_max_h);
end
end
