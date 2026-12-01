function h = vg_theta_to_h(theta, theta_r, theta_s, alpha, n)
% VG_THETA_TO_H  Water content theta to pressure head h, inverse van Genuchten.
%
% SYNTAX:
%   h = hydrus.vg_theta_to_h(theta, theta_r, theta_s, alpha, n)
%
% INPUTS:
%   theta    volumetric water content [-]
%   theta_r  residual water content [-]
%   theta_s  saturated water content [-]
%   alpha    van Genuchten alpha [1/cm]
%   n        van Genuchten n [-]
%
% OUTPUT:
%   h        pressure head [cm]; NEGATIVE for suction
%
% INVERSE EQUATION:
%   Se = (theta - theta_r) / (theta_s - theta_r)
%   h  = -(1/alpha) [(Se^(-1/m) - 1)]^(1/n),   with m = 1 - 1/n
%
% NOTES:
%   - For theta >= theta_s it returns h = 0, saturation.
%   - For theta <= theta_r it returns a strongly negative head, -1e6 cm.
%   - This is the conversion behind the HYDRUS initial condition:
%     hydrus.write_PROFILE_DAT writes PROFILE.DAT in pressure head, so a
%     profile given as water content passes through here first.
%
%   See also hydrus.vg_h_to_theta, hydrus.write_PROFILE_DAT.

% Validación de entradas
if any(theta_r < 0) || any(theta_s < 0) || any(theta_r >= theta_s)
    error('Parámetros inválidos: 0 ≤ theta_r < theta_s ≤ 1');
end
if alpha <= 0 || n <= 1
    error('Parámetros inválidos: alpha > 0, n > 1');
end

% Calcular m según relación de Mualem
m = 1 - 1/n;

% Inicializar h con el tamaño de theta
h = zeros(size(theta));

% Caso 1: theta >= theta_s (saturación)
saturated = theta >= theta_s;
h(saturated) = 0;

% Caso 2: theta <= theta_r (extremadamente seco)
too_dry = theta <= theta_r;
h(too_dry) = -1e6;  % Valor muy negativo (extremadamente seco)

% Caso 3: theta_r < theta < theta_s (rango válido)
valid = ~saturated & ~too_dry;

if any(valid)
    % Calcular saturación efectiva (Se)
    Se = (theta(valid) - theta_r) ./ (theta_s - theta_r);
    
    % Limitar Se para evitar problemas numéricos
    Se = max(Se, 1e-10);  % Evitar Se = 0
    Se = min(Se, 1-1e-10); % Evitar Se = 1
    
    % Invertir ecuación de van Genuchten
    % Se = [1 + (alpha*|h|)^n]^(-m)
    % Se^(-1/m) = 1 + (alpha*|h|)^n
    % (alpha*|h|)^n = Se^(-1/m) - 1
    % |h| = 1/alpha * [(Se^(-1/m) - 1)^(1/n)]
    
    term1 = Se.^(-1/m) - 1;
    term1 = max(term1, 0);  % Evitar raíz de número negativo
    
    h_abs = (1/alpha) * (term1.^(1/n));
    
    % h es negativo (succión)
    h(valid) = -h_abs;
end

% Advertir si hay valores fuera de rango
if any(theta > theta_s + 0.01)
    warning('Hay valores de theta > theta_s (%.3f). Se forzaron a h = 0', theta_s);
end
if any(theta < theta_r - 0.01)
    warning('Hay valores de theta < theta_r (%.3f). Se forzaron a h muy negativo', theta_r);
end

end
