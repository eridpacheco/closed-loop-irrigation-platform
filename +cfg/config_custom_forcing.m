function Cs = config_custom_forcing(Cs)
%CONFIG_CUSTOM_FORCING  Manually prescribed climate forcing.
%
%   Cs = cfg.config_custom_forcing(Cs)
%
%   Used when Cs.forcing_mode = "custom". The user prescribes ET0, rainfall and
%   the supporting climate variables as vectors (daily) or matrices (hourly)
%   for every simulated day, which is how a controlled scenario is staged
%   without touching the climate files.
%
%   Resolution:
%     "daily"   n_days x 1 vectors, one value per day. ET0 is spread evenly
%               over 24 h; rainfall is concentrated at Prec_start_hour when
%               given, or spread evenly when it is NaN.
%     "hourly"  n_days x 24 matrices; column j is hour j, hour 1 being the
%               00:00 to 01:00 interval and hour 24 the 23:00 to 24:00 one.
%
%   The supporting climate variables (Tmax_C, Tmin_C, RHmin_pct, U2_ms) are
%   always daily n_days x 1 vectors whatever the resolution. They feed the
%   climatic adjustment of Kcb in fao.kcb_curve (FAO-56 Eq. 70), which is why
%   the wind speed is the one at 2 m.
%
%   The number of simulated days follows from the length of ET0_mm, or from its
%   number of rows when the resolution is hourly. If test mode is enabled the
%   run is capped at min(Cs.test_mode.days, that length).
%
%   cfg.config asserts that Prec_mm and ET0_mm cover the same number of days.
%
%   See also clima.load_timeseries, cfg.config, fao.kcb_curve.

%% Resolucion temporal de las forzantes
%   "daily"  : un valor por dia (ET0 se distribuye uniformemente en 24 h;
%              Prec se concentra en Prec_start_hour si se indica, o se
%              distribuye uniformemente si Prec_start_hour = NaN)
%   "hourly" : matriz n_days x 24 (24 intervalos horarios por dia)
Cs.custom_forcing.resolution = "daily";

%% Evapotranspiracion de referencia (ET0)
%   "daily"  : vector n_days x 1 [mm/dia]
%   "hourly" : matriz n_days x 24 [mm/h]
Cs.custom_forcing.ET0_mm = [0; 0; 0];

%% Precipitacion
%   "daily"  : vector n_days x 1 [mm/dia]
%   "hourly" : matriz n_days x 24 [mm/h]
Cs.custom_forcing.Prec_mm = [0; 0; 0];

%% Hora de inicio de precipitacion (solo resolucion "daily")
%   Vector n_days x 1 con hora de inicio (0-23).
%   NaN si no llueve ese dia o si se desea distribucion uniforme.
%   Cuando Prec_mm(k) > 0 y Prec_start_hour(k) no es NaN, toda la lluvia
%   del dia k se concentra en la hora indicada.
Cs.custom_forcing.Prec_start_hour = [NaN; NaN; NaN];

%% Variables climaticas de apoyo (siempre n_days x 1, diarias)
%  Usadas por kcb_curve para el ajuste climatico de Kcb (FAO-56 Eq.70)
Cs.custom_forcing.Tmax_C    = [25; 26; 25];   % Temperatura maxima diaria [C]
Cs.custom_forcing.Tmin_C    = [15; 14; 15];   % Temperatura minima diaria [C]
Cs.custom_forcing.RHmin_pct = [45; 42; 45];   % Humedad relativa minima [%]
Cs.custom_forcing.U2_ms     = [2.0; 2.0; 2.0]; % Velocidad del viento a 2 m [m/s]

end
