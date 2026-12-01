function [fc, Kcb_min] = calc_fc(Kcb, Kcmax, h, soil_condition)
% CALC_FC  Effective fraction of soil surface covered by the canopy.
%
%   [fc, Kcb_min] = fao.calc_fc(Kcb, Kcmax, h, soil_condition)
%
% Implements FAO-56 Eq. 76:
%
%   fc = [ (Kcb - Kc_min) / (Kc_max - Kc_min) ] ^ (1 + 0.5 h)
%
% The exponent carries the effect of plant height on how much of the surface
% the canopy shades.
%
% Inputs:
%   Kcb             basal crop coefficient [-] (scalar or [N x 1])
%   Kcmax           maximum crop coefficient [-] (scalar or [N x 1])
%   h               crop height [m] (scalar or [N x 1])
%   soil_condition  'dry' (default), 'wet' or 'very_dry'; sets Kc_min to
%                   0.15, 0.10 or 0.20. FAO-56 recommends Kc_min between 0.15
%                   and 0.20 for dry bare soil (Chapter 7, around Eq. 76).
%
% Outputs:
%   fc       covered fraction, in [0, 1] (scalar or [N x 1])
%   Kcb_min  the Kc_min value used
%
% A denominator below 1e-6 returns fc = 0 rather than dividing by zero.
%
%   See also fao.kcb_curve, fao.calc_potential_etc, sim.compute_crop_curves.

% ---------- 1) Validación de entradas ----------
if nargin < 4 || isempty(soil_condition)
    soil_condition = 'dry';  % Por defecto suelo seco
end

% Asegurar vectores columna
Kcb = Kcb(:);
Kcmax = Kcmax(:);
h = h(:);

% Verificar dimensiones consistentes
N = length(Kcb);
if length(Kcmax) == 1
    Kcmax = Kcmax * ones(N, 1);
elseif length(Kcmax) ~= N
    error('calc_fc: Kcmax debe ser escalar o tener longitud igual a Kcb');
end

if length(h) == 1
    h = h * ones(N, 1);
elseif length(h) ~= N
    error('calc_fc: h debe ser escalar o tener longitud igual a Kcb');
end

% ---------- 2) Definir Kcb_min según condición del suelo ----------
% FAO-56 recommends Kc_min between 0.15 and 0.20 for dry bare soil (p. 150)
switch lower(soil_condition)
    case 'wet'
        % Suelo recientemente mojado (riego/lluvia)
        Kcb_min = 0.10;
    case 'dry'
        % Suelo seco (valor estándar)
        Kcb_min = 0.15;
    case 'very_dry'
        % Suelo muy seco
        Kcb_min = 0.20;
    otherwise
        warning('calc_fc: soil_condition no reconocida. Usando "dry"');
        Kcb_min = 0.15;
end

% ---------- 3) Compute fc, FAO-56 Eq. 76 ----------
% Inicializar
fc = zeros(N, 1);

for i = 1:N
    % Evitar división por cero
    denom = Kcmax(i) - Kcb_min;
    
    if denom < 1e-6
        % Si Kcmax ≈ Kcb_min, no hay cobertura significativa
        fc(i) = 0;
        continue;
    end
    
    % Eq. 76, full form with the height exponent
    if h(i) > 0
        % Con ajuste por altura (para h > 0.1 m)
        exponent = 1 + 0.5 * h(i);
        fc(i) = ((Kcb(i) - Kcb_min) / denom)^exponent;
    else
        % Sin ajuste (h muy pequeña o cero)
        fc(i) = (Kcb(i) - Kcb_min) / denom;
    end
    
    % Limitar rango [0, 1]
    fc(i) = max(0, min(1, fc(i)));
end

% ---------- 4) Validación de salida ----------
% Durante etapa inicial, fc debe ser ≈ 0
idx_ini = Kcb <= (Kcb_min + 0.05);
if any(idx_ini)
    fc(idx_ini) = max(0, fc(idx_ini));
end

% Durante etapa media, fc debe ser ≈ 1
idx_med = Kcb >= (Kcmax - 0.10);
if any(idx_med)
    fc(idx_med) = min(1, fc(idx_med));
end

end