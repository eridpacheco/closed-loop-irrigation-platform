function theta_fc = calc_field_capacity_vg(theta_r, theta_s, alpha, n, h_fc)
% CALC_FIELD_CAPACITY_VG  theta_FC from the van Genuchten retention curve.
%
% Inputs:
%   theta_r  residual water content [cm3/cm3]
%   theta_s  saturated water content [cm3/cm3]
%   alpha    van Genuchten alpha [1/cm]
%   n        van Genuchten n [-]
%   h_fc     pressure head at field capacity [cm]; defaults to -336 cm,
%            which is 33 kPa, about pF 2.5
%
% Output:
%   theta_fc  water content at field capacity [cm3/cm3]
%
% cfg.config passes Cf.h_fc_cm explicitly, so the default applies only to
% direct calls. The flux-based alternative is
% hydrus.calc_field_capacity_twarakavi.
%
%   See also hydrus.calc_field_capacity_twarakavi, hydrus.calc_wilting_point_vg,
%   fao.vg_theta_at.

if nargin < 5 || isempty(h_fc)
    h_fc = -336;  % Valor estándar (pF 2.5)
end

% Parámetro m de van Genuchten
m = 1 - 1/n;

% Saturación efectiva (ecuación de van Genuchten)
Se = (1 + (alpha * abs(h_fc))^n)^(-m);

% Contenido volumétrico a capacidad de campo
theta_fc = theta_r + (theta_s - theta_r) * Se;

end