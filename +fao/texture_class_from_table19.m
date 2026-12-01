function [tex, idx] = texture_class_from_table19(theta_fc, theta_wp)
%TEXTURE_CLASS_FROM_TABLE19  Texture class of a soil, from FAO-56 Table 19.
%
%   [tex, idx] = fao.texture_class_from_table19(theta_fc, theta_wp)
%
%   Finds the row of FAO-56 Table 19 closest to the pair (theta_fc, theta_wp)
%   in the plane of those two water contents, and returns "coarse", "medium" or
%   "fine" together with the row index. The three sandy rows count as coarse,
%   the three finest as fine, and everything between as medium.
%
%   See also fao.table19_notes, fao.evap_layer_params.
T = fao.table19_notes();
d = hypot(theta_fc - T.theta_fc_mid, theta_wp - T.theta_wp_mid);
[~, idx] = min(d);

coarse_names = ["Arenoso","Arenoso Franco","Franco Arenoso"];
fine_names   = ["Franco Arcillo Limoso","Arcillo Limoso","Arcilloso"];

name = T.names(idx);
if any(name == coarse_names)
    tex = "coarse";
elseif any(name == fine_names)
    tex = "fine";
else
    tex = "medium";
end
end