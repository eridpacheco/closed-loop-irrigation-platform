function [hCritA_cm, info] = hcrita_kelvin(RH_pct, T_C)
%HCRITA_KELVIN  Minimum surface pressure head from air humidity (HYDRUS-1D hCritA).
%
%   [hCritA_cm, info] = hydrus.hcrita_kelvin(RH_pct, T_C)
%
%   HYDRUS-1D limits the surface pressure head under atmospheric conditions to
%   hA, "determined from the equilibrium conditions between soil water and
%   atmospheric water vapor" (manual 4.17, Eq. 2.73), and gives it as a function
%   of the air humidity Hr (Eq. 2.74, p. 37; the same relation as Eq. 2.48):
%
%       hA = (R T / (M g)) ln(Hr)
%
%   with M = 0.018015 kg/mol, g = 9.81 m/s2 and R = 8.314 J/(mol K), the values
%   the manual gives. This function evaluates it at the MEAN relative humidity
%   and the MEAN temperature of the series it receives, the season of the run,
%   and returns the absolute value in cm, which is how ATMOSPH.IN takes hCritA.
%
%   Inputs:
%     RH_pct  relative humidity series [%], hourly
%     T_C     air temperature series [C], same length
%
%   Outputs:
%     hCritA_cm  absolute value of hA [cm], positive
%     info       struct with the means used (RH_mean_pct, T_mean_C) and N
%
%   A mean humidity of 100 % gives hA = 0, which cannot serve as a limit; the
%   function refuses it rather than returning it.
%
%   See also hydrus.write_ATMOSPH_IN, cfg.config_hydrus.

RH_pct = double(RH_pct(:));
T_C    = double(T_C(:));
assert(numel(RH_pct) == numel(T_C) && ~isempty(RH_pct), 'sim_riego:hcrita', ...
    'RH_pct y T_C deben tener la misma longitud y no estar vacias.');
ok = isfinite(RH_pct) & isfinite(T_C);
assert(any(ok), 'sim_riego:hcrita', 'No hay ningun par finito de humedad y temperatura.');

RH_mean = mean(RH_pct(ok));
T_mean  = mean(T_C(ok));
assert(RH_mean > 0 && RH_mean < 100, 'sim_riego:hcrita', ...
    'La humedad media debe estar en (0, 100) %%; vale %g.', RH_mean);

M = 0.018015;   % [kg/mol]
g = 9.81;       % [m/s2]
R = 8.314;      % [J/(mol K)]
hA_m = R * (T_mean + 273.15) / (M * g) * log(RH_mean / 100);   % [m], negativo
hCritA_cm = abs(100 * hA_m);

info = struct('RH_mean_pct', RH_mean, 'T_mean_C', T_mean, 'N', nnz(ok), ...
              'fuente', "HYDRUS-1D manual 4.17, Eq. 2.74, at the season means");
end
