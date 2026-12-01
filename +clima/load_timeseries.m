function cl = load_timeseries(Cs, Cf)
%LOAD_TIMESERIES  Climate series for the crop cycle, historical or synthetic.
%
%   cl = clima.load_timeseries(Cs, Cf)
%
%   Builds the climate structure that forces the whole run. Three mutually
%   exclusive sources, tested in this order:
%
%     1. Custom forcing (Cs.forcing_mode == "custom"): hourly or daily vectors
%        given in Cs.custom_forcing, for controlled experiments. It takes
%        precedence over test mode, which then only caps the number of days.
%     2. Test mode (Cs.test_mode.enabled): constant synthetic series over
%        Cs.test_mode.days.
%     3. Open-Meteo history (default): the site's hourly CSV under
%        data/clima/<location>/, from which the daily table is derived.
%
%   Output cl:
%     .timebase    "hour" or "day", from Cs.sim.timebase
%     .daily       timetable ET0_mm, Prec_mm, RHmin, U10max_ms, Tmax_C, Tmin_C
%     .hourly      timetable T_C, RH, U10_ms, Prec_mm, ET0_mm; the Open-Meteo
%                  branch also carries Rg_Wm2, Psurf_hPa and Rain_mm
%     .t           time axis of the per-step series
%     .ET0, .P     reference evapotranspiration and precipitation per step [mm]
%     .HRmin       hourly relative humidity series [%], on the hourly timebase
%     .Tmax, .Tmin, .RHmin, .U10max   daily fields, on the daily timebase
%     .n_sim_days  days to simulate (custom forcing only)
%
%   Which per-step fields are populated depends on the branch. Custom forcing
%   always returns them on the daily axis, whatever Cs.sim.timebase says. Test
%   mode and the Open-Meteo branch honour the timebase: on "hour" they fill .t,
%   .ET0, .P and .HRmin; on "day", .t, .ET0, .P, .Tmax, .Tmin, .RHmin and
%   .U10max. Despite its name, .HRmin holds the hourly relative humidity
%   series, not a daily minimum.
%
%   .daily always spans the complete crop cycle even when fewer days are
%   simulated, because fao.kcb_curve reindexes its time axis over the whole
%   cycle. The hourly table carries one extra timestamp (n*24 + 1) because the
%   daily loop reads hours (k-1)*24+2 to k*24+1.
%
%   Open-Meteo reports precipitation and ET0 as the sum over the hour BEFORE
%   each timestamp, and temperature, humidity and wind as instantaneous values.
%   So day k of the daily table sums the accumulated variables over the stamps
%   01:00 of day k to 00:00 of day k+1, as the daily loop does, while the daily
%   minimum, maximum and mean of the instantaneous ones use the stamps 00:00 to
%   23:00 of day k.
%
%   No wind field is exposed at 2 m: the logarithmic 10 m to 2 m conversion
%   (FAO-56 Eq. 47) is applied where wind affects the result, inside
%   fao.kcb_curve. ET0 arrives already computed from Open-Meteo, so wind does
%   not enter it on our side.
%
%   See also clima.load_forecast_tigge, sim.load_and_prepare_climate,
%   cfg.config_custom_forcing.

cl = struct();
cl.timebase = string(Cs.sim.timebase);
stage = Cf.crop.stage;
crop_cycle_days = stage.initial_days + stage.development_days + ...
                  stage.mid_days + stage.late_days;

% ==== MODO CUSTOM FORCING (vectores manuales) ====
% Tiene prioridad sobre test_mode para los datos climaticos.
% Si test_mode.enabled = true, se usa test_mode.days para limitar el
% numero de dias simulados; si no, se simulan todos los dias del vector.
if isfield(Cs, 'forcing_mode') && Cs.forcing_mode == "custom"
    cf = Cs.custom_forcing;

    % Determinar numero de dias del escenario custom
    if cf.resolution == "hourly"
        n_custom = size(cf.ET0_mm, 1);
    else
        n_custom = length(cf.ET0_mm);
    end

    % Si test_mode esta activo, limitar a test_mode.days
    if isfield(Cs, 'test_mode') && isfield(Cs.test_mode, 'enabled') && Cs.test_mode.enabled
        n_sim = min(Cs.test_mode.days, n_custom);
    else
        n_sim = n_custom;
    end

    t0 = datetime(Cs.crop.planting_date, 'InputFormat', 'dd-MM-yyyy');

    % cl.daily debe cubrir Dtot (ciclo completo del cultivo) para kcb_curve
    n_daily = max(n_sim, crop_cycle_days);
    t_daily = (t0 + days(0:n_daily-1)).';

    % ---- Vectores diarios (n_daily x 1), rellenados hasta n_sim ----
    ET0_daily  = zeros(n_daily, 1);
    Prec_daily = zeros(n_daily, 1);
    Tmax       = 25 * ones(n_daily, 1);
    Tmin       = 15 * ones(n_daily, 1);
    RHmin      = 45 * ones(n_daily, 1);
    U10max     = 2.0 * ones(n_daily, 1);  % se almacena como U10 para kcb_curve

    % Factor de conversion U2 -> U10 (inverso del usado en kcb_curve Eq.47)
    factor_wind = 4.87 / log(67.8*10 - 5.42);

    if cf.resolution == "hourly"
        for d = 1:n_sim
            ET0_daily(d)  = sum(cf.ET0_mm(d, :));
            Prec_daily(d) = sum(cf.Prec_mm(d, :));
        end
    else
        ET0_daily(1:n_sim)  = cf.ET0_mm(1:n_sim);
        Prec_daily(1:n_sim) = cf.Prec_mm(1:n_sim);
    end

    nn = min(n_sim, length(cf.Tmax_C));    Tmax(1:nn)  = cf.Tmax_C(1:nn);
    nn = min(n_sim, length(cf.Tmin_C));    Tmin(1:nn)  = cf.Tmin_C(1:nn);
    nn = min(n_sim, length(cf.RHmin_pct)); RHmin(1:nn) = cf.RHmin_pct(1:nn);
    % Convertir U2 a U10 para que kcb_curve reconvierta a U2 internamente
    nn = min(n_sim, length(cf.U2_ms));
    U10max(1:nn) = cf.U2_ms(1:nn) / factor_wind;

    cl.daily = timetable(t_daily, ET0_daily, Prec_daily, RHmin, U10max, Tmax, Tmin, ...
        'VariableNames', {'ET0_mm','Prec_mm','RHmin','U10max_ms','Tmax_C','Tmin_C'});
    cl.daily.Properties.DimensionNames{1} = 'Time';

    % ---- Serie horaria (n_sim*24 + 1 filas, compatible con offset de main.m) ----
    n_hourly = n_sim * 24 + 1;
    t_hourly = (t0 + hours(0:n_hourly-1)).';

    ET0_h  = zeros(n_hourly, 1);
    Prec_h = zeros(n_hourly, 1);
    T_hourly   = zeros(n_hourly, 1);
    RH_hourly  = zeros(n_hourly, 1);
    U10_hourly = zeros(n_hourly, 1);

    for d = 1:n_sim
        % Indices horarios del dia d (consistentes con main.m: hora_ini=(d-1)*24+2)
        idx = (d-1)*24 + 2 : d*24 + 1;

        if cf.resolution == "hourly"
            ET0_h(idx)  = cf.ET0_mm(d, :);
            Prec_h(idx) = cf.Prec_mm(d, :);
        else
            % ET0: distribucion uniforme en 24 h
            ET0_h(idx) = cf.ET0_mm(d) / 24;

            % Precipitacion: concentrar en hora indicada o distribuir uniforme
            if cf.Prec_mm(d) > 0
                if isfield(cf, 'Prec_start_hour') && length(cf.Prec_start_hour) >= d ...
                        && ~isnan(cf.Prec_start_hour(d))
                    prec_offset = floor(cf.Prec_start_hour(d)) + 1;
                    prec_idx = (d-1)*24 + 1 + prec_offset;
                    if prec_idx <= n_hourly
                        Prec_h(prec_idx) = cf.Prec_mm(d);
                    end
                else
                    Prec_h(idx) = cf.Prec_mm(d) / 24;
                end
            end
        end

        % Variables climaticas de apoyo (constantes durante el dia)
        T_mean_d = (Tmax(d) + Tmin(d)) / 2;
        T_hourly(idx)   = T_mean_d;
        RH_hourly(idx)  = RHmin(d);
        U10_hourly(idx) = U10max(d);
    end

    % Rellenar primer elemento (padding T00:00 del primer dia)
    if n_sim > 0
        T_hourly(1)   = (Tmax(1) + Tmin(1)) / 2;
        RH_hourly(1)  = RHmin(1);
        U10_hourly(1) = U10max(1);
    end

    cl.hourly = timetable(t_hourly, T_hourly, RH_hourly, U10_hourly, Prec_h, ET0_h, ...
        'VariableNames', {'T_C','RH','U10_ms','Prec_mm','ET0_mm'});
    cl.hourly.Properties.DimensionNames{1} = 'Time';

    % Serie por paso (dia)
    cl.t      = cl.daily.Time(1:n_sim);
    cl.ET0    = cl.daily.ET0_mm(1:n_sim);
    cl.P      = cl.daily.Prec_mm(1:n_sim);
    cl.Tmax   = cl.daily.Tmax_C(1:n_sim);
    cl.Tmin   = cl.daily.Tmin_C(1:n_sim);
    cl.RHmin  = cl.daily.RHmin(1:n_sim);
    cl.U10max = cl.daily.U10max_ms(1:n_sim);

    % Almacenar n_sim para que main.m limite el bucle correctamente
    cl.n_sim_days = n_sim;

    return;
end

% ==== MODO TEST (series sintéticas) ====
if isfield(Cs, 'test_mode') && isfield(Cs.test_mode, 'enabled') && Cs.test_mode.enabled
    n_days = Cs.test_mode.days;
    t0 = datetime(Cs.crop.planting_date,'InputFormat','dd-MM-yyyy');

    % cl.daily debe cubrir el ciclo completo del cultivo (Dtot días) para
    % que kcb_curve pueda reindexar su eje temporal sin error.
    n_daily = max(n_days, crop_cycle_days);
    t_daily = (t0 + days(0:n_daily-1)).';

    % cl.hourly necesita n_days*24 + 1 filas: main.m usa un desplazamiento
    % horario (hora_ini = (k-1)*24+2, hora_fin = k*24+1) que requiere un
    % timestamp adicional en la medianoche del día siguiente al último.
    n_hourly = n_days * 24 + 1;
    t_hourly = (t0 + hours(0:n_hourly-1)).';

    ET0_daily  = ones(n_daily, 1) * Cs.test_mode.ET0_mm;
    Prec_daily = ones(n_daily, 1) * Cs.test_mode.Prec_mm;
    RHmin  = ones(n_daily, 1) * Cs.test_mode.RHmin_pct;
    U10max = ones(n_daily, 1) * Cs.test_mode.U10_ms;
    Tmax   = ones(n_daily, 1) * Cs.test_mode.Tmax_C;
    Tmin   = ones(n_daily, 1) * Cs.test_mode.Tmin_C;

    cl.daily = timetable(t_daily, ET0_daily, Prec_daily, RHmin, U10max, Tmax, Tmin, ...
        'VariableNames', {'ET0_mm','Prec_mm','RHmin','U10max_ms','Tmax_C','Tmin_C'});
    cl.daily.Properties.DimensionNames{1} = 'Time';

    ET0_hourly  = ones(n_hourly, 1) * (Cs.test_mode.ET0_mm / 24);
    Prec_hourly = ones(n_hourly, 1) * (Cs.test_mode.Prec_mm / 24);
    RH_hourly   = ones(n_hourly, 1) * Cs.test_mode.RHmin_pct;
    U10_hourly  = ones(n_hourly, 1) * Cs.test_mode.U10_ms;
    T_hourly    = ones(n_hourly, 1) * ((Cs.test_mode.Tmax_C + Cs.test_mode.Tmin_C) / 2);

    cl.hourly = timetable(t_hourly, T_hourly, RH_hourly, U10_hourly, Prec_hourly, ET0_hourly, ...
        'VariableNames', {'T_C','RH','U10_ms','Prec_mm','ET0_mm'});
    cl.hourly.Properties.DimensionNames{1} = 'Time';

    if cl.timebase == "hour"
        cl.t = cl.hourly.Time;
        cl.ET0 = cl.hourly.ET0_mm;
        cl.P = cl.hourly.Prec_mm;
        cl.HRmin = cl.hourly.RH;
        % Ver nota sobre el viento en la rama de clima real: la conversion
        % 10 m -> 2 m vive en fao.kcb_curve, no aqui.
    else
        % cl.t solo cubre n_days (los días de test), no Dtot
        cl.t = cl.daily.Time(1:n_days);
        cl.ET0 = cl.daily.ET0_mm(1:n_days);
        cl.P = cl.daily.Prec_mm(1:n_days);
        cl.Tmax = cl.daily.Tmax_C(1:n_days);
        cl.Tmin = cl.daily.Tmin_C(1:n_days);
        cl.RHmin = cl.daily.RHmin(1:n_days);
        cl.U10max = cl.daily.U10max_ms(1:n_days);
    end
    return;
end

% Ventana de simulación (ESTO SE DEJA IGUAL)
dias = crop_cycle_days;
t0 = datetime(Cs.crop.planting_date,'InputFormat','dd-MM-yyyy');
t1 = t0 + days(dias); 
% t1 es exactamente la medianoche del día final.

% Carpeta del sitio
root     = Cs.paths.root_dir;
climadir = fullfile(root,'data','clima');
site_dir = resolve_site_dir(climadir, Cs.crop.location);

f_hourly = pick_first(site_dir, 'historico_horario_*.csv');

% Fichero de clima efectivamente usado. Se registra porque pick_first elige el
% mas reciente por fecha de modificacion, no por nombre: con dos ficheros que
% casan con el patron en la misma carpeta, la corrida cambiaria de forzamiento
% sin avisar. Queda en el log y en results.meta, de modo que el archivo de la
% corrida diga con que clima se hizo.
cl.source_file = f_hourly;
global fid_log %#ok<GVMIS>
if ~isempty(fid_log) && fid_log > 0
    fprintf(fid_log, '   Clima horario: %s\n', f_hourly);
end

% ===== HORARIO =====
Thour = read_openmeteo_csv(f_hourly,'hourly');
Thour.Properties.VariableNames = matlab.lang.makeValidName(Thour.Properties.VariableNames);
mapH = struct( ...
 'T_C','temperature_2m', ...
 'RH','relative_humidity_2m', ...
 'Rg_Wm2','shortwave_radiation', ...
 'U10_ms','wind_speed_10m', ...
 'Psurf_hPa','surface_pressure', ...
 'Prec_mm','precipitation', ...
 'Rain_mm','rain', ...
 'ET0_mm','et0_fao_evapotranspiration');
Thour = unify_by_pattern(Thour, mapH);

% --- Ventana horaria alineada al dataset ---
% Inicio: t0 (incluye 00:00 del día inicial)
% Fin:    <= t1 (incluye 00:00 del día siguiente)
Thour = Thour(Thour.Time >= t0 & Thour.Time <= t1, :);
check_hourly_continuity(Thour, t0, t1, f_hourly);
if ~isempty(fid_log) && fid_log > 0
    fprintf(fid_log, '   Continuidad del clima horario verificada: %d horas\n', height(Thour));
end
% -------------------------------------------

% ===== DIARIO (derivado desde horario) =====
Tday = aggregate_daily_from_hourly(Thour);
Tday = Tday(Tday.Time >= t0 & Tday.Time < t1, :);

% Guardar completos
cl.daily  = Tday;
cl.hourly = Thour;

% ===== Serie por paso =====
if cl.timebase == "hour"
    cl.t   = Thour.Time;
    cl.ET0 = fill0(Thour.ET0_mm);
    P = Thour.Prec_mm;
    use_rain = isnan(P) | (P==0 & ~isnan(Thour.Rain_mm));
    P(use_rain) = Thour.Rain_mm(use_rain);
    cl.P = fill0(P);
    cl.HRmin = Thour.RH;
    % (No se expone un campo de viento a 2 m: la conversion del perfil
    % logaritmico 10 m -> 2 m (FAO-56 Ec. 47) se aplica donde el viento influye
    % en el resultado, dentro de fao.kcb_curve. ET0 llega ya calculada de
    % Open-Meteo, asi que el viento no interviene en ella por nuestra parte.)
else
    cl.t    = Tday.Time;
    cl.ET0  = fill0(Tday.ET0_mm);
    cl.P    = fill0(Tday.Prec_mm);
    cl.Tmax = Tday.Tmax_C;
    cl.Tmin = Tday.Tmin_C;
    cl.RHmin = Tday.RHmin;
    cl.U10max = Tday.U10max_ms;
end
end

% ----------------- helpers -----------------

function site_dir = resolve_site_dir(base_dir, ubicacion)
lst = dir(base_dir); lst = lst([lst.isdir]);
names = setdiff({lst.name},{'.','..'});
idx = find(strcmpi(names, string(ubicacion)), 1);
if isempty(idx)
    available = strjoin(names, ', ');
    error('sim_riego:ubicacion', ...
        'Ubicacion "%s" no encontrada en %s.\nCarpetas disponibles: %s', ...
        ubicacion, base_dir, available);
end
site_dir = fullfile(base_dir, names{idx});
end

function file = pick_first(folder, pattern)
% Un solo fichero por patron y sitio: elegir entre varios por fecha de
% modificacion haria depender la corrida de cuando se copio cada fichero.
s = dir(fullfile(folder, pattern));
assert(~isempty(s), "No se encontró archivo con patrón %s en %s", pattern, folder);
assert(isscalar(s), "Hay %d archivos con patrón %s en %s (%s); deje uno solo.", ...
    numel(s), pattern, folder, strjoin({s.name}, ', '));
file = fullfile(folder, s.name);
end

function TT = read_openmeteo_csv(file, mode)
% CSV con 1–2 líneas meta y luego cabecera "time,..."
fid = fopen(file,'r'); assert(fid>0);
cleanup = onCleanup(@() fclose(fid));
hdrLine = 1; found = false; lineIdx = 0;
while true
    tline = fgetl(fid);
    if ~ischar(tline), break; end
    lineIdx = lineIdx + 1;
    if startsWith(tline,'time,'); hdrLine = lineIdx; found = true; break; end
end
assert(found, 'No se encontró cabecera "time," en %s', file);

opts = detectImportOptions(file, 'Delimiter', ',', ...
                           'VariableNamingRule','modify');  % evita warning
opts.VariableNamesLine = hdrLine;
if isprop(opts,'DataLines'); opts.DataLines = [hdrLine+1, Inf]; end   % set después
warning('off','MATLAB:table:ModifiedAndSavedVarnames');
T = readtable(file, opts);
warning('on','MATLAB:table:ModifiedAndSavedVarnames');

% Asegurar datetime y convertir a timetable con RowTimes=Time
if strcmpi(mode,'daily')
    timevec = datetime(T.time,'InputFormat','yyyy-MM-dd');
else
    timevec = datetime(T.time,'InputFormat','yyyy-MM-dd''T''HH:mm');
end
TT = table2timetable(T, 'RowTimes', timevec);   % RowTimes se llama 'Time' por diseño.
end

function TT = unify_by_pattern(TT, varmap)
% Renombra/crea variables segun patrones; no toca los RowTimes.
vn = TT.Properties.VariableNames;
vn_clean = lower(regexprep(vn, '\W', ''));

keys = fieldnames(varmap);
keep = {};    % ¡no metas 'time' aquí! (RowTimes no es VariableName)
for i = 1:numel(keys)
    outName = keys{i};
    pat     = lower(regexprep(varmap.(outName), '\W', ''));
    hit = find(contains(vn_clean, pat), 1);
    if ~isempty(hit)
        TT.Properties.VariableNames{vn{hit}} = outName;
        keep{end+1} = outName; %#ok<AGROW>
    else
        TT.(outName) = NaN(height(TT),1);
        keep{end+1} = outName;
    end
end
TT = TT(:, keep);
end

function x = fill0(x), x = fillmissing(x,'constant',0); end

function check_hourly_continuity(Thour, t0, t1, file)
% El bucle diario lee el clima horario por NUMERO DE FILA: el dia k ocupa las
% filas (k-1)*24+2 a k*24+1 (sim.prepare_daily_forcing, sim.run_spinup). Eso
% solo es correcto si la fila 1 es t0 y cada fila siguiente es la hora
% siguiente. Un hueco o un duplicado desplazaria todos los dias posteriores sin
% ningun aviso, y un cambio de hora en un CSV en hora local produce justo eso.
% Por eso la ventana tiene que ser EXACTA: de t0 a t1, pasos de 1 h, sin repetir.
t = Thour.Time;
n_esperado = round(hours(t1 - t0)) + 1;
if isempty(t)
    error('sim_riego:clima', ...
        'El fichero de clima %s no tiene ninguna hora entre %s y %s.', ...
        file, datestr(t0), datestr(t1));
end
paso = hours(diff(t));
malos = find(abs(paso - 1) > 1e-9);
if ~isempty(malos)
    i = malos(1);
    error('sim_riego:clima', ...
        ['El clima horario de %s no es continuo en la ventana: %d saltos distintos ' ...
         'de 1 h; el primero, de %s a %s (%.2f h). El bucle lee el clima por ' ...
         'numero de fila, asi que un hueco o un duplicado desplazaria los dias.'], ...
        file, numel(malos), datestr(t(i)), datestr(t(i+1)), paso(i));
end
if t(1) ~= t0 || t(end) ~= t1 || numel(t) ~= n_esperado
    error('sim_riego:clima', ...
        ['El clima horario de %s no cubre la temporada: tiene %d horas de %s a %s ' ...
         'y hacen falta %d, de %s a %s.'], file, numel(t), datestr(t(1)), ...
        datestr(t(end)), n_esperado, datestr(t0), datestr(t1));
end

% Vacios. La lluvia y la ET0 horarias entran TAL CUAL en el balance del dia (el
% relleno con ceros de este fichero solo alcanza a los totales diarios), asi que
% un vacio en ellas es un error, no un cero: se para aqui con las horas
% afectadas. Las variables que solo intervienen en el ajuste climatico de Kcb
% (temperatura, humedad, viento) avisan.
vn = Thour.Properties.VariableNames;
for v = {'ET0_mm', 'Prec_mm'}
    if any(strcmp(v{1}, vn))
        faltan = find(isnan(Thour.(v{1})));
        if ~isempty(faltan)
            error('sim_riego:clima', ...
                ['%s tiene %d horas sin dato en la ventana de %s; la primera, %s. ' ...
                 'Complete el fichero antes de simular.'], ...
                v{1}, numel(faltan), file, datestr(t(faltan(1))));
        end
    end
end
for v = {'T_C', 'RH', 'U10_ms'}
    if any(strcmp(v{1}, vn))
        n_nan = nnz(isnan(Thour.(v{1})));
        if n_nan > 0
            warning('sim_riego:clima', ...
                '%s tiene %d horas sin dato en la ventana de %s; afecta al ajuste climatico de Kcb.', ...
                v{1}, n_nan, file);
        end
    end
end
end

function Tday = aggregate_daily_from_hourly(Thour)
% Deriva variables diarias desde la serie horaria cuando no existe CSV diario.
TT = Thour;

if any(strcmp('Prec_mm', TT.Properties.VariableNames))
    TT.Prec_mm = fill0(TT.Prec_mm);
end
if any(strcmp('ET0_mm', TT.Properties.VariableNames))
    TT.ET0_mm = fill0(TT.ET0_mm);
end

Td = retime(TT, 'daily', 'mean');

% Open-Meteo da la precipitacion y la ET0 como SUMA DE LA HORA ANTERIOR a la
% marca, y la T, la HR y el viento como valores instantaneos. Las acumuladas se
% asignan a la hora anterior antes de sumar: el dia k son las marcas de 01:00
% de k a 00:00 de k+1, la misma convencion que sim.prepare_daily_forcing. Sin
% esto la marca 00:00 del dia de siembra (lluvia caida antes de sembrar) se
% contaria en el primer dia y la de 00:00 del dia siguiente se perderia.
for v = {'ET0_mm', 'Prec_mm'}
    if any(strcmp(v{1}, TT.Properties.VariableNames))
        Td.(v{1}) = sum_preceding_hour(TT(:, v{1}), Td.Time);
    else
        Td.(v{1}) = NaN(height(Td),1);
    end
end

if any(strcmp('RH', TT.Properties.VariableNames))
    Td.RHmin = retime(TT(:, 'RH'), 'daily', 'min').RH;
    Td.RHmax = retime(TT(:, 'RH'), 'daily', 'max').RH;
else
    Td.RHmin = NaN(height(Td),1);
    Td.RHmax = NaN(height(Td),1);
end

if any(strcmp('U10_ms', TT.Properties.VariableNames))
    Td.U10max_ms = retime(TT(:, 'U10_ms'), 'daily', 'max').U10_ms;
else
    Td.U10max_ms = NaN(height(Td),1);
end

if any(strcmp('T_C', TT.Properties.VariableNames))
    Td.Tmax_C = retime(TT(:, 'T_C'), 'daily', 'max').T_C;
    Td.Tmin_C = retime(TT(:, 'T_C'), 'daily', 'min').T_C;
else
    Td.Tmax_C = NaN(height(Td),1);
    Td.Tmin_C = NaN(height(Td),1);
end

Tday = Td(:, {'ET0_mm','Prec_mm','RHmin','RHmax','U10max_ms','Tmax_C','Tmin_C'});
end

function x = sum_preceding_hour(TTv, dias)
% Suma diaria de una variable acumulada sobre la hora anterior a su marca:
% cada marca se desplaza una hora atras y se suma por dia natural. Devuelve un
% valor por cada fecha de 'dias'; una fecha fuera del rango de la serie queda
% NaN (retime da 0, no NaN, a un dia interior sin marcas).
TTv.Properties.RowTimes = TTv.Properties.RowTimes - hours(1);
S = retime(TTv, 'daily', 'sum');
x = NaN(numel(dias), 1);
[esta, loc] = ismember(dias, S.Properties.RowTimes);
x(esta) = S{loc(esta), 1};
end
