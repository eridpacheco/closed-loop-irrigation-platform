function [R_next, Rsl_next, R_hourly, Rsl_hourly, E_actual_h, T_actual_h, DP_hourly, Rmax_hourly, residuo_mm, RO_hourly] = ...
    Water_Reserve_FAO56(R_prev, Rsl_prev, E_pot_h, T_pot_h, Cs, Cf, ET0_h, out, p_k, Prec_h, I_h, Zr_k_m_h, Zr_prev_m)
% WATER_RESERVE_FAO56  Hourly FAO-56 water balance of the plant model (SEMI-IMPLICIT).
%
%   [R_next, Rsl_next, R_hourly, Rsl_hourly, E_actual_h, T_actual_h, ...
%    DP_hourly, Rmax_hourly, residuo_mm, RO_hourly] = fao.Water_Reserve_FAO56( ...
%       R_prev, Rsl_prev, E_pot_h, T_pot_h, Cs, Cf, ET0_h, out, p_k, Prec_h, ...
%       I_h, Zr_k_m_h, Zr_prev_m)
%
% Advances the root-zone reserve R and the surface evaporative layer Rsl hour
% by hour over one day, with the FAO-56 equations: the water stress
% coefficient Ks, the evaporation reduction coefficient Kr, the reserve gained
% as the roots grow, and the exponential drainage submodel of AquaCrop recast
% in the reserve domain.
%
% This function always runs FREE: it is the plant model, and it never looks at
% the reference plant. Any feedback correction is applied afterwards, by
% sim.run_reserve_model, according to the run's feedback_mode.
%
% SEMI-IMPLICIT ordering. Within each hour, irrigation and rainfall are added
% to the reserve BEFORE Ks and Kr are evaluated. Evaluating them on the state
% at the start of the hour would make the crop suffer stress it no longer has,
% for one hour after every irrigation.
%
% Drainage follows Raes, as a normalised ratio of exponentials rather than a
% first-order decay:
%
%   DP = (tau/24) (R_max - TAW) [exp((R - TAW)/(1000 Zr)) - 1]
%                               / [exp((R_max - TAW)/(1000 Zr)) - 1]
%
% capped at the excess R - TAW, and zero below field capacity. The tau/24
% factor turns the daily rate constant into an hourly one. The surface layer
% drains by the same law with its own bounds.
%
% The surface layer is measured from the air-dry floor, 0.5*theta_WP, not from
% the wilting point: TEW = 1000 (theta_FC - 0.5 theta_WP) Ze (FAO-56 Eq. 73).
%
% INPUTS, in call order:
%   R_prev     initial root-zone reserve [mm]
%   Rsl_prev   initial reserve of the evaporative layer [mm]
%   E_pot_h    hourly potential evaporation [mm/h], 24x1
%   T_pot_h    hourly potential transpiration [mm/h], 24x1
%   Cs         simulation configuration; only Cs.log.silencio is read. When it
%              is true the function writes nothing to the log and raises no
%              warning: control.controller_forecast_rh runs this function as
%              its internal model tens of times per simulated day and keeps its
%              own count of the balance residuals. The plant calls it without
%              that field.
%   Cf         FAO-56 configuration
%   ET0_h      hourly ET0 [mm/h], 24x1
%   out        struct from fao.calc_potential_etc, supplying fw, few, Kcb and
%              Kcmax of the day
%   p_k        depletion fraction [-], scalar for the day or 24x1 hourly
%   Prec_h     hourly rainfall [mm/h], 24x1
%   I_h        hourly irrigation [mm/h], 24x1
%   Zr_k_m_h   hourly rooting depth [m], 24x1
%   Zr_prev_m  rooting depth at the end of the previous day [m], scalar
%
% OUTPUTS:
%   R_next       reserve at the end of the day [mm], scalar
%   Rsl_next     evaporative-layer reserve at the end of the day [mm], scalar
%   R_hourly     R at the START of each hour [mm], 24x1: element 1 is R_prev
%                and element 24 is the state entering hour 24, so the end of
%                the day is R_next and not R_hourly(24). The series is aligned
%                this way so that figures show no one-hour lag.
%   Rsl_hourly   Rsl at the start of each hour [mm], 24x1, same convention
%   E_actual_h   actual hourly evaporation [mm/h], 24x1
%   T_actual_h   actual hourly transpiration [mm/h], 24x1
%   DP_hourly    hourly deep percolation out of the root zone [mm/h], 24x1
%   Rmax_hourly  hourly maximum reserve, at saturation [mm], 24x1
%   residuo_mm   absolute residual of the full daily balance identity [mm],
%                scalar; archived by sim.run_reserve_model
%   RO_hourly    hourly surface runoff [mm/h], 24x1: the water above
%                saturation that the reserve cannot hold. With DP_hourly it is
%                the water the model counts as lost from the root zone
%
% REFERENCES:
%   - Allen et al. (1998), FAO-56
%   - Raes et al. (2009), AquaCrop: the exponential drainage submodel
global fid_log
if isempty(fid_log); fid_log = 1; end

% Modo silencioso: el controlador con prevision usa esta funcion como modelo
% interno y la evalua decenas de veces por dia simulado. La planta no pasa el
% campo y escribe como siempre.
silencio = isfield(Cs, 'log') && isfield(Cs.log, 'silencio') && Cs.log.silencio;
if silencio
    logf = @(varargin) [];
else
    logf = @(varargin) fprintf(fid_log, varargin{:});
end


%% ========================================================================
%% SECCIÓN 1: EXTRACCIÓN DE PARÁMETROS
%% ========================================================================

% Parámetros del suelo
theta_s = Cf.soil.theta_s;
theta_FC = Cf.theta_fc;     % Contenido a capacidad de campo [m³/m³]
theta_WP = Cf.theta_wp;     % Contenido en punto de marchitez [m³/m³]
theta_sat = Cf.soil.theta_s;    % Contenido a saturación [m³/m³]
tau = Cf.tau;                   % Característica de drenaje de Raes [día^-1]

% Parámetros FAO-56
Ze_m = Cf.Ze_m;               % Profundidad capa evaporante [m]
fw = out.fw;                      % Fracción mojada ajustada (con sombreado) [-]
few = out.few;                    % Fracción expuesta y mojada [-]
Kcmax_k = out.Kcmax_k;           % Kcmax del día [-] (para Ke corregido, Eq. 71)
Kcb_k = out.Kcb_k;               % Kcb ajustado del día [-]

% p_k puede ser escalar (diario) o vector 24x1 (horario)
if isscalar(p_k)
    p = repmat(p_k, 24, 1);
else
    p = p_k(:);
end

% Capa evaporante
Rsl_max = 1000 * (theta_s - 0.5*theta_WP) * Ze_m;
TEW = 1000 * (theta_FC - 0.5*theta_WP) * Ze_m;   % Agua total evaporable [mm]
REW = Cf.REW_mm;                              % Agua fácilmente evaporable [mm]
Rsl_REW = TEW - REW;

% Datos climáticos horarios del día
P_h = Prec_h(:);                  % Precipitación horaria [mm/h]
I_h = I_h(:);                     % Riego horario [mm/h]

% Verificación de riego
if sum(I_h) > 0
    logf('    Riego total: %.2f mm en %d horas\n', sum(I_h), sum(I_h > 0));
end

% Validar dimensiones
assert(length(P_h) == 24, 'P_h debe tener 24 elementos');
assert(length(I_h) == 24, 'I_h debe tener 24 elementos');
assert(length(E_pot_h) == 24, 'E_pot_h debe tener 24 elementos');
assert(length(T_pot_h) == 24, 'T_pot_h debe tener 24 elementos');
assert(length(ET0_h) == 24, 'ET0_h debe tener 24 elementos');

%% ========================================================================
%% SECCIÓN 2: INICIALIZACIÓN DE VECTORES
%% ========================================================================

R_hourly = zeros(24, 1);      % Reserva al final de cada hora [mm]
Rsl_hourly = zeros(24, 1);     % Agotamiento capa evaporante [mm]
E_actual_h = zeros(24, 1);    % Evaporación real [mm/h]
T_actual_h = zeros(24, 1);    % Transpiración real [mm/h]
DP_hourly = zeros(24, 1);     % Drenaje profundo [mm/h]
DPsl_hourly = zeros(24, 1);   % Drenaje profundo [mm/h]
Rmax_hourly = zeros(24, 1);  % Reserva máxima horaria [mm]
RO_hourly = zeros(24, 1);     % Escorrentía horaria [mm/h]
deltaR_hourly = zeros(24, 1);   % Cambio de reserva por crecimiento radicular [mm]


% Estados iniciales
R_k = R_prev;
Rsl_k = Rsl_prev;

Zr_k = Zr_k_m_h; 

%% ========================================================================
%% SECCIÓN 3: SIMULACIÓN HORARIA
%% ========================================================================

for h = 1:24
    % ====================================================================
    % PASO 1: APLICAR ENTRADAS DE AGUA (RIEGO + PRECIPITACIÓN)
    % ====================================================================
    % El riego y la lluvia llegan al inicio de la hora
    % Esto permite que Ks/Kr se calculen con el estado actualizado
    % Cálculo de parámetros derivados
    % Parámetros del cultivo (día actual)
                       % Profundidad radicular [m]
    if h == 1
        delta_Zr = Zr_k(1) - Zr_prev_m;
    else
        delta_Zr = Zr_k(h) - Zr_k(h-1);
    end
    TAW = 1000 * (theta_FC - theta_WP) * Zr_k_m_h(h);        % Agua total disponible [mm]
    R_RAW = (1 - p(h)) * TAW;                           % Umbral de estrés [mm]
    R_max = 1000 * (theta_sat - theta_WP) * Zr_k_m_h(h);    % Reserva máxima [mm]
    Rmax_hourly(h) = R_max;

    if delta_Zr > 0
        switch Cf.delta_Zr_mode
            case "fc"
                theta_ref_h = theta_FC;
            case "manual"
                theta_ref_h = Cf.theta_delta_Zr;
            case "current"
                theta_ref_h = theta_WP + R_k / max(1000 * Zr_k_m_h(h), 1e-9);
                theta_ref_h = max(theta_WP, min(theta_ref_h, theta_FC));
            otherwise
                error('sim_riego:config', ...
                    'Cf.delta_Zr_mode desconocido: "%s". Opciones: "fc", "manual", "current".', ...
                    Cf.delta_Zr_mode);
        end
        deltaR_hourly(h) = 1000*(theta_ref_h - theta_WP)*delta_Zr;
        R_k = R_k + deltaR_hourly(h);  % Incrementar reserva por crecimiento radicular
    end
    % Limitar por saturación (el exceso se pierde por escorrentía superficial)
    if R_k > R_max
        RO_hourly(h) = R_k-R_max;   %Escorrentía
        R_k = R_max;  % Escorrentía implícita
    end
    
    % Actualizar capa evaporante con entradas (SEMI-IMPLÍCITO: antes de Kr)
    Rsl_k = Rsl_k + P_h(h) + I_h(h) / max(fw,1e-9);
    Rsl_k = min(Rsl_k, Rsl_max);
    
    % ====================================================================
    % PASO 2: CALCULAR Ks CON RESERVA ACTUALIZADA (DESPUÉS DEL RIEGO)
    % ====================================================================
    entradas = I_h(h) + P_h(h);
    R_k = R_k + entradas;  % semi-implícito: entradas antes de Ks/DP
    if R_k > R_max
        RO_hourly(h) = RO_hourly(h) + (R_k - R_max);  % Contabilizar escorrentía por entradas
        R_k = R_max;
    end
    % Kr se evalúa con el estado actualizado en PASO 8 (sin duplicar entradas)

    if R_k >= R_RAW
        Ks = 1.0;
    else
        Ks = max(R_k / R_RAW, 0);  % No puede ser negativo
    end
    
    % ====================================================================
    % PASO 3: CALCULAR Kr CON Rsl ACTUALIZADO (DESPUÉS DE ENTRADAS)
    % ====================================================================
    
    if Rsl_k >= Rsl_REW
        % Etapa 1: evaporación a tasa potencial
        Kr = 1.0;
    else
        % Etapa 2: evaporación reducida linealmente
        Kr = max(Rsl_k / max(Rsl_REW, 1e-9), 0);
    end    
    
    % ====================================================================
    % PASO 4: EVAPOTRANSPIRACIÓN REAL
    % ====================================================================
    
    T_actual = Ks * T_pot_h(h);        % Transpiración real [mm/h]
    % FAO-56 Eq. 71: Ke = min(Kr*(Kcmax - Kcb), few*Kcmax)
    % Kr se aplica ANTES del min (al termino energetico), no despues.
    Ke_h = min(Kr * (Kcmax_k - Kcb_k), few * Kcmax_k);
    Ke_h = max(Ke_h, 0);
    E_actual = Ke_h * ET0_h(h);           % Evaporación real [mm/h]
    
    % Guardar valores
    T_actual_h(h) = T_actual;
    E_actual_h(h) = E_actual;
    
    % ====================================================================
    % PASO 5: DRENAJE PROFUNDO (Modelo de Raes)
    % ====================================================================
    
    if R_k > TAW
        % Numerador del exponente
        exp_num = exp((R_k - TAW) / (1000 * Zr_k(h))) - 1;
        
        % Denominador del exponente
        exp_den = exp((R_max - TAW) / (1000 * Zr_k(h))) - 1;
        
        % Protección contra división por cero
        if abs(exp_den) < 1e-10
            DP = 0;
        else
            % Drenaje HORARIO [mm/h]
            % Nota: tau/24 convierte de [día^-1] a [h^-1]
            DP = (tau/24) * (R_max - TAW) * (exp_num / exp_den);
            
            % Limitar: no puede drenar más de lo que excede TAW
            DP = min(DP, R_k - TAW);
        end
    else
        DP = 0;
    end
    
    DP = max(DP, 0);  % Asegurar no negatividad
    DP_hourly(h) = DP;
    
    % ====================================================================
    % PASO 6: APLICAR SALIDAS (ET + DRENAJE)
    % ====================================================================
    salidas = T_actual + E_actual + DP;
    R_k = R_k - salidas;
    
    % Limitar entre [0, R_max]
    R_k = max(0, min(R_k, R_max));
    
    % Guardar estado final de la hora
    R_hourly(h) = R_k;
    

    % ====================================================================
    % PASO 7: DRENAJE de la capa de evaporación (Modelo de Raes)
    % ====================================================================
    
    if Rsl_k > TEW
        % Numerador del exponente
        exp_num = exp((Rsl_k - TEW) / (1000 * Ze_m)) - 1;
        
        % Denominador del exponente
        exp_den = exp((Rsl_max - TEW) / (1000 * Ze_m)) - 1;
        
        % Protección contra división por cero
        if abs(exp_den) < 1e-10
            DP_sl = 0;
        else
            % Drenaje HORARIO [mm/h]
            % Nota: tau/24 convierte de [día^-1] a [h^-1]
            DP_sl = (tau/24) * (Rsl_max - TEW) * (exp_num / exp_den);
            
            % Limitar: no puede drenar más de lo que excede TEW
            DP_sl = min(DP_sl, Rsl_k - TEW);
        end
    else
        DP_sl = 0;
    end
    
    DP_sl = max(DP_sl, 0);  % Asegurar no negatividad
    DPsl_hourly(h) = DP_sl;
    % ====================================================================
    % PASO 8: ACTUALIZAR CAPA EVAPORANTE CON EVAPORACIÓN
    % ====================================================================

    Rsl_k = Rsl_k - DP_sl - E_actual / max(few,1e-9);
    Rsl_k = max(0, min(Rsl_k, Rsl_max));
    
    % Guardar estado
    Rsl_hourly(h) = Rsl_k;
end

%% ========================================================================
%% SECCIÓN 4: SALIDAS
%% ========================================================================

% Guardar estados finales del día (hora 24) antes de alinear series
R_end = R_hourly(end);
Rsl_end = Rsl_hourly(end);

% Alinear series al inicio de la hora (evita desfase temporal en gráficos)
R_hourly = [R_prev; R_hourly(1:end-1)];
Rsl_hourly = [Rsl_prev; Rsl_hourly(1:end-1)];

% Estados finales del día (hora 24)
R_next = R_end;
Rsl_next = Rsl_end;

%% ========================================================================
%% SECCIÓN 5: VERIFICACIONES Y MENSAJES
%% ========================================================================

% Verificar coherencia física
assert(R_next >= 0, 'Error: Reserva negativa (%.2f mm)', R_next);
assert(R_next <= R_max + 1e-6, 'Error: Reserva > R_max (%.2f > %.2f)', R_next, R_max);
assert(Rsl_next >= 0, 'Error: De negativo (%.2f mm)', Rsl_next);
assert(Rsl_next <= Rsl_max + 1e-6, 'Error: Rsl > Rsl_max (%.2f > %.2f)', Rsl_next, Rsl_max);

% Totales del día
T_total = sum(T_actual_h);
E_total = sum(E_actual_h);
DP_total = sum(DP_hourly);
DPsl_total = sum(DPsl_hourly);
ETc_total = T_total + E_total;
Entradas_total = sum(P_h) + sum(I_h);
RO_total = sum(RO_hourly);
deltaR_total = sum(deltaR_hourly);

% Residuo del balance de masa. Se calcula ANTES del bloque informativo para
% poder registrarlo siempre, no solo cuando incumple la tolerancia: la
% comprobación es un criterio de verificación de la plataforma, así que su
% resultado tiene que quedar en el archivo de la corrida y no en la consola.
% Es la identidad COMPLETA, con la escorrentía y el incremento por
% crecimiento radicular que la línea "Balance" de abajo no incluye.
balance_error = abs((R_next - R_prev) - (Entradas_total - ETc_total - DP_total - RO_total + deltaR_total));

% Mensaje informativo
logf('  [Balance FAO-56 - Lazo Abierto - Semi-Implícito]\n');
logf('    Entradas  = %.2f mm (P: %.2f + I: %.2f)\n', Entradas_total, sum(P_h), sum(I_h));
logf('    R_inicial = %.2f mm\n', R_prev);
logf('    R_final   = %.2f mm  (Δ = %+.2f mm)\n', R_next, R_next - R_prev);
logf('    T_total   = %.2f mm/día\n', T_total);
logf('    E_total   = %.2f mm/día\n', E_total);
logf('    ETc_total = %.2f mm/día\n', ETc_total);
logf('    DP_total  = %.2f mm/día\n', DP_total);
logf('    Balance   = %.2f mm (debe ≈ Δ)\n', Entradas_total - ETc_total - DP_total);
logf('    De_final  = %.2f mm  (%.1f%% de TEW)\n', Rsl_next, 100*Rsl_next/TEW);
logf('    Ks_prom   = %.3f  (estrés hídrico)\n', mean(T_actual_h ./ (T_pot_h + 1e-10)));
logf('    Kr_prom   = %.3f  (reducción evap.)\n', mean(E_actual_h ./ (E_pot_h + 1e-10)));
logf('    Residuo   = %.4f mm (tolerancia 0.01 mm)\n', balance_error);

% Verificación de balance de masa
% El residuo en mm sale como novena salida y sim.run_reserve_model lo archiva en
% results.FAO56.residuo_mm.
residuo_mm = balance_error;
if balance_error > 0.01  % Tolerancia de 0.01 mm
    if ~silencio
        warning('Error de balance de masa: %.4f mm', balance_error);
    end
    logf('    AVISO: residuo por encima de la tolerancia\n');
end

end
