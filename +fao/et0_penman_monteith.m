function ET0_mm = et0_penman_monteith(Tmax_C, Tmin_C, ea_kPa, Rn_MJ, u2_ms, P_kPa)
%ET0_PENMAN_MONTEITH  Daily reference evapotranspiration (FAO-56, Eq. 6).
%
%   ET0_mm = fao.et0_penman_monteith(Tmax_C, Tmin_C, ea_kPa, Rn_MJ, u2_ms, ...
%                                    P_kPa)
%
%   Inputs (scalars):
%     Tmax_C, Tmin_C  the day's temperature extremes [deg C]
%     ea_kPa          actual vapour pressure, daily mean [kPa]
%     Rn_MJ           daily net radiation at the surface [MJ/m2/day]
%     u2_ms           wind speed at 2 m, daily mean [m/s]
%     P_kPa           atmospheric pressure [kPa]
%
%   Output: ET0_mm [mm/day], floored at zero.
%
%   The function does NOT derive ea or Rn: it receives them already resolved,
%   because the humidity route (dew point or relative humidity) and the
%   radiation route (net radiation from the model, or estimated from incoming
%   solar radiation) depend on the data source and are the caller's decision.
%
%   Soil heat flux is taken as G = 0, which FAO-56 allows for daily
%   calculations (Eq. 42). Saturation vapour pressure follows Eq. 11, its
%   daily mean Eq. 12, the slope of the curve Eq. 13 and the psychrometric
%   constant Eq. 8. Reference: Allen et al. (1998), FAO-56.
%
%   Used to derive ET0 from the TIGGE forecast fields, where no ET0 product
%   exists; the historical runs take ET0 from Open-Meteo directly.
%
%   See also clima.load_forecast_tigge.

es_kPa = (local_e0(Tmax_C) + local_e0(Tmin_C)) / 2;      % Ec. 12
Tmean  = (Tmax_C + Tmin_C) / 2;
Delta  = 4098 * local_e0(Tmean) / (Tmean + 237.3)^2;     % Ec. 13
gamma  = 0.665e-3 * P_kPa;                               % Ec. 8

num = 0.408 * Delta * Rn_MJ + gamma * 900/(Tmean + 273) * u2_ms * (es_kPa - ea_kPa);
den = Delta + gamma * (1 + 0.34 * u2_ms);

ET0_mm = max(num / den, 0);

end

function e0 = local_e0(T_C)
%LOCAL_E0 Presion de saturacion de vapor a la temperatura dada [kPa] (Ec. 11).
e0 = 0.6108 * exp(17.27 * T_C ./ (T_C + 237.3));
end
