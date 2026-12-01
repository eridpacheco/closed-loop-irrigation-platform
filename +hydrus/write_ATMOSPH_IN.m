function write_ATMOSPH_IN(file_path, daily_fao, Ch)
% WRITE_ATMOSPH_IN  Writes ATMOSPH.IN for HYDRUS-1D, at hourly resolution.
%
%   hydrus.write_ATMOSPH_IN(file_path, daily_fao, Ch)
%
% Writes the 24 records of one day: the atmospheric boundary condition the
% reference plant sees, built from the FAO-56 forcing and the controller's
% irrigation.
%
% Inputs:
%   file_path  full path of the ATMOSPH.IN to write
%   daily_fao  struct with the day's hourly vectors, 24 elements each:
%                .Prec_hourly   rainfall [mm/h]
%                .riego_hourly  irrigation [mm/h]
%                .T_pot_hourly  potential transpiration [mm/h]
%                .E_pot_hourly  potential evaporation [mm/h]
%                .Zr_k_cm_h     rooting depth [cm]
%              All five are required; a missing one is an error.
%              Optional solute fields, absent when lChem is false, as
%              cfg.config_hydrus sets it:
%                .cI_hourly  [24 x NS] irrigation water concentrations
%                .cBot       [1 x NS] concentrations at the lower boundary
%   Ch         HYDRUS configuration. Only Ch.atmosph_in.hCritS_cm and
%              hCritA_cm are read, the surface pressure-head limits;
%              hCritA_cm is rounded to the cm and must be finite. The
%              thermal columns are written as fixed values (tTop = tBot = 20,
%              Ampl = 0) and ignore the thermal fields of Ch.atmosph_in, since
%              heat transport is switched off.
%
% Rainfall and irrigation are summed into one surface flux, since HYDRUS sees a
% single water input, and the depths in mm/h are converted to the cm/day the
% solver works in.
%
% Rewritten every day by sim.run_plant, and once per warm-up day by
% sim.run_spinup with no irrigation.
%
%   See also sim.run_plant, fao.calc_potential_etc, hydrus.write_PROFILE_DAT.
global fid_log
if isempty(fid_log); fid_log = 1; end

    C = Ch;  % Alias local de Ch.

    % ========================================================================
    % PASO 1: Extraer vectores horarios
    % ========================================================================
    
    % Verificar que daily_fao tenga los campos necesarios
    required_fields = {'Prec_hourly', 'riego_hourly', 'T_pot_hourly', ...
                       'E_pot_hourly', 'Zr_k_cm_h'};

    for i = 1:length(required_fields)
        if ~isfield(daily_fao, required_fields{i})
            error('write_ATMOSPH_IN: daily_fao no tiene campo %s', required_fields{i});
        end
    end

    % Extraer vectores horarios [mm/h] - 24x1
    Prec_hourly = daily_fao.Prec_hourly(:);      % Precipitación [mm/h]
    riego_hourly = daily_fao.riego_hourly(:);    % Riego [mm/h]
    T_pot_hourly = daily_fao.T_pot_hourly(:);    % Transpiración pot [mm/h]
    E_pot_hourly = daily_fao.E_pot_hourly(:);    % Evaporación pot [mm/h]

    % Concentraciones horarias [M/L] - 24xNS (opcional; ausente cuando lChem=false)
    if isfield(daily_fao, 'cI_hourly')
        cI_hourly = daily_fao.cI_hourly;
    else
        cI_hourly = zeros(24, 0);
    end
    NS = size(cI_hourly, 2);

    % Escalares
    Zr_k_cm_h = daily_fao.Zr_k_cm_h(:);

    % Concentraciones en el fondo (boundary condition inferior) - 1×NS
    if isfield(daily_fao, 'cBot')
        cBot = daily_fao.cBot;
    else
        cBot = zeros(1, NS);
    end
    
    % Verificar dimensiones
    n_hours = 24;
    if length(Prec_hourly) ~= n_hours || length(T_pot_hourly) ~= n_hours
        error('write_ATMOSPH_IN: Vectores horarios deben tener 24 elementos');
    end
    
    % ========================================================================
    % PASO 2: Conversión de unidades
    % ========================================================================
    % HYDRUS espera:
    %   - Prec, rSoil, rRoot: [L/T] = [cm/d] (tasas; manual 4.17, Tabla 12.9)
    %
    % Tenemos datos horarios [mm/h], los convertimos a tasas diarias [cm/d]:
    %   X [mm/h] → X / 10 [cm/h] → X / 10 * 24 [cm/d] = X * 2.4 [cm/d]
    %
    % Nota: cada registro vale para el intervalo que PRECEDE a su tAtm (manual
    %       4.17, Tabla 12.9): la tasa es la media de esa hora y se mantiene
    %       constante dentro de ella. HYDRUS no interpola entre registros, y
    %       ajusta su paso de tiempo para caer en cada tAtm (manual, §7.4.2).
    
    % Factor de conversión: mm/h → cm/d
    factor = 2.4;  % = 24 / 10
    
    % Entrada total de agua [mm/h] → [cm/d]
    Prec_cm = (Prec_hourly + riego_hourly) * factor;
    
    % Demandas atmosféricas [mm/h] → [cm/d]
    rSoil_cm_d = E_pot_hourly * factor;  % Evaporación potencial
    rRoot_cm_d = T_pot_hourly * factor;  % Transpiración potencial
    
    % ========================================================================
    % PASO 3: Abrir archivo ATMOSPH.IN
    % ========================================================================
    
    fid = fopen(file_path, 'w');
    if fid == -1
        error('write_ATMOSPH_IN: no se pudo abrir %s para escritura', file_path);
    end
    
    % Helper para true/false → 't'/'f'
    tf = @(b) ternary_tf(b);
    
    % ========================================================================
    % PASO 4: Escribir encabezado
    % ========================================================================
    
    fprintf(fid, 'Pcp_File_Version=4\n');
    fprintf(fid, '*** BLOCK I: ATMOSPHERIC INFORMATION  **********************************\n');
    fprintf(fid, '   MaxAL                    (MaxAL = number of atmospheric data-records)\n');
    fprintf(fid, '%7d\n', n_hours);   % 24 registros (uno por hora)
    
    % ========================================================================
    % PASO 5: Banderas de configuración
    % ========================================================================
    % DailyVar = f → No queremos que HYDRUS genere variaciones diarias automáticas
    %                Usamos nuestros propios datos horarios
    % SinusVar = f → No usar distribución sinusoidal
    % lLai     = f → No usar índice de área foliar
    % lBCCycles = f → No ciclos de boundary conditions
    % lInterc  = f → No intercepción por dosel
    
    fprintf(fid, ' DailyVar  SinusVar  lLai  lBCCycles lInterc lDummy  lDummy  lDummy  lDummy  lDummy\n');
    fprintf(fid, '       %c       %c       %c       %c       %c       f       f       f       f       f\n', ...
            tf(false), tf(false), tf(false), tf(false), tf(false));
    %       ↑ DailyVar = f (usamos datos horarios explícitos)
    
    % ========================================================================
    % PASO 6: Parámetro hCritS
    % ========================================================================
    % hCritS: presión máxima permitida en superficie del suelo [cm]
    % hCritA: presión crítica para flujo atmosférico [cm]
    
    hCritS_cm = 0;
    hCritA_cm = 100000;
    
    if isfield(C, 'atmosph_in') && isfield(C.atmosph_in, 'hCritS_cm')
        hCritS_cm = C.atmosph_in.hCritS_cm;
    end
    if isfield(C, 'atmosph_in') && isfield(C.atmosph_in, 'hCritA_cm')
        hCritA_cm = C.atmosph_in.hCritA_cm;
    end
    % La columna se escribe con %12d: se redondea al cm, y un NaN (hCritA_mode
    % "kelvin_season" sin pasar por cfg.config) seria un fichero que HYDRUS no lee.
    assert(isfinite(hCritA_cm) && hCritA_cm > 0, 'sim_riego:atmosph', ...
        'hCritA_cm debe ser finito y positivo; vale %g.', hCritA_cm);
    hCritA_cm = round(hCritA_cm);
    
    fprintf(fid, ' hCritS                 (max. allowed pressure head at the soil surface)\n');
    fprintf(fid, '%7g\n', hCritS_cm);
    
    % ========================================================================
    % PASO 7: Encabezado de columnas
    % ========================================================================
    % Cabecera dinámica: columnas base + NS pares cTop/cBot (intercalados) + RootDepth
    % HYDRUS-1D lee las concentraciones en formato INTERCALADO: cTop(s), cBot(s) por soluto
    fprintf(fid, '       tAtm        Prec       rSoil       rRoot      hCritA          rB          hB          ht        tTop        tBot        Ampl');
    for s = 1:NS
        fprintf(fid, '     cTop(%d)     cBot(%d)', s, s);
    end
    fprintf(fid, '   RootDepth\n');
    
    % ========================================================================
    % PASO 8: Parámetros térmicos (no usados en este caso)
    % ========================================================================
    tTop_degC = 20;
    tBot_degC = 20;
    rB = 0;
    hB = 0;
    ht = 0;
    Ampl_degC = 0;
    
    % ========================================================================
    % PASO 9: Escribir 24 líneas de datos (una por hora)
    % ========================================================================
    
    for h = 1:n_hours
        % Tiempo en fracción de día [1/24, 2/24, ..., 24/24]
        tAtm = (h) / 24.0;  % El fin de cada hora

        % Columnas base: tAtm, Prec, rSoil, rRoot, hCritA, rB, hB, ht, tTop, tBot, Ampl
        fprintf(fid, '%11.4f%12.6g%12.6g%12.6g%12d%12d%12d%12d%12.2g%12.2g%12.2g', ...
            tAtm, Prec_cm(h), rSoil_cm_d(h), rRoot_cm_d(h), hCritA_cm, ...
            rB, hB, ht, tTop_degC, tBot_degC, Ampl_degC);

        % Concentraciones intercaladas: cTop(s), cBot(s) por cada soluto
        % HYDRUS-1D espera formato intercalado, no agrupado
        for s = 1:NS
            fprintf(fid, '%12.4g%12.4g', cI_hourly(h, s), cBot(s));
        end

        fprintf(fid, '%12.2f\n', Zr_k_cm_h(h));
    end
    
    % ========================================================================
    % PASO 10: Escribir línea final
    % ========================================================================
    fprintf(fid, 'end*** END OF INPUT FILE ''ATMOSPH.IN'' **********************************\n');
    
    fclose(fid);
    
    % ========================================================================
    % PASO 11: Mensaje informativo
    % ========================================================================
    fprintf(fid_log, '  ✓ ATMOSPH.IN escrito con %d registros horarios\n', n_hours);
    
    % Estadísticas de resumen
    Prec_total = sum(Prec_hourly);
    riego_total = sum(riego_hourly);
    T_pot_total = sum(T_pot_hourly);
    E_pot_total = sum(E_pot_hourly);
    
    fprintf(fid_log, '    Precipitación total: %.2f mm\n', Prec_total);
    fprintf(fid_log, '    Riego total: %.2f mm\n', riego_total);
    fprintf(fid_log, '    T_pot total: %.2f mm\n', T_pot_total);
    fprintf(fid_log, '    E_pot total: %.2f mm\n', E_pot_total);
    
    % Identificar horas con riego
    idx_riego = find(riego_hourly > 0);
    if ~isempty(idx_riego)
        hora_inicio = idx_riego(1) - 1;
        hora_fin = idx_riego(end) - 1;
        fprintf(fid_log, '    Riego en horas: %02d:00 - %02d:59\n', hora_inicio, hora_fin);
    end
    
    % Identificar horas con concentraciones
    idx_conc = find(any(cI_hourly > 0, 2));
    if ~isempty(idx_conc)
        fprintf(fid_log, '    Nutrientes aplicados en %d horas\n', length(idx_conc));
        for s = 1:NS
            if any(cI_hourly(:,s) > 0)
                fprintf(fid_log, '      Soluto %d: max = %.4g\n', s, max(cI_hourly(:,s)));
            end
        end
    end
end

% ============================================================================
% FUNCIÓN AUXILIAR
% ============================================================================

function c = ternary_tf(b)
    % Convierte booleano a 't' o 'f' para HYDRUS
    if islogical(b)
        c = 't';
        if ~b, c = 'f'; end
    else
        c = 'f';
        if b ~= 0, c = 't'; end
    end
end
