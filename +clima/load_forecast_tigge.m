function F = load_forecast_tigge(csv_path, fechas_requeridas, miembro)
%LOAD_FORECAST_TIGGE  Daily rainfall and ET0 forecasts from the TIGGE archive.
%
%   F = clima.load_forecast_tigge(csv_path, fechas_requeridas, miembro)
%
%   Reads the ECMWF ensemble CSV (columns time, as_of, lead_hours, member and
%   the meteorological fields), keeps the requested ensemble member, aggregates
%   the 6 h lead times into daily blocks and derives a daily ET0 with FAO-56
%   Penman-Monteith (fao.et0_penman_monteith).
%
%   Inputs:
%     csv_path           ENTRY POINT into the archive: the full path of one
%                        yearly TIGGE CSV, whose name must end in the year.
%                        The season is covered with ONE FILE PER CALENDAR YEAR
%                        it spans, derived from this path's folder and prefix.
%                        A season that crosses 31 December -- lettuce sown in
%                        November runs 105 days -- does not fit in the sowing
%                        year's file. A missing year is named in the error.
%     fechas_requeridas  datetime vector of the issue days the season needs
%     miembro            ensemble member to keep [--]
%
%   Output F (scalar struct):
%     .fecha             issue days, as passed in (column vector)
%     .miembro           ensemble member used
%     .H_max             number of daily blocks available per issue
%     .P_mm              forecast rainfall, one row per issue day [mm]
%     .ET0_mm            forecast reference evapotranspiration, same shape [mm]
%     .u2                forecast mean wind speed at 2 m, same shape [m/s]
%     .RHmin             forecast minimum relative humidity, same shape [%]:
%                        actual vapour pressure over the saturation vapour
%                        pressure at the daily maximum temperature, capped at
%                        100. With u2 it is what the FAO-56 climatic adjustment
%                        of Kcb needs, so that a controller can adjust Kcb with
%                        the forecast climate instead of the observed one
%     .fuente_extremas   source of the daily extremes: "tigge_6h" or
%                        "instantaneas"
%
%   Block j = 1 is THE ISSUE DAY, 00 TO 24 UTC, not the following day: the run
%   is issued at 00 UTC and dia_futuro = ceil(lead_hours/24) groups the 6, 12,
%   18 and 24 h lead times into it. Block j = 2 is the following day.
%
%   The block is the WHOLE day and not the part still to come, which is the
%   coherent choice: the state the controller decides on is the reserve at the
%   END of the previous day, so the projected balance starts at midnight and
%   the two frames match.
%
%   For RAINFALL the four 6-hourly blocks tile the day exactly. Precipitation
%   is an accumulated field and the de-accumulation in tigge_download.py takes
%   the first step as accumulated from step 0, so the 6 h field IS the 00-06 UTC
%   total. The INSTANTANEOUS fields -- temperature, dew point, wind, pressure -- are
%   sampled at 06/12/18/24 UTC and never at 00, so their daily aggregation, and
%   therefore ET0, skips the 00 UTC instant: a sampling detail of the daily
%   value, not a gap in coverage.
%
%   Aborts if any day of fechas_requeridas has no issue. The series is checked
%   up front and not during the run: a season takes minutes, and an incomplete
%   series should not be discovered on day 60, nor pass unnoticed.
%
%   The daily extremes required by FAO-56 (Eq. 12) come from the TIGGE fields
%   mx2t6 and mn2t6 (maximum and minimum over the preceding 6 h) when the
%   companion file tigge_extremes_<year>.csv exists. Otherwise the four
%   06/12/18/24 UTC instantaneous values are used, which miss the afternoon
%   thermal peak and so bias ET0 low. F.fuente_extremas records which source
%   was used. See docs/forecast_rh_controller.md, Section 9.
%
%   Over a multi-year season the extremes are required for EVERY year or for
%   none: a mixed source would leave part of the season with ET0 biased low,
%   pushing towards under-irrigation, and nothing would say so. Disagreeing
%   years are an error, not a warning.
%
%   See also clima.load_timeseries, fao.et0_penman_monteith.

assert(exist(csv_path,'file')==2, 'sim_riego:prevision', ...
    'No existe el fichero de previsiones: %s', csv_path);

% Ficheros anuales que cubren la temporada. csv_path es el PUNTO DE ENTRADA, no
% necesariamente el unico fichero: una temporada puede cruzar el 31 de diciembre
% y entonces necesita el fichero de cada anio que toca. De csv_path se toman la
% carpeta y el prefijo, y los demas anios se derivan con el mismo patron, igual
% que se hace con las extremas.
[dir_csv, nom_csv] = fileparts(csv_path);
assert(~isempty(regexp(nom_csv, '\d{4}$', 'once')), 'sim_riego:prevision', ...
    ['El nombre del fichero de previsiones debe acabar en el anio ' ...
     '(tigge_ensemble_AAAA.csv); llego "%s".'], nom_csv);
prefijo = nom_csv(1:end-4);

anios = unique(year(fechas_requeridas(:)))';
Tp     = cell(numel(anios), 1);
fuente = strings(numel(anios), 1);
for ia = 1:numel(anios)
    ruta_a = fullfile(dir_csv, sprintf('%s%d.csv', prefijo, anios(ia)));
    assert(exist(ruta_a,'file')==2, 'sim_riego:prevision', ...
        ['Falta el fichero de previsiones del anio %d: %s\n' ...
         'La temporada abarca los anios %s y necesita uno por anio. Una ' ...
         'temporada que cruza el 31 de diciembre no cabe en el fichero del ' ...
         'anio de siembra.'], ...
        anios(ia), ruta_a, strjoin(string(anios), ', '));
    [Tp{ia}, fuente(ia)] = local_leer_anio(ruta_a, miembro);
end

% Las extremas de 6 h se exigen en TODOS los anios o en ninguno. Mezclarlas
% dejaria parte de la temporada con la ET0 sesgada a la baja, empujando a regar
% de menos, y sin un solo aviso.
fuente_extremas = unique(fuente);
assert(isscalar(fuente_extremas), 'sim_riego:prevision', ...
    ['Los anios de la temporada no usan la misma fuente de extremas: %s. ' ...
     'Complete tigge_extremes_AAAA.csv para todos los anios de %s, o ' ...
     'retirelos todos.'], strjoin(fuente', ', '), strjoin(string(anios), ', '));

T = vertcat(Tp{:});

% La columna as_of ya llega como datetime desde readtable.
as_of = T.as_of;

% Tramo diario al que corresponde cada plazo (ver cabecera).
dia_futuro = ceil(T.lead_hours / 24);
valido = dia_futuro >= 1;

fechas_emision = unique(as_of);
H_max = max(dia_futuro(valido));

n = numel(fechas_requeridas);
F = struct('fecha', fechas_requeridas(:), 'miembro', miembro, 'H_max', H_max, ...
           'P_mm', nan(n, H_max), 'ET0_mm', nan(n, H_max), ...
           'u2', nan(n, H_max), 'RHmin', nan(n, H_max), ...
           'fuente_extremas', fuente_extremas);

faltan = setdiff(dateshift(fechas_requeridas(:),'start','day'), fechas_emision);
if ~isempty(faltan)
    error('sim_riego:prevision', ...
        ['El archivo de previsiones no cubre %d dia(s) de la temporada ' ...
         '(primero: %s). Rango disponible: %s a %s.'], numel(faltan), ...
        string(faltan(1),'dd-MMM-yyyy'), string(min(fechas_emision),'dd-MMM-yyyy'), ...
        string(max(fechas_emision),'dd-MMM-yyyy'));
end

% La presion superficial del archivo esta en hPa (ver +utils/download_tigge.m);
% FAO-56 la usa en kPa.
P_hPa_col = T.surface_pressure;

for i = 1:n
    m0 = (as_of == dateshift(fechas_requeridas(i),'start','day')) & valido;
    for j = 1:H_max
        m = m0 & (dia_futuro == j);
        if ~any(m); continue; end

        F.P_mm(i,j) = sum(T.precipitation(m));

        Tc   = T.temperature_2m(m);
        Td   = T.dewpoint_2m(m);
        u    = T.wind_u_10m(m);
        v    = T.wind_v_10m(m);
        ssr  = T.ssr_Wm2(m);
        str_ = T.str_Wm2(m);

        % Radiacion neta: se toma la del modelo (ssr + str), evitando suponer
        % un albedo para despejar la radiacion solar descendente. W/m2 medios
        % de cada tramo de 6 h -> MJ/m2/dia.
        Rn_MJ = mean(ssr + str_) * 86400 / 1e6;

        % Viento: promedio de VELOCIDADES, no de componentes (promediar
        % componentes con direcciones cambiantes subestima). Ec. 47 a 2 m.
        u2 = mean(sqrt(u.^2 + v.^2)) * 4.87 / log(67.8*10 - 5.42);

        % Presion de vapor real desde el punto de rocio (Ec. 14)
        ea = mean(0.6108 * exp(17.27 * Td ./ (Td + 237.3)));

        % Extremas del tramo. Los campos mx2t6/mn2t6 son la maxima y la minima
        % de cada ventana de 6 h, asi que su maximo y su minimo sobre los cuatro
        % tramos del dia son las extremas diarias verdaderas del modelo; las
        % instantaneas solo las muestrean. Ver la cabecera.
        if fuente_extremas == "tigge_6h"
            Tmax_C = max(T.mx2t6_C(m));
            Tmin_C = min(T.mn2t6_C(m));
            assert(isfinite(Tmax_C) && isfinite(Tmin_C), 'sim_riego:prevision', ...
                ['Faltan extremas de 6 h para la emision %s, tramo %d. ' ...
                 'Ampliar la descarga con +utils/download_tigge_extremes.py.'], ...
                string(fechas_requeridas(i),'dd-MMM-yyyy'), j);
        else
            Tmax_C = max(Tc);
            Tmin_C = min(Tc);
        end

        F.ET0_mm(i,j) = fao.et0_penman_monteith(Tmax_C, Tmin_C, ea, Rn_MJ, u2, ...
                                                mean(P_hPa_col(m)) / 10);

        % Lo que el ajuste climatico de Kcb necesita, para que el controlador lo
        % haga con el clima PREVISTO y no con el observado de dias futuros.
        % RHmin: presion de vapor real sobre la de saturacion a la maxima diaria,
        % acotada a 100 %.
        F.u2(i,j)    = u2;
        F.RHmin(i,j) = min(100, 100 * ea / (0.6108 * exp(17.27 * Tmax_C / (Tmax_C + 237.3))));
    end
end

end

function [T, fuente] = local_leer_anio(csv_path, miembro)
%LOCAL_LEER_ANIO  Un fichero anual del archivo, con sus extremas de 6 h si estan.
%   Devuelve la tabla del miembro pedido y que fuente de extremas le corresponde,
%   para que quien llama pueda exigir que todos los anios usen la misma.

T = readtable(csv_path, 'NumHeaderLines', 6, 'VariableNamingRule', 'preserve');
T = T(T.member == miembro, :);
assert(~isempty(T), 'sim_riego:prevision', ...
    'El fichero %s no contiene el miembro %d.', csv_path, miembro);

[dir_csv, nom_csv] = fileparts(csv_path);
anio_csv = regexp(nom_csv, '\d{4}$', 'match', 'once');
ext_path = fullfile(dir_csv, sprintf('tigge_extremes_%s.csv', anio_csv));
if exist(ext_path,'file') == 2
    E = readtable(ext_path, 'NumHeaderLines', 6, 'VariableNamingRule', 'preserve');
    E = E(E.member == miembro, {'as_of','lead_hours','mx2t6_C','mn2t6_C'});
    T = outerjoin(T, E, 'Keys', {'as_of','lead_hours'}, ...
                  'MergeKeys', true, 'Type', 'left');
    fuente = "tigge_6h";
else
    fuente = "instantaneas";
end

end
