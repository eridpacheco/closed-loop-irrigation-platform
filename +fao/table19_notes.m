function T = table19_notes()
% TABLE19_NOTES  FAO-56 Table 19 in code: the ranges, plus their midpoints.
%
%   T = fao.table19_notes()
%
%   Typical soil water characteristics by texture class: field capacity and
%   wilting-point water contents, their difference, and the readily and totally
%   evaporable water of a surface layer (the latter tabulated for Ze = 0.10 m).
%   Every quantity comes as a minimum and a maximum, since the table gives
%   ranges, with the midpoints computed here.
%
%   The texture names are kept in Spanish, as in the Spanish edition of FAO-56
%   (FAO Riego y Drenaje 56), and are matched as strings by fao.texture_class_from_table19.
%
%   See also fao.evap_layer_params, fao.texture_class_from_table19.
names = [ ...
  "Arenoso"
  "Arenoso Franco"
  "Franco Arenoso"
  "Franco"
  "Franco Limoso"
  "Limoso"
  "Franco Arcillo Limoso"
  "Arcillo Limoso"
  "Arcilloso"];

theta_fc_min = [0.07 0.11 0.18 0.20 0.22 0.28 0.30 0.30 0.32]';
theta_fc_max = [0.17 0.19 0.28 0.30 0.36 0.36 0.37 0.42 0.40]';
theta_wp_min = [0.02 0.03 0.06 0.07 0.09 0.12 0.17 0.17 0.20]';
theta_wp_max = [0.07 0.10 0.16 0.17 0.21 0.22 0.24 0.29 0.24]';
dtheta_min   = [0.05 0.06 0.11 0.13 0.13 0.16 0.13 0.13 0.12]';
dtheta_max   = [0.11 0.12 0.15 0.18 0.19 0.20 0.18 0.19 0.20]';
rew_min      = [ 2   4   6   8   8   8   8   8   8]';
rew_max      = [ 7   8  10  10  11  11  11  12  12]';
tew0p10_min  = [ 6   9  15  16  18  22  22  22  22]';
tew0p10_max  = [12  14  20  22  25  26  27  28  29]';

theta_fc_mid = 0.5*(theta_fc_min + theta_fc_max);
theta_wp_mid = 0.5*(theta_wp_min + theta_wp_max);
rew_mid      = 0.5*(rew_min + rew_max);
tew0p10_mid  = 0.5*(tew0p10_min + tew0p10_max);

T = struct();
T.names         = names;
T.theta_fc_min  = theta_fc_min;  T.theta_fc_max  = theta_fc_max;
T.theta_wp_min  = theta_wp_min;  T.theta_wp_max  = theta_wp_max;
T.dtheta_min    = dtheta_min;    T.dtheta_max    = dtheta_max;
T.rew_min       = rew_min;       T.rew_max       = rew_max;
T.tew0p10_min   = tew0p10_min;   T.tew0p10_max   = tew0p10_max;
T.theta_fc_mid  = theta_fc_mid;  T.theta_wp_mid  = theta_wp_mid;
T.rew_mid       = rew_mid;       T.tew0p10_mid   = tew0p10_mid;

% (opcional) tabla para inspección
T.table = table(names, theta_fc_min, theta_fc_max, theta_wp_min, theta_wp_max, ...
                dtheta_min, dtheta_max, rew_min, rew_max, tew0p10_min, tew0p10_max);
end