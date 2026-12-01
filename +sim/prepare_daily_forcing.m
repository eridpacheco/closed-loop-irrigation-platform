function [day, state] = prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state)
%PREPARE_DAILY_FORCING  First stage of the daily cycle: the day's forcing.
%
%   [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, ...
%                                            crop_curves, state)
%
%   Assembles the workspace of day k: the phenology of the day (Kcb, Kcmax, Zr,
%   fc), its hourly climate, the potential evaporation and transpiration, the
%   depletion fraction p and the two reserve thresholds the controller needs.
%
%   Hourly climate follows the "preceding hour" convention, so the day spans
%   rows (k-1)*24+2 to k*24+1 of cl.hourly. The daily ET0 and rainfall totals
%   are then recomputed as the sums of those shifted hours, rather than read
%   from cl.daily, so that the daily and hourly views agree. Rooting depth is
%   interpolated linearly within the day, holding constant on the last day.
%
%   The depletion fraction is adjusted to the evaporative demand,
%   p = p_base + 0.04 (5 - ETc), bounded to 0.1 to 0.8. Both the expression
%   and the bounds are given unnumbered in the text of FAO-56 Chapter 8,
%   p. 163, and the expression is repeated in note 2 of Table 22. With Cf.p_mode = "hourly" it is recomputed each hour from the
%   hourly ETc projected to a daily equivalent; otherwise the daily value is
%   repeated over the 24 hours.
%
%   The readily available reserve R_RAW follows Cs.controlador.raw_mode:
%   (1 - p) TAW under "fao56_p", or the Feddes P2 head converted to water
%   content under "theta_P2H". It is the controller's SET-POINT and it does not
%   reach fao.Water_Reserve_FAO56, which keeps its own (1 - p) TAW for Ks:
%   under "theta_P2H" the controller fires where the plant model is already
%   reducing transpiration. Deliberate, and documented in
%   cfg.config_controlador and fao.feddes_stress_theta.
%
%   The set-point uses only what is known when the controller decides, at the
%   start of day k on the reserve that closed day k-1: the evapotranspiration
%   of day k is not known until the day ends. So the p of the set-point is the
%   daily p of day k-1, the expression above with its bounds on the potential
%   ETc (T_pot + E_pot) of that day, and under "theta_P2H" P2 is interpolated
%   with the potential transpiration of day k-1. Day 1 has no previous day:
%   p_base unadjusted, the FAO-56 Table 22 value, which note 2 of the table
%   gives for ETc of about 5 mm/day; under "theta_P2H", P2H, the high-demand
%   end of the interpolation (Tp = r2H, 0.5 cm/day in cfg.feddes_catalog).
%   TAW is that of day k: the rooting depth comes from the crop curve, known
%   in advance. The p of the plant model (p_k, p_k_h) is not affected: the
%   plant model simulates the day with its actual inputs.
%
%   With a forecast controller (control.usa_prevision), day.ctx carries what it
%   needs and nothing else, so that the slot stays an interface:
%     .forecast  rainfall, ET0, u2 and RHmin of days k..k+H-1 and the window
%                length H, which shortens near the end of the season. Block 1
%                is TODAY AS A WHOLE, 00 to 24 UTC: the forecast is issued at
%                00 UTC and the controller decides on the reserve at the END of
%                the previous day, so the two frames match. The values come
%                from the TIGGE archive or, under the oracle
%                (control.fuente_prevision), from the observed season: the same
%                shifted hours the plant uses, and the u2 and RHmin that
%                fao.kcb_curve adjusted the plant's Kcb with.
%     .feno      what does not depend on the weather: tabulated Kcb, crop
%                height, whether FAO-56 Eq. 70 applies, and the daily and
%                hourly rooting depth. Never the Kcb, Kcmax or canopy cover
%                adjusted with the observed climate, which for future days
%                would hand the controller weather that has not happened.
%     .estado    the evaporative-layer reserve and the rooting depth carried
%                from the previous day.
%   The controller computes its set-point with the FAO-56 p, so raw_mode must
%   be "fao56_p" with it; anything else is an error.
%
%   Output:
%     day    the day's workspace: phenology, climate, potential ET, p, TAW,
%            R_fc_mm, R_RAW_mm and the previous depletions
%     state  updated with p_real_series(k) and p_real_hourly(k,:), and with
%            T_pot_prev_mm, the potential transpiration of day k that the
%            set-point of day k+1 needs under "theta_P2H"
%
%   See also fao.calc_potential_etc, fao.feddes_stress_theta,
%   sim.run_controller, clima.load_forecast_tigge.

global fid_log
logf = @(varargin) fprintf(fid_log, varargin{:});

% Extraer arrays de crop_curves
Kcb_day   = crop_curves.Kcb_day;
Kcmax_day = crop_curves.Kcmax_day;
Zr_day_cm = crop_curves.Zr_day_cm;
fc_vec    = crop_curves.fc_vec;

logf('\n--- DIA %d / %d [%s] ---\n', k, n_days, datestr(cl.daily.Time(k)));

%% (A) Parámetros del día k
Kcb_k   = Kcb_day(k);
Kcmax_k = Kcmax_day(k);
Zr_k_cm = Zr_day_cm(k);
Zr_k_m  = Zr_k_cm / 100;
fc_k    = fc_vec(k);
logf('  Kcb = %.3f | Kcmax = %.3f | Zr = %.1f cm | fc = %.2f\n', ...
        Kcb_k, Kcmax_k, Zr_k_cm, fc_k);

%% (B) Extraer clima del día k
if ismember('ET0_mm', cl.daily.Properties.VariableNames)
    ET0_k = cl.daily.ET0_mm(k);
else
    error('cl.daily no tiene columna ET0_mm');
end

if ismember('Prec_mm', cl.daily.Properties.VariableNames)
    P_mm = cl.daily.Prec_mm(k);
elseif isfield(cl, 'P')
    P_mm = cl.P(k);
else
    P_mm = 0.0;
end

% Datos horarios del día k (convención "preceding hour")
hora_ini = (k-1)*24 + 2;
hora_fin = k*24 + 1;

% Zr horaria: interpolación lineal intra-día
if k < n_days
    Zr_k_cm_h = Zr_day_cm(k) + (1:24)'/24 * (Zr_day_cm(k+1) - Zr_day_cm(k));
else
    Zr_k_cm_h = repmat(Zr_day_cm(k), 24, 1);
end
Zr_k_m_h = Zr_k_cm_h / 100;

% ET0 horario [mm/h]
ET0_hourly = cl.hourly.ET0_mm(hora_ini:hora_fin);

% Precipitación horaria [mm/h]
if ismember('Prec_mm', cl.hourly.Properties.VariableNames)
    Prec_hourly = cl.hourly.Prec_mm(hora_ini:hora_fin);
else
    Prec_hourly = ones(24,1) * P_mm / 24;
end

% Recalcular totales diarios coherentes con las horas desplazadas
ET0_k = sum(ET0_hourly);
P_mm  = sum(Prec_hourly);
Pe_mm = P_mm;

%% (C) Calcular E_pot y T_pot horarios
logf('  Calculando ETc horaria...\n');

TAW_mm  = 1000*(Cf.theta_fc - Cf.theta_wp) * Zr_k_m;
R_fc_mm = TAW_mm;

[T_pot_h, E_pot_h, out] = fao.calc_potential_etc(...
    Cs, Cf, ET0_k, ET0_hourly, Kcb_k, Kcmax_k, Zr_k_m, fc_k);

T_pot_mm = out.T_pot_diario_mm;
E_pot_mm = out.E_pot_diario_mm;

% Adjust p to the daily ET. The expression and its 0.1 to 0.8 bounds are
% unnumbered in FAO-56: text of Chapter 8, p. 163, and note 2 of Table 22.
p_k = Cf.p_base + 0.04*(5-(T_pot_mm + E_pot_mm));
p_k = max(0.1, min(0.8, p_k));
state.p_real_series(k) = p_k;

if Cf.p_mode == "hourly"
    ETc_h_daily_equiv = (T_pot_h + E_pot_h) * 24;
    p_k_h = Cf.p_base + 0.04*(5 - ETc_h_daily_equiv);
    p_k_h = max(0.1, min(0.8, p_k_h));
else
    p_k_h = repmat(p_k, 24, 1);
end
state.p_real_hourly(k,:) = p_k_h(:)';

% Consigna del controlador (R_RAW), solo con lo que se sabe al cerrar el dia
% k-1: el controlador decide al empezar el dia k (sim.run_controller, sobre
% W_Res_prev), y la ET del dia k no se conoce hasta que acaba. Se usa la del dia
% anterior (persistencia):
%   "fao56_p"   la p del dia anterior, state.p_real_series(k-1): la misma
%               expresion, con los mismos limites, sobre su T_pot + E_pot,
%               escrita ayer por esta funcion. Dia 1: p_base sin ajuste, el
%               valor del Cuadro 22 de FAO-56, tabulado para ETc ~ 5 mm/dia
%               (nota 2 del cuadro).
%   "theta_P2H" P2 interpolado con la T_pot del dia anterior. Dia 1: P2H, el
%               extremo de alta demanda de la interpolacion (Tp = r2H); con el
%               r2H del catalogo, 0,5 cm/dia, es lo que da una Tp de 5 mm/dia.
% El TAW si es el del dia k: la raiz sale de la curva del cultivo, conocida de
% antemano. La p del MODELO (p_k, p_k_h) no cambia: el modelo de prediccion
% simula el dia con sus entradas reales (sim.run_reserve_model).
if isfield(Cs.controlador, 'raw_mode') && Cs.controlador.raw_mode == "theta_P2H"
    if k == 1
        Tp_consigna_cm_d = Ch.selector_in.G.Feddes.r2H;
    else
        assert(isfield(state, 'T_pot_prev_mm') && isfinite(state.T_pot_prev_mm), ...
            'sim_riego:consigna', ...
            ['raw_mode "theta_P2H": el dia %d no tiene la T_pot del dia anterior en ' ...
             'state.T_pot_prev_mm. Llame a las etapas en orden, pasando el state ' ...
             'que devolvio el dia anterior.'], k);
        Tp_consigna_cm_d = state.T_pot_prev_mm / 10;
    end
    theta_P2_daily = fao.feddes_stress_theta(Tp_consigna_cm_d, Ch, Cf);
    R_RAW_mm = 1000*(theta_P2_daily - Cf.theta_wp) * Zr_k_m;
else
    if k == 1
        p_consigna = Cf.p_base;
    else
        p_consigna = state.p_real_series(k-1);
    end
    R_RAW_mm = (1 - p_consigna) * TAW_mm;
end
% La T_pot de hoy, para la consigna de manana.
state.T_pot_prev_mm = T_pot_mm;

%% Construir struct day
day = struct();
day.date        = cl.daily.Time(k);
day.Kcb_k       = Kcb_k;
day.Kcmax_k     = Kcmax_k;
day.Zr_k_cm     = Zr_k_cm;
day.Zr_k_m      = Zr_k_m;
day.fc_k        = fc_k;
day.ET0_k       = ET0_k;
day.P_mm        = P_mm;
day.Pe_mm       = Pe_mm;
day.ET0_hourly  = ET0_hourly;
day.Prec_hourly = Prec_hourly;
day.Zr_k_cm_h   = Zr_k_cm_h;
day.Zr_k_m_h    = Zr_k_m_h;
day.T_pot_h     = T_pot_h;
day.E_pot_h     = E_pot_h;
day.T_pot_mm    = T_pot_mm;
day.E_pot_mm    = E_pot_mm;
day.out         = out;
day.p_k         = p_k;
day.p_k_h       = p_k_h;
day.TAW_mm      = TAW_mm;
day.R_fc_mm     = R_fc_mm;
day.R_RAW_mm    = R_RAW_mm;
day.Dr_prev_mm  = state.Dr_prev_mm;
day.De_prev_mm  = state.De_prev_mm;

%% Ventana del controlador con prevision
% El tramo 1 es HOY ENTERO, de 00 a 24 UTC: la prevision se emite a las 00 UTC
% y el estado sobre el que decide el controlador es la reserva del FINAL del dia
% anterior, asi que los dos marcos coinciden (clima.load_forecast_tigge). La
% ventana cubre los dias k..k+H-1 y se acorta al final de la temporada.
% Solo lleva lo que no depende del clima -el Kcb TABULADO, la altura, si la
% Ec. 70 aplica, la raiz- ademas de la prevision: Kcb_day, Kcmax_day y fc_vec
% estan ajustados con el clima OBSERVADO, y darselos para dias futuros seria
% darle al controlador el tiempo que todavia no ha hecho.
if control.usa_prevision(Cs)
    % Con un if y no dentro del assert: MATLAB evalua todos sus argumentos, y el
    % mensaje leeria un campo que puede no existir.
    if isfield(Cs.controlador, 'raw_mode')
        assert(Cs.controlador.raw_mode == "fao56_p", 'sim_riego:controlador', ...
            ['El controlador con prevision calcula su consigna con p de FAO-56 y no ' ...
             'admite raw_mode = "%s": su consigna y R_RAW_mm divergirian en silencio.'], ...
            Cs.controlador.raw_mode);
    end
    H   = max(0, min(Cs.controlador.horizonte_dias, n_days - k + 1));
    idx = k + (0:H-1);
    if control.fuente_prevision(Cs) == "oraculo"
        [P_v, ET0_v, u2_v, RH_v] = local_ventana_observada(idx, cl, crop_curves);
    else
        P_v   = cl.forecast.P_mm(k, 1:H)';
        ET0_v = cl.forecast.ET0_mm(k, 1:H)';
        u2_v  = cl.forecast.u2(k, 1:H)';
        RH_v  = cl.forecast.RHmin(k, 1:H)';
    end
    % Raiz horaria de cada dia de la ventana, con la misma interpolacion que el
    % apartado (B) usa para hoy.
    Zr_m_h = zeros(H, 24);
    for jj = 1:H
        kk = idx(jj);
        if kk < n_days
            Zr_m_h(jj,:) = (Zr_day_cm(kk) + (1:24)/24 * (Zr_day_cm(kk+1) - Zr_day_cm(kk))) / 100;
        else
            Zr_m_h(jj,:) = Zr_day_cm(kk) / 100;
        end
    end
    mK = crop_curves.metaK;
    prevision = struct('P_mm', P_v, 'ET0_mm', ET0_v, 'u2', u2_v, 'RHmin', RH_v, 'H', H);
    feno = struct('Kcb_tab', mK.Kcb_tab_day(idx), 'h_m', crop_curves.h_day(idx), ...
                  'aplicar_ec70', mK.aplicar_ec70(idx), 'Zr_m_h', Zr_m_h, ...
                  'Zr_m', Zr_day_cm(idx) / 100);
    estado = struct('Rsl_mm', state.W_Res_SL_prev, 'Zr_prev_m', state.Zr_prev_m);
    day.ctx = struct('forecast', prevision, 'feno', feno, 'estado', estado);
end

end


function [P, ET0, u2, RHmin] = local_ventana_observada(idx, cl, crop_curves)
%LOCAL_VENTANA_OBSERVADA  La ventana del oraculo: lo que la planta vera esos dias.
%   Lluvia y ET0 son las sumas de las MISMAS horas desplazadas, y por la misma
%   rama, que el apartado (B) usa para el dia de hoy, asi que el tramo 1 es
%   exactamente day.P_mm y day.ET0_k. u2 y RHmin son los de fao.kcb_curve, de
%   donde salen el Kcb y el Kcmax de la planta.
n = numel(idx);
P = zeros(n, 1);
ET0 = zeros(n, 1);
tiene_P_h = ismember('Prec_mm', cl.hourly.Properties.VariableNames);
for jj = 1:n
    d = idx(jj);
    filas = (d-1)*24 + 2 : d*24 + 1;
    ET0(jj) = sum(cl.hourly.ET0_mm(filas));
    if tiene_P_h
        P(jj) = sum(cl.hourly.Prec_mm(filas));
    else
        if ismember('Prec_mm', cl.daily.Properties.VariableNames)
            P_d = cl.daily.Prec_mm(d);
        elseif isfield(cl, 'P')
            P_d = cl.P(d);
        else
            P_d = 0.0;
        end
        P(jj) = sum(ones(24,1) * P_d / 24);
    end
end
u2    = crop_curves.metaK.u2_day(idx);     u2    = u2(:);
RHmin = crop_curves.metaK.RHmin_day(idx);  RHmin = RHmin(:);
end
