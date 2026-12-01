function out = evap_layer_params(theta_fc, theta_wp, Ze_m, method)
% EVAP_LAYER_PARAMS  REW and TEW of the surface evaporative layer.
%
%   out = fao.evap_layer_params(theta_fc, theta_wp, Ze_m, method)
%
%   TEW ALWAYS from the FAO-56 formula (Eq. 73, Chapter 7):
%       TEW = 1000 * (theta_FC - 0.5*theta_WP) * Ze
%   The 0.5 factor is the air-dry floor: the surface layer can dry well past
%   the wilting point.
%
%   REW by one of two methods, and in both clipped to TEW, since REW cannot
%   exceed it:
%
%   "aquacrop"  AquaCrop 7.1 reference manual, Chapter 3, Eq. 3.9b (pp. 3-85
%               and 3-86): REW = 1000 (theta_FC - theta_air-dry) Ze_surf, with
%               theta_air-dry = 0.5 theta_WP, the rule the manual states, and
%               Ze_surf = 0.04 m, the depth for which the manual reports
%               agreement with Ritchie's stage-I evaporation. Continuous in
%               theta_FC and built on the same water contents as TEW.
%   "table"     a weighted blend of the boxes of FAO-56 Table 19. Each texture
%               row of the table is a box in the (theta_FC, theta_WP) plane; the
%               distance from the given pair to each box is zero inside it, and
%               the rows are weighted by the inverse of that distance. The
%               blended REW is then clipped to the blended range. The rule is
%               this simulator's own, and it is a staircase in theta_FC.
%
%   Inputs:
%     theta_fc, theta_wp  water contents at field capacity and wilting point,
%                         scalars [m3/m3]
%     Ze_m                depth of the surface evaporative layer [m]
%     method              "aquacrop" or "table" (default "table";
%                         cfg.config passes Cf.rew_method)
%
%   Output:
%     out.REW_mm, out.TEW_mm    readily and totally evaporable water [mm]
%     out.bounds                the blended REW range, and the table's TEW
%                               range referred to Ze = 0.10 m
%     out.meta                  method and a note on how each was obtained
%
%   See also fao.table19_notes, fao.Water_Reserve_FAO56, cfg.config_fao.

if nargin<4 || isempty(method), method = "table"; end

% --- Chequeos ---
theta_fc = double(theta_fc);  theta_wp = double(theta_wp);  Ze_m = double(Ze_m);
assert(isscalar(theta_fc) && isscalar(theta_wp) && isscalar(Ze_m), ...
    'theta_fc, theta_wp y Ze_m deben ser escalares.');

% --- Tabla ---
T = fao.table19_notes();

% Forzar todo a columna
fc_min  = T.theta_fc_min(:);   fc_max  = T.theta_fc_max(:);
wp_min  = T.theta_wp_min(:);   wp_max  = T.theta_wp_max(:);
rew_min = T.rew_min(:);        rew_max = T.rew_max(:);      rew_mid = T.rew_mid(:);
t0_mid  = T.tew0p10_mid(:);    t0_min  = T.tew0p10_min(:);  t0_max  = T.tew0p10_max(:);

n = numel(fc_min);
assert(all([numel(fc_max),numel(wp_min),numel(wp_max), ...
            numel(rew_min),numel(rew_max),numel(rew_mid), ...
            numel(t0_mid),numel(t0_min),numel(t0_max)] == n), ...
       'table19_notes: longitudes inconsistentes.');

% === Distancia punto -> caja (0 si cae dentro) ===
dx = max([fc_min - theta_fc, zeros(n,1), theta_fc - fc_max], [], 2);
dy = max([wp_min - theta_wp, zeros(n,1), theta_wp - wp_max], [], 2);
d  = hypot(dx, dy);

% === Pesos (1/dist). Si todos d>0, mezcla suave; si entra en una caja, peso→∞ para esa caja.
w = 1 ./ max(d, 1e-9);
if ~isfinite(sum(w)) || sum(w)==0, w = ones(n,1)/n; else, w = w / sum(w); end

% REW por mezcla y acotado al rango mezclado
rew_mid_w = sum(w .* rew_mid);
rew_min_w = sum(w .* rew_min);
rew_max_w = sum(w .* rew_max);
REW_mm    = min(max(rew_mid_w, rew_min_w), rew_max_w);

% (Opcional) rango TEW de tabla (referido a Ze=0.10 m)
tew0_mid_w = sum(w .* t0_mid);
tew0_min_w = sum(w .* t0_min);
tew0_max_w = sum(w .* t0_max);

% === TEW por fórmula FAO-56 ===
TEW_mm = 1000 * (theta_fc - 0.5*theta_wp) * Ze_m;   % θ en m3/m3, Ze en m
TEW_mm = max(TEW_mm, 0);                            % seguridad

% === REW por AquaCrop (Ec. 3.9b): sustituye a la mezcla si se pide ===
method = string(method);
switch method
    case "table"
        % REW_mm ya es la mezcla de cajas calculada arriba
    case "aquacrop"
        Ze_surf_m = 0.04;                                   % AquaCrop 7.1, p. 3-86
        REW_mm = 1000 * (theta_fc - 0.5*theta_wp) * Ze_surf_m;
        REW_mm = max(REW_mm, 0);
    otherwise
        error('sim_riego:evap_layer', ...
            'Metodo de REW no reconocido: "%s". Opciones: "aquacrop", "table".', method);
end
REW_mm = min(REW_mm, TEW_mm + 1e-6);                % físico: REW ≤ TEW

% Salida
out = struct();
out.REW_mm = REW_mm;
out.TEW_mm = TEW_mm;
out.bounds = struct('REW_mm',     [rew_min_w, rew_max_w], ...
                    'TEW0p10_mm', [tew0_min_w, tew0_max_w], ...
                    'Ze_ref_m',   0.10, ...
                    'TEW0p10_mid', tew0_mid_w);
if method == "aquacrop"
    nota = 'REW AquaCrop 7.1 Ec. 3.9b (Ze_surf 0.04 m); TEW fórmula FAO-56';
else
    nota = 'REW mezcla de cajas del Cuadro 19; TEW fórmula FAO-56';
end
out.meta   = struct('method', method, 'note', nota);
end