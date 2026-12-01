function theta = vg_h_to_theta(h, theta_r, theta_s, alpha, n)
% VG_H_TO_THETA  Pressure head h to water content theta, van Genuchten.
%
% SYNTAX:
%   theta = hydrus.vg_h_to_theta(h, theta_r, theta_s, alpha, n)
%
% INPUTS:
%   h        pressure head [cm]; NEGATIVE for suction
%   theta_r  residual water content [-]
%   theta_s  saturated water content [-]
%   alpha    van Genuchten alpha [1/cm]
%   n        van Genuchten n [-]
%
% OUTPUT:
%   theta    volumetric water content [-]
%
% EQUATION:
%   Se = [1 + (alpha |h|)^n]^(-m),   theta = theta_r + (theta_s - theta_r) Se
%   with m = 1 - 1/n
%
% NOTES:
%   - For h >= 0, saturation, it returns theta_s.
%   - For strongly negative h it converges to theta_r.
%   - Inputs are validated: 0 <= theta_r < theta_s, alpha > 0 and n > 1.
%
%   See also hydrus.vg_theta_to_h, fao.vg_theta_at.

% Validación de entradas
if any(theta_r < 0) || any(theta_s < 0) || any(theta_r >= theta_s)
    error('Parámetros inválidos: 0 ≤ theta_r < theta_s ≤ 1');
end
if alpha <= 0 || n <= 1
    error('Parámetros inválidos: alpha > 0, n > 1');
end

% Calcular m según relación de Mualem
m = 1 - 1/n;

% Inicializar theta con el tamaño de h
theta = zeros(size(h));

% Para h >= 0 (saturación o encharcamiento)
saturated = h >= 0;
theta(saturated) = theta_s;

% Para h < 0 (succión)
unsaturated = h < 0;
if any(unsaturated)
    h_neg = abs(h(unsaturated));  % Trabajar con valores positivos
    
    % Calcular saturación efectiva (Se)
    Se = (1 + (alpha * h_neg).^n).^(-m);
    
    % Convertir a contenido volumétrico
    theta(unsaturated) = theta_r + (theta_s - theta_r) * Se;
end

end
