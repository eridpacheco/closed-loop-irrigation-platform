function theta_wp = calc_wilting_point_vg(theta_r, theta_s, alpha, n, h_wp)
% CALC_WILTING_POINT_VG  theta_WP from the van Genuchten retention curve.
%
% Inputs:
%   theta_r  residual water content [cm3/cm3]
%   theta_s  saturated water content [cm3/cm3]
%   alpha    van Genuchten alpha [1/cm]
%   n        van Genuchten n [-]
%   h_wp     pressure head at wilting point [cm]; defaults to -15000 cm,
%            pF 4.2 or -1500 kPa
%
% Output:
%   theta_wp  water content at wilting point [cm3/cm3]
%
% cfg.config passes the Feddes P3 head instead of the default, so that the
% plant model's wilting point is the same one the reference plant uses to stop
% root water uptake.
%
%   See also hydrus.calc_field_capacity_vg, fao.vg_theta_at,
%   cfg.config_hydrus.

if nargin < 5 || isempty(h_wp)
    h_wp = -15000;  % Valor estándar (pF 4.2, -1500 kPa)
end

% Parámetro m de van Genuchten
m = 1 - 1/n;

% Saturación efectiva (ecuación de van Genuchten)
Se = (1 + (alpha * abs(h_wp))^n)^(-m);

% Contenido volumétrico en punto de marchitez
theta_wp = theta_r + (theta_s - theta_r) * Se;

end