function theta = vg_theta_at(h_value, unit, soil)
% VG_THETA_AT  Water content theta(h) from the van Genuchten-Mualem curve.
%   theta = fao.vg_theta_at(h_value, unit, soil)
%
%   h_value  suction, positive, in kPa or cm of water (see 'unit')
%   unit     "kPa" (default) or "cm"; case-insensitive
%   soil     struct {theta_r, theta_s, alpha (1/cm), n}
%   theta    volumetric water content [m3/m3]
%
%   Sign convention: the magnitude |h| is used, so pass the suction as a
%   positive number with the right unit rather than a negative pressure head.
%   Conversion: 1 kPa is 10.19716 cm of water. As in HYDRUS, alpha is in 1/cm
%   and h in cm, and n must exceed 1 for m = 1 - 1/n.
%
%   See also fao.theta_fc_wp_from_vg, hydrus.vg_h_to_theta,
%   hydrus.vg_theta_to_h.

    if nargin < 2 || isempty(unit), unit = "kPa"; end
    u = lower(string(unit));

    switch u
        case {"kpa"}
            h_cm = abs(h_value) * 10.19716;   % kPa -> cm H2O
        case {"cm","cmh2o","cm_h2o"}
            h_cm = abs(h_value);              % ya en cm
        otherwise
            error('vg_theta_at: unidad no reconocida. Usa "kPa" o "cm".');
    end

    % --- van Genuchten ---
    alpha = soil.alpha;    % 1/cm
    n     = soil.n;
    if n <= 1
        error('vg_theta_at: se requiere n>1 para m=1-1/n.');
    end
    m     = 1 - 1/n;

    Se    = 1 ./ (1 + (alpha .* h_cm).^n) .^ m;        % saturación efectiva
    theta = soil.theta_r + Se .* (soil.theta_s - soil.theta_r);
end