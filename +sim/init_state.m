function state = init_state(Cs, Ch, Cf, crop_curves, n_days)
%INIT_STATE  Initial state of the daily loop, before any spin-up.
%
%   state = sim.init_state(Cs, Ch, Cf, crop_curves, n_days)
%
%   Builds the state struct holding everything that persists between days: the
%   FAO-56 reserves, the HYDRUS initial condition, the sensor readings and the
%   auxiliary series.
%
%   The reserves start from Cf.initial.theta_fao over the minimum rooting
%   depth. The surface layer uses the FAO-56 air-dry floor, so its reserve is
%   measured from 0.5*theta_WP and not from theta_WP:
%
%       R    = 1000 (theta_0 - theta_WP)     Zr_min
%       Rsl  = 1000 (theta_0 - 0.5 theta_WP) Ze
%
%   The HYDRUS initial condition is left empty here. sim.run_spinup fills it,
%   and hydrus.write_PROFILE_DAT falls back to Ch.profile_dat.theta_init, the
%   uniform profile set in cfg.config, when it is empty. That is the no-spin-up
%   case.
%
%   Fields:
%     W_Res_prev, W_Res_SL_prev   root-zone and surface-layer reserves [mm]
%     Zr_prev_m                   rooting depth carried from the previous day
%     Dr_prev_mm, De_prev_mm      root-zone and evaporative-layer depletions
%     theta_init, h_init          HYDRUS profile carried between days
%     R_hydrus_mm                 reference-plant reserve of the day, NaN until
%                                 the plant has run
%     theta_sensor_eod            end-of-day reading of the soft sensor's probe
%     theta_sensor_h              hourly series of that same probe
%     y_h                         series over the day just closed of the
%                                 controlled variable, end of each hour
%     horario                     the day's hourly series R_pred, theta_s,
%                                 R_obs and R_hydrus (sim.run_controller);
%                                 y_h and all four start as NaN(24,1): the
%                                 controller of day 1 has no day behind it
%     simulation_ok               false once HYDRUS has failed
%     p_real_series, p_real_hourly, theta_mean_series   auxiliary series;
%                                 p_real_series(k-1) is also the p of the
%                                 controller's set-point on day k
%     T_pot_prev_mm               potential transpiration of the previous day,
%                                 NaN before day 1 (set-point under "theta_P2H")
%   Both set-point inputs are written by sim.prepare_daily_forcing.
%
%   Cs gives the controlled variable (control.variable_spec) and the window of
%   the stuck-probe check (Cs.estimator.validez). Ch is accepted for symmetry
%   with the other sim stages and not read. crop_curves is dereferenced once, for Zr_day_cm, and the value is
%   then unused, so it must still be a struct carrying that field.
%
%   See also sim.run_spinup, sim.init_results, fao.Water_Reserve_FAO56.

Zr_day_cm = crop_curves.Zr_day_cm;

%% Condiciones iniciales del balance hídrico FAO-56
theta_0_fao   = Cf.initial.theta_fao;
W_Res_prev    = 1000*(theta_0_fao - Cf.theta_wp)     * Cf.crop.Zr_min_m;
W_Res_SL_prev = 1000*(theta_0_fao - 0.5*Cf.theta_wp) * Cf.Ze_m;
Zr_prev_m     = Cf.crop.Zr_min_m;

%% Variables de estado FAO-56: Dr y De
Dr_prev_mm = 1000*(Cf.theta_fc - theta_0_fao) * Cf.crop.Zr_min_m;
De_prev_mm = 1000*(Cf.theta_fc - theta_0_fao) * Cf.Ze_m;

%% Condiciones iniciales HYDRUS (sin spin-up)
theta_init = [];
h_init     = [];

%% Vectores auxiliares
p_real_series     = Cf.p_base * ones(n_days, 1);
p_real_hourly     = Cf.p_base * ones(n_days, 24);
theta_mean_series = Cf.theta_fc * ones(n_days, 1);

%% Empaquetar struct state
state.W_Res_prev        = W_Res_prev;
state.W_Res_SL_prev     = W_Res_SL_prev;
state.Zr_prev_m         = Zr_prev_m;
state.Dr_prev_mm        = Dr_prev_mm;
state.De_prev_mm        = De_prev_mm;
state.theta_init        = theta_init;
state.h_init            = h_init;
state.R_hydrus_mm       = NaN;
state.theta_sensor_eod  = NaN;        % lectura fin de dia del sensor del estimador [m3/m3]
state.theta_sensor_h    = nan(24,1);  % serie horaria del mismo sensor [m3/m3]
% Variable controlada: se valida AQUI, antes del primer dia de HYDRUS, para que
% una configuracion imposible no se descubra tras el spin-up.
state.var_spec          = control.variable_spec(Cs);
state.y_eod             = NaN;        % cierre del dia anterior de theta o h en la sonda
% Series del dia que acaba de cerrar, al final de cada hora (elemento 24 = cierre).
% NaN hasta que cierra el primer dia: el controlador del dia 1 no tiene serie.
state.y_h               = nan(24,1);  % serie de la variable controlada (ctx.y_h)
state.horario.R_pred    = nan(24,1);  % prediccion libre del modelo de planta [mm]
state.horario.theta_s   = nan(24,1);  % lecturas aceptadas de la sonda del observador [m3/m3]
state.horario.R_obs     = nan(24,1);  % estimacion del observador, mapa de fin de dia [mm]
state.horario.R_hydrus  = nan(24,1);  % reserva de la planta de referencia [mm]
% Ultimas lecturas ACEPTADAS de fin de dia, las mas recientes al final. Solo
% existen para el control de sonda pegada: la varianza nula no se puede ver en un
% dia suelto. NaN = todavia no hay tantos dias.
%
% La LONGITUD sale de dias_pegada, no es fija: sim.plausible_sensor exige
% numel(hist) >= dias_pegada - 1 y, si no llega, no evalua. Con una longitud
% fija, subir dias_pegada por encima de ella desactivaria el control de sonda
% pegada sin un aviso.
n_hist = 5;
if isfield(Cs, 'estimator') && isfield(Cs.estimator, 'validez') && ...
        isfield(Cs.estimator.validez, 'dias_pegada')
    n_hist = max(n_hist, Cs.estimator.validez.dias_pegada - 1);
end
state.theta_sensor_hist = nan(n_hist,1);
state.simulation_ok     = true;
state.p_real_series     = p_real_series;
state.p_real_hourly     = p_real_hourly;
state.theta_mean_series = theta_mean_series;
% T_pot del dia anterior [mm], para la consigna de "theta_P2H"
% (sim.prepare_daily_forcing). NaN hasta que corre el dia 1.
state.T_pot_prev_mm     = NaN;

end
