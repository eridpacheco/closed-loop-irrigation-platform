function [theta_fc, theta_wp] = theta_fc_wp_from_vg(soil, h_fc_val, h_fc_unit, h_wp_val, h_wp_unit)
% THETA_FC_WP_FROM_VG  theta_FC and theta_WP from van Genuchten, at chosen heads.
%   [theta_fc, theta_wp] = fao.theta_fc_wp_from_vg(soil, h_fc_val, h_fc_unit, ...
%                                                  h_wp_val, h_wp_unit)
%
%   soil       struct {theta_r, theta_s, alpha (1/cm), n}
%   h_fc_val   suction at field capacity (e.g. 33 or 300)
%   h_fc_unit  "kPa" or "cm" (default "kPa")
%   h_wp_val   suction at wilting point (e.g. 1500 or 15000)
%   h_wp_unit  "kPa" or "cm" (default "kPa")
%
%   Both heads are evaluated through fao.vg_theta_at, so the retention curve
%   is the same one the reference plant uses.
%
%   See also fao.vg_theta_at, hydrus.calc_field_capacity_vg,
%   hydrus.calc_wilting_point_vg.

    if nargin < 3 || isempty(h_fc_unit), h_fc_unit = "kPa"; end
    if nargin < 5 || isempty(h_wp_unit), h_wp_unit = "kPa"; end

    theta_fc = fao.vg_theta_at(h_fc_val, h_fc_unit, soil);
    theta_wp = fao.vg_theta_at(h_wp_val, h_wp_unit, soil);
end