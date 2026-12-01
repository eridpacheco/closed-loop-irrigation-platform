function params = soil_catalog(texture_name)
% SOIL_CATALOG  Van Genuchten-Mualem parameters from the HYDRUS-1D soil catalogue.
%   params = cfg.soil_catalog(texture_name)
%
%   Returns the van Genuchten-Mualem parameters of the named texture class, as
%   tabulated in the standard HYDRUS-1D catalogue (Carsel and Parrish, 1988).
%
%   Input:
%     texture_name - name of the texture class:
%       "sand", "loamy_sand", "sandy_loam", "loam", "silt", "silt_loam",
%       "sandy_clay_loam", "clay_loam", "silty_clay_loam", "sandy_clay",
%       "silty_clay", "clay"
%     The comparison is case-insensitive; an unknown name raises an error
%     listing the valid ones.
%
%   Output:
%     params - struct with fields theta_r, theta_s [-], alpha [1/cm], n [-],
%              K_sat [cm/day] and l [-].
%
%   Reference:
%     Carsel, R.F. and Parrish, R.S. (1988). Developing joint probability
%     distributions of soil water retention characteristics.
%     Water Resources Research, 24(5), 755-769.

%              texture          theta_r  theta_s  alpha    n      K_sat    l
names = ["sand"; "loamy_sand"; "sandy_loam"; "loam"; "silt"; "silt_loam"; ...
         "sandy_clay_loam"; "clay_loam"; "silty_clay_loam"; "sandy_clay"; ...
         "silty_clay"; "clay"];

data = [
    0.045,  0.43,  0.145,  2.68,  712.8,   0.5    % sand
    0.057,  0.41,  0.124,  2.28,  350.0,   0.5    % loamy_sand
    0.065,  0.41,  0.075,  1.89,  106.1,   0.5    % sandy_loam
    0.078,  0.43,  0.036,  1.56,   24.96,  0.5    % loam
    0.034,  0.46,  0.016,  1.37,    6.0,   0.5    % silt
    0.067,  0.45,  0.020,  1.41,   10.8,   0.5    % silt_loam
    0.100,  0.39,  0.059,  1.48,   31.44,  0.5    % sandy_clay_loam
    0.095,  0.41,  0.019,  1.31,    6.24,  0.5    % clay_loam
    0.089,  0.43,  0.010,  1.23,    1.68,  0.5    % silty_clay_loam
    0.100,  0.38,  0.027,  1.23,    2.88,  0.5    % sandy_clay
    0.070,  0.36,  0.005,  1.09,    0.48,  0.5    % silty_clay
    0.068,  0.38,  0.008,  1.09,    4.8,   0.5    % clay
];

idx = find(strcmpi(names, texture_name), 1);
if isempty(idx)
    valid = strjoin(names, ', ');
    error('cfg:soil_catalog', ...
        'Textura "%s" no encontrada. Opciones válidas: %s', ...
        texture_name, valid);
end

params.theta_r = data(idx, 1);
params.theta_s = data(idx, 2);
params.alpha   = data(idx, 3);
params.n       = data(idx, 4);
params.K_sat   = data(idx, 5);
params.l       = data(idx, 6);

end
