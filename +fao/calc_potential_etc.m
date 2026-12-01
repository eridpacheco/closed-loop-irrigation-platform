function [T_pot_mm, E_pot_mm, out] = calc_potential_etc(...
    Cs, Cf, ET0_k, ET0_hourly, Kcb_k, Kcmax_k, Zr_k_m, fc_k)
% CALC_POTENTIAL_ETC  POTENTIAL evapotranspiration components, without Kr or Ks.
%
%   [T_pot_mm, E_pot_mm, out] = fao.calc_potential_etc(Cs, Cf, ET0_k, ...
%       ET0_hourly, Kcb_k, Kcmax_k, Zr_k_m, fc_k)
%
% Returns 24-element vectors, the daily totals distributed in proportion to
% hourly ET0. These are the potential demands written into ATMOSPH.IN: HYDRUS
% applies its own reductions according to the water actually in the profile,
% which is why no Kr and no Ks appear here.
%
% The chain, in FAO-56 terms:
%   fw    fraction of the surface wetted by the irrigation system. For drip,
%         the typical value in Cf.fw_irrig (FAO-56, Table 20, p. 149), or the
%         emitter geometry (n_emitters * W_wet)/(S_p * S_l) when those fields
%         are configured, which no cfg file does today; 1.0 for sprinkler and
%         surface systems. With Cs.riego.bajo_follaje true, fw is reduced by
%         the factor [1 - (2/3) fc], the general procedure FAO-56 gives on
%         p. 147 for emitters under the canopy, where the wetted soil receives
%         less energy; Example 34 (p. 151) applies it.
%   few   fraction simultaneously exposed and wetted, min(1 - fc, fw), FAO-56
%         Eq. 75.
%   Ke    potential evaporation coefficient, min(Kcmax - Kcb, few * Kcmax),
%         which is FAO-56 Eq. 71 with Kr = 1.
%   T_pot = Kcb * ET0,   E_pot = Ke * ET0.
%
% Inputs:
%   Cs          simulation configuration. With Cs.log.silencio true nothing
%               is written to the log and no warning is raised, as in
%               fao.Water_Reserve_FAO56
%   Cf          FAO-56 configuration
%   ET0_k       daily ET0 of day k [mm/day]
%   ET0_hourly  hourly ET0 [mm/h], 24 elements. An EMPTY vector gives a
%               uniform distribution over the day. It cannot be omitted: the
%               guard that was meant to allow that tests nargin against the
%               wrong position, so a five-argument call errors instead.
%   Kcb_k       Kcb of day k, already climate-adjusted
%   Kcmax_k     Kcmax of day k
%   Zr_k_m      rooting depth of day k [m]
%   fc_k        fraction of soil covered by the canopy [0-1]
%
% Outputs:
%   T_pot_mm  potential transpiration [mm/h], 24x1
%   E_pot_mm  potential evaporation [mm/h], 24x1
%   out       details, including fw, few, Ke_pot and the daily totals
%
% The hourly sums are asserted to equal the daily totals, and a warning is
% raised when the hourly ET0 sums to more than 5 % away from the daily value.
%
%   See also fao.calc_fc, fao.Water_Reserve_FAO56, hydrus.write_ATMOSPH_IN,
%   cfg.config_fao.
global fid_log
if isempty(fid_log); fid_log = 1; end

% Modo silencioso (Cs.log.silencio): el controlador con prevision evalua esta
% funcion para cada dia de su ventana. Sin el, el log mezclaria las demandas
% previstas con las de la planta. La planta no pasa el campo.
silencio = isfield(Cs, 'log') && isfield(Cs.log, 'silencio') && Cs.log.silencio;

% ========================================================================
% VALIDACIÓN DE ENTRADAS
% ========================================================================

% Si no se proporciona ET0_hourly o está vacío, usar distribución uniforme
if nargin < 4 || isempty(ET0_hourly)
    if ~silencio
        warning('calc_potential_etc: ET0_hourly no proporcionado. Usando distribución uniforme.');
    end
    ET0_hourly = ones(24,1) * ET0_k / 24;
end

% Asegurar que ET0_hourly sea vector columna de 24 elementos
ET0_hourly = ET0_hourly(:);
if length(ET0_hourly) ~= 24
    error('calc_potential_etc: ET0_hourly debe tener 24 elementos (uno por hora)');
end

% ========================================================================
% PASO 1: Calcular fw_riego (fracción mojada del SISTEMA DE RIEGO)
% ========================================================================
% Reference: FAO-56 Table 20 (p. 149) for the typical values of fw.

switch Cs.riego.tipo
    case 'aspersion'
        % Aspersión moja toda la superficie
        fw_riego = 1.0;
        metodo_fw_base = 'sprinkler (fw = 1.0)';
        
    case 'goteo'
        % Route A: from the emitter geometry, when it is configured. This is a
        % geometric definition of the wetted fraction, NOT an FAO-56 equation;
        % FAO-56 gives only the tabulated values of route B. None of the four
        % fields is set by any cfg file today, so route B is the one that runs.
        if isfield(Cf, 'n_emis') && isfield(Cf, 'W_wet') && ...
           isfield(Cf, 'S_p') && isfield(Cf, 'S_l')
            % fw = (n_emis × W_wet) / (S_p × S_l)
            n_emis = Cf.n_emis;  % emisores por planta
            W_wet = Cf.W_wet;    % diámetro mojado [m]
            S_p = Cf.S_p;        % espaciamiento en hilera [m]
            S_l = Cf.S_l;        % espaciamiento entre hileras [m]
            
            fw_riego = (n_emis * W_wet) / (S_p * S_l);
            fw_riego = min(fw_riego, 1.0);  % Físicamente no puede ser > 1
            metodo_fw_base = 'drip, from emitter geometry';
        else
            % Route B: typical value from FAO-56 Table 20 (p. 149).
            % Drip: 0.3 to 0.4.
            fw_riego = Cf.fw_irrig;
            metodo_fw_base = 'drip, typical value (FAO-56 Table 20)';
        end
        
    case 'gravedad'
        % Riego por gravedad/inundación moja toda la superficie
        fw_riego = 1.0;
        metodo_fw_base = 'surface irrigation (fw = 1.0)';
        
    otherwise
        % Valor configurado por defecto
        fw_riego = Cf.fw_irrig;
        metodo_fw_base = 'configured value';
end

% ========================================================================
% STEP 2: Adjust fw for canopy shading (emitters under the foliage)
% ========================================================================
% FAO-56, Chapter 7, p. 147: when the wetted soil lies under the vegetation it
% receives less energy, so fw is REDUCED. The manual proposes, as a general
% procedure, multiplying fw by [1 - (2/3) fc], and Example 34 (p. 151) applies
% it numerically. It carries no equation number.
%
% The factor tends to 1 as fc tends to 0, so it is applied with no threshold:
% no minimum canopy cover is needed, and the discontinuity that a threshold
% would introduce is avoided.

if Cs.riego.bajo_follaje
    fw = fw_riego * (1 - (2/3) * fc_k);
    fw = max(0, min(fw, 1.0));
    metodo_fw = sprintf('%s + under-canopy shading [1-(2/3)fc]', metodo_fw_base);
else
    fw = fw_riego;
    metodo_fw = metodo_fw_base;
end

% ========================================================================
% PASO 3: Calcular few (fracción expuesta Y mojada)
% ========================================================================
% Reference: FAO-56 Eq. 75 (p. 147)
%
% few = min(1 - fc, fw)
%
% Esta es la fracción del suelo que está:
%   1) EXPUESTA (no cubierta por vegetación): (1 - fc)
%   2) MOJADA por el riego: fw
%
% few es la que realmente puede evaporar, considerando ambos factores.

few = min(1 - fc_k, fw);

% ========================================================================
% PASO 4: Calcular Ke_pot (evaporación potencial)
% ========================================================================
% Referencia: Ecuación 71 (pág. 145)
%
% Para HYDRUS (POTENCIAL, sin Kr):
% Ke = min[(Kc_max - Kcb), few × Kc_max]
%
% Explicación:
%   - (Kc_max - Kcb): límite energético (energía disponible después de T)
%   - few × Kc_max: límite de área (solo la fracción expuesta y mojada)
%   - Se toma el mínimo de ambos

Ke_pot = min(Kcmax_k - Kcb_k, few * Kcmax_k);
Ke_pot = max(Ke_pot, 0);  % No puede ser negativo

% ========================================================================
% PASO 5: Componentes potenciales DIARIOS
% ========================================================================

T_pot_diario_mm = Kcb_k * ET0_k;         % Transpiración potencial [mm/d]
E_pot_diario_mm = Ke_pot * ET0_k;        % Evaporación potencial [mm/d]
ETc_pot_diario_mm = T_pot_diario_mm + E_pot_diario_mm; % ETc total [mm/d]

% ========================================================================
% PASO 6: DISTRIBUCIÓN HORARIA según ET0_hourly
% ========================================================================
% 
% Opción A: Distribución proporcional a ET0 horario
%
% La idea es que T_pot y E_pot siguen el patrón diurno de ET0.
% Si ET0 es máxima a mediodía, T_pot y E_pot también lo serán.
%
% Algoritmo:
%   1. Calcular suma de ET0_hourly para normalizar
%   2. Calcular factor de distribución para cada hora
%   3. Distribuir T_pot y E_pot proporcionalmente

% Suma de ET0 horario (debe ser ≈ ET0_k diario)
ET0_hourly_sum = sum(ET0_hourly);

% Un ET0_k no finito o negativo es un dato malo. Sin esta guarda la division de
% abajo da NaN, y `if NaN > 5` es FALSO, asi que el aviso que deberia saltar no
% salta y el dato malo sigue adelante en silencio. El cero SI se admite: la
% plantilla de config_custom_forcing.m lo usa (un dia sin demanda), y con
% ET0_k = 0 las potenciales salen cero; solo se omite la comparacion relativa.
assert(isfinite(ET0_k) && ET0_k >= 0, 'sim_riego:calc_potential_etc', ...
    'ET0_k debe ser finito y no negativo; vale %g.', ET0_k);

% Validación: advertir si la suma horaria difiere mucho de la diaria
if ET0_k > 0
    diff_pct = abs(ET0_hourly_sum - ET0_k) / ET0_k * 100;
else
    diff_pct = 0;
    if ET0_hourly_sum > 1e-6
        if ~silencio
            warning('calc_potential_etc: ET0_k = 0 pero la suma horaria vale %.2f mm.', ET0_hourly_sum);
        end
    end
end
if diff_pct > 5 && ~silencio
    warning(['calc_potential_etc: Suma de ET0_hourly (%.2f mm) difiere ' ...
             '%.1f%% del ET0_k diario (%.2f mm)'], ...
            ET0_hourly_sum, diff_pct, ET0_k);
end

% Si ET0_hourly_sum es cero (noche completa, caso raro), usar distribución uniforme
if ET0_hourly_sum < 1e-6
    if ~silencio
        warning('calc_potential_etc: ET0_hourly_sum ≈ 0. Usando distribución uniforme.');
    end
    factor_horario = ones(24,1) / 24;
else
    % Factor de distribución normalizado [0-1], suma = 1
    factor_horario = ET0_hourly / ET0_hourly_sum;
end

% Distribuir T_pot y E_pot horariamente [mm/h]
T_pot_mm = T_pot_diario_mm * factor_horario;  % Vector 24x1
E_pot_mm = E_pot_diario_mm * factor_horario;  % Vector 24x1

% Verificar que las sumas sean correctas
T_pot_sum_check = sum(T_pot_mm);
E_pot_sum_check = sum(E_pot_mm);

assert(abs(T_pot_sum_check - T_pot_diario_mm) < 1e-6, ...
       'Error: suma de T_pot horario (%.4f) ≠ T_pot diario (%.4f)', ...
       T_pot_sum_check, T_pot_diario_mm);
assert(abs(E_pot_sum_check - E_pot_diario_mm) < 1e-6, ...
       'Error: suma de E_pot horario (%.4f) ≠ E_pot diario (%.4f)', ...
       E_pot_sum_check, E_pot_diario_mm);

% ========================================================================
% PASO 7: Salida detallada
% ========================================================================

out = struct();
out.ET0_diario_mm    = ET0_k;              % ET0 diario total [mm/d]
out.ET0_hourly_mm    = ET0_hourly;         % ET0 horario [mm/h] - vector 24x1
out.Kcb_k            = Kcb_k;
out.Kcmax_k          = Kcmax_k;
out.fc_k             = fc_k;
out.fw_riego         = fw_riego;           % fw del sistema de riego (sin ajuste)
out.fw               = fw;                 % fw ajustado (con sombreado si aplica)
out.few              = few;
out.metodo_fw        = metodo_fw;
out.Ke_pot           = Ke_pot;

% Valores diarios (totales)
out.T_pot_diario_mm  = T_pot_diario_mm;    % Suma diaria [mm/d]
out.E_pot_diario_mm  = E_pot_diario_mm;    % Suma diaria [mm/d]
out.ETc_pot_diario_mm = ETc_pot_diario_mm; % Suma diaria [mm/d]

% Vectores horarios (24 elementos)
out.T_pot_hourly_mm  = T_pot_mm;           % Vector 24x1 [mm/h]
out.E_pot_hourly_mm  = E_pot_mm;           % Vector 24x1 [mm/h]
out.ETc_pot_hourly_mm = T_pot_mm + E_pot_mm; % Vector 24x1 [mm/h]

out.Zr_k_m           = Zr_k_m;
out.factor_horario   = factor_horario;     % Factores de distribución [0-1]

% ========================================================================
% PASO 8: Verificaciones de coherencia
% ========================================================================

% Verificar límites físicos
assert(few <= fw, 'Error: few > fw (%.3f > %.3f)', few, fw);
assert(few <= (1 - fc_k + 1e-6), 'Error: few > (1-fc) (%.3f > %.3f)', few, 1-fc_k);
assert(fw <= 1.0, 'Error: fw > 1.0 (%.3f)', fw);
assert(Ke_pot >= 0, 'Error: Ke_pot < 0 (%.3f)', Ke_pot);
assert(E_pot_diario_mm >= 0, 'Error: E_pot < 0 (%.3f)', E_pot_diario_mm);

% Verificar que vectores horarios sean no-negativos
assert(all(T_pot_mm >= 0), 'Error: valores negativos en T_pot_hourly');
assert(all(E_pot_mm >= 0), 'Error: valores negativos en E_pot_hourly');

% ========================================================================
% PASO 9: Mensaje informativo
% ========================================================================

if ~silencio
    fprintf(fid_log, '  [Potencial FAO-56 - Distribución Horaria]\n');
    fprintf(fid_log, '    fw_riego = %.2f (%s)\n', fw_riego, metodo_fw_base);
    if fw ~= fw_riego
        fprintf(fid_log, '    fw_ajust = %.2f (con sombreado, fc=%.2f)\n', fw, fc_k);
    end
    fprintf(fid_log, '    few      = %.2f (fracción expuesta Y mojada)\n', few);
    fprintf(fid_log, '    Ke_pot   = %.3f\n', Ke_pot);
    fprintf(fid_log, '    \n');
    fprintf(fid_log, '    TOTALES DIARIOS:\n');
    fprintf(fid_log, '      T_pot  = %.2f mm/d\n', T_pot_diario_mm);
    fprintf(fid_log, '      E_pot  = %.2f mm/d\n', E_pot_diario_mm);
    fprintf(fid_log, '      ETc_pot = %.2f mm/d (T + E)\n', ETc_pot_diario_mm);
    fprintf(fid_log, '    \n');
    fprintf(fid_log, '    DISTRIBUCIÓN HORARIA:\n');
    fprintf(fid_log, '      ET0_hourly suma = %.2f mm (vs %.2f diario, diff=%.1f%%)\n', ...
            ET0_hourly_sum, ET0_k, diff_pct);
    fprintf(fid_log, '      T_pot rango: [%.3f, %.3f] mm/h\n', min(T_pot_mm), max(T_pot_mm));
    fprintf(fid_log, '      E_pot rango: [%.3f, %.3f] mm/h\n', min(E_pot_mm), max(E_pot_mm));
end

end
