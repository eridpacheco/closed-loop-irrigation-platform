function download_openmeteo(lat, lon, location_name, start_date, end_date, varargin)
%DOWNLOAD_OPENMETEO  Downloads Open-Meteo climate data into the project.
%  Files are written to data/clima/<location_name>/ of the sim_riego project.
%
%  Up to three hourly CSV files are produced:
%
%    1. historico_horario_<start>_<end>.csv
%       Historical record (Open-Meteo Archive API).
%       Written when start_date is at most today minus 2 days, the archive's
%       latency.
%
%    2. forecast_horario_<start>_<end>.csv
%       Historical forecasts (Open-Meteo Historical Forecast API).
%       Holds, for every window of <forecast_days> days inside the period, the
%       prediction the model issued on that date. Extra columns: as_of, the
%       initialisation date, and lead_hours, the lead time.
%       Available from 2022-01-01. Written when end_date is on or after that.
%
%    3. ensemble_horario_<start>_<end>.csv
%       Raw ensemble forecast (Open-Meteo Ensemble API).
%       One column per member and variable, in wide format.
%       Only available for the last 35 days or so, and written only when the
%       requested range overlaps that window.
%
%  Every file is in UTC and is readable by clima.load_timeseries.
%
%  -------------------------------------------------------------------------
%  Minimal use:
%    utils.download_openmeteo(37.331132, -5.937751, 'sevilla_bioalverde', ...
%        '2022-01-01', '2024-12-31')
%
%  With options:
%    utils.download_openmeteo(37.331132, -5.937751, 'sevilla_bioalverde', ...
%        '2022-01-01', '2024-12-31', ...
%        'ensemble_model', 'ecmwf_ifs025', ...
%        'forecast_model', 'best_match',   ...
%        'forecast_days',  10,             ...
%        'batch_days',     10)
%
%  -------------------------------------------------------------------------
%  Required arguments:
%    lat            decimal latitude [degrees north, positive north]
%    lon            decimal longitude [degrees east, positive east]
%    location_name  site name, and hence the destination subfolder
%    start_date     start of the period, 'YYYY-MM-DD'
%    end_date       end of the period,   'YYYY-MM-DD'
%
%  Options (name-value pairs):
%    'ensemble_model'  ensemble model for file 3:
%                        'ecmwf_ifs025'  51 members, 0.25 deg [default]
%                        'gfs05'         31 members, 0.5 deg
%                        'icon_seamless' 40 members
%                        'gem_global'    21 members
%    'forecast_model'  model for file 2:
%                        'best_match'           [default]
%                        'ecmwf_ifs' | 'gfs_seamless' | 'icon_seamless'
%                        'meteofrance_seamless'
%    'forecast_days'   horizon of each forecast window, 1 to 16 days
%                      (default 10)
%    'batch_days'      days per API call (default 365). Keeps each JSON
%                      response small over very long periods.
%    'output_dir'      project root. Detected from the script's own location
%                      when omitted.
%    'api_key'         Open-Meteo API key, commercial plan (default '')
%    'historical_only' true (default): write file 1 only; false: files 2 and 3
%                      too, under the conditions below
%
%  -------------------------------------------------------------------------
%  Which files get written (files 2 and 3 only with 'historical_only', false):
%    File 1: start_date at most today minus 2 days
%    File 2: end_date on or after 2022-01-01 (Historical Forecast availability)
%    File 3: end_date on or after today minus 35 days (ensemble window)

% =========================================================================
%  Parseo de argumentos
% =========================================================================
p = inputParser();
p.addParameter('ensemble_model',  'ecmwf_ifs025', @(x) ischar(x)||isstring(x));
p.addParameter('forecast_model',  'best_match',   @(x) ischar(x)||isstring(x));
p.addParameter('forecast_days',   10,             @(x) isnumeric(x) && x>=1 && x<=16);
p.addParameter('batch_days',      365,            @(x) isnumeric(x) && x>=10);
p.addParameter('output_dir',      '',             @(x) ischar(x)||isstring(x));
p.addParameter('api_key',         '',             @(x) ischar(x)||isstring(x));
p.addParameter('historical_only', true,           @(x) islogical(x)||isnumeric(x));
p.parse(varargin{:});
R = p.Results;

location_name  = char(location_name);
start_date     = char(start_date);
end_date       = char(end_date);
ensemble_model  = char(R.ensemble_model);
forecast_model  = char(R.forecast_model);
forecast_days   = R.forecast_days;
batch_days      = R.batch_days;
api_key         = char(R.api_key);
historical_only = logical(R.historical_only);

try
    start_dt = datetime(start_date, 'InputFormat', 'yyyy-MM-dd');
    end_dt   = datetime(end_date,   'InputFormat', 'yyyy-MM-dd');
catch
    error('download_openmeteo:badDate', ...
        'start_date y end_date deben tener formato YYYY-MM-DD.');
end
if end_dt < start_dt
    error('download_openmeteo:badRange', 'end_date debe ser >= start_date.');
end

% =========================================================================
%  Directorio de salida
% =========================================================================
if isempty(R.output_dir)
    this_dir     = fileparts(mfilename('fullpath'));
    project_root = fileparts(this_dir);
else
    project_root = char(R.output_dir);
end
out_dir = fullfile(project_root, 'data', 'clima', location_name);
if ~exist(out_dir, 'dir'), mkdir(out_dir); end
fprintf('[download_openmeteo] Destino: %s\n', out_dir);

% =========================================================================
%  Fechas y umbrales
% =========================================================================
today_dt         = datetime('today');
archive_cutoff   = today_dt - days(2);   % Archive API tiene ~2d de latencia
hist_fcast_start = datetime('2022-01-01', 'InputFormat', 'yyyy-MM-dd');
ensemble_window  = today_dt - days(35);  % Ensemble disponible ~últimos 35d

d_str = @(dt) char(datetime(dt, 'Format', 'yyyy-MM-dd'));

% =========================================================================
%  Variables por tipo de archivo
% =========================================================================
HIST_VARS = strjoin({ ...
    'temperature_2m', 'relative_humidity_2m', 'shortwave_radiation', ...
    'wind_speed_10m', 'surface_pressure', 'precipitation', ...
    'rain', 'et0_fao_evapotranspiration'}, ',');

FCAST_VARS = strjoin({ ...
    'temperature_2m', 'relative_humidity_2m', 'dew_point_2m', ...
    'shortwave_radiation', 'wind_speed_10m', 'surface_pressure', ...
    'vapour_pressure_deficit', 'precipitation', 'precipitation_probability', ...
    'rain', 'showers', 'et0_fao_evapotranspiration', ...
    'evapotranspiration'}, ',');

ENS_VARS = strjoin({ ...
    'temperature_2m', 'relative_humidity_2m', 'precipitation', ...
    'wind_speed_10m', 'shortwave_radiation', 'et0_fao_evapotranspiration'}, ',');

wo_fast = weboptions('Timeout', 60,  'ContentType', 'json');
wo_slow = weboptions('Timeout', 300, 'ContentType', 'json');

% =========================================================================
%  ARCHIVO 1: HISTÓRICO (Archive API)
% =========================================================================
if start_dt <= archive_cutoff
    hist_end    = min(end_dt, archive_cutoff);
    hist_end_s  = d_str(hist_end);
    fprintf('\n[1/3] Historico  %s -> %s (Archive API) ...\n', start_date, hist_end_s);

    params = qp(lat, lon, api_key, ...
        'start_date', start_date, 'end_date', hist_end_s, ...
        'hourly', HIST_VARS, 'timezone', 'UTC', 'wind_speed_unit', 'ms');
    try
        data  = webread('https://archive-api.open-meteo.com/v1/archive', ...
                        params{:}, wo_slow);
        fname = csv_name('historico_horario', start_date, hist_end_s);
        write_csv(fullfile(out_dir, fname), data, lat, lon, [], []);
        fprintf('    -> %s\n', fname);
    catch ME
        warning('download_openmeteo:hist', 'Error archivo 1: %s', ME.message);
    end
else
    fprintf('\n[1/3] start_date >= hoy-2d — historico omitido.\n');
end

% =========================================================================
%  ARCHIVO 2: PRONÓSTICO HISTÓRICO (Historical Forecast API)
%  Disponible desde 2022-01-01.
%  Para cada ventana de forecast_days días, almacena la predicción con
%  columnas as_of (fecha de inicialización) y lead_hours (antelación).
% =========================================================================
hist_fcast_end = min(end_dt, today_dt - days(1));

if historical_only
    fprintf('\n[2/3] Pronostico historico omitido (historical_only=true).\n');
elseif end_dt >= hist_fcast_start && hist_fcast_end >= hist_fcast_start
    eff_start = max(start_dt, hist_fcast_start);
    eff_end   = hist_fcast_end;

    fprintf('\n[2/3] Pronostico %s -> %s (Historical Forecast API, modelo: %s) ...\n', ...
        d_str(eff_start), d_str(eff_end), forecast_model);

    % Descargar en lotes para evitar timeouts en períodos largos
    all_times = {};
    all_vals  = [];
    all_as_of = {};
    all_lead  = [];
    field_names = {};

    batch_start = eff_start;
    while batch_start <= eff_end
        batch_end = min(batch_start + days(batch_days) - days(1), eff_end);
        fprintf('    Lote %s -> %s ...\n', d_str(batch_start), d_str(batch_end));

        params = qp(lat, lon, api_key, ...
            'start_date', d_str(batch_start), 'end_date', d_str(batch_end), ...
            'hourly', FCAST_VARS, 'models', forecast_model, ...
            'forecast_days', forecast_days, ...
            'timezone', 'UTC', 'wind_speed_unit', 'ms');
        try
            data = webread( ...
                'https://historical-forecast-api.open-meteo.com/v1/forecast', ...
                params{:}, wo_slow);

            h      = data.hourly;
            times  = h.time;
            fnames = fieldnames(h);
            fnames = fnames(~strcmp(fnames, 'time'));

            if isempty(field_names)
                field_names = fnames;
                all_vals    = NaN(0, numel(fnames));
            end

            n = numel(times);
            batch_vals = NaN(n, numel(fnames));
            for j = 1:numel(fnames)
                v = h.(fnames{j});
                if isnumeric(v) && numel(v) == n
                    batch_vals(:, j) = double(v(:));
                end
            end

            % Calcular as_of y lead_hours basándose en ventanas de forecast_days
            t_dt    = datetime(times, 'InputFormat', 'yyyy-MM-dd''T''HH:mm');
            delta_h = floor(hours(t_dt - batch_start));
            win_idx = floor(delta_h / (forecast_days * 24));
            as_of_dt = batch_start + days(win_idx * forecast_days);
            lead_h   = delta_h - win_idx * forecast_days * 24;

            as_of_str = cellstr(datetime(as_of_dt, 'Format', 'dd-MMM-yyyy'));

            all_times = [all_times; times];      %#ok<AGROW>
            all_vals  = [all_vals;  batch_vals]; %#ok<AGROW>
            all_as_of = [all_as_of; as_of_str];  %#ok<AGROW>
            all_lead  = [all_lead;  lead_h(:)];  %#ok<AGROW>

        catch ME
            warning('download_openmeteo:fcast_batch', ...
                'Error en lote %s->%s: %s', d_str(batch_start), d_str(batch_end), ME.message);
        end
        batch_start = batch_end + days(1);
    end

    if ~isempty(all_times)
        fname = csv_name('forecast_horario', d_str(eff_start), d_str(eff_end));
        write_csv(fullfile(out_dir, fname), ...
            struct('hourly', build_hourly(all_times, field_names, all_vals)), ...
            lat, lon, all_as_of, all_lead);
        fprintf('    -> %s  (%d filas)\n', fname, numel(all_times));
    end
else
    fprintf('\n[2/3] Periodo fuera del rango de Historical Forecast API (desde 2022-01-01). Omitido.\n');
end

% =========================================================================
%  ARCHIVO 3: ENSEMBLE (Ensemble API)
%  Solo disponible para los últimos ~35 días.
% =========================================================================
if historical_only
    fprintf('\n[3/3] Ensemble omitido (historical_only=true).\n');
elseif end_dt < ensemble_window
    fprintf('    Período fuera de la ventana ensemble (~35 dias). Omitido.\n');
    fprintf('    [end_date=%s, ventana desde=%s]\n', d_str(end_dt), d_str(ensemble_window));
else
    ens_start = max(start_dt, ensemble_window);
    ens_end   = min(end_dt, today_dt + days(forecast_days));

    fprintf('    Rango disponible: %s -> %s (modelo: %s)\n', ...
        d_str(ens_start), d_str(ens_end), ensemble_model);

    params = qp(lat, lon, api_key, ...
        'start_date', d_str(ens_start), 'end_date', d_str(ens_end), ...
        'hourly', ENS_VARS, 'models', ensemble_model, ...
        'forecast_days', forecast_days, ...
        'timezone', 'UTC', 'wind_speed_unit', 'ms');
    try
        data  = webread('https://ensemble-api.open-meteo.com/v1/ensemble', ...
                        params{:}, wo_slow);
        fname = csv_name('ensemble_horario', d_str(ens_start), d_str(ens_end));
        write_csv(fullfile(out_dir, fname), data, lat, lon, [], []);
        fprintf('    -> %s\n', fname);
    catch ME
        warning('download_openmeteo:ens', 'Error ensemble: %s', ME.message);
        fprintf('    [!] Ensemble omitido.\n');
    end
end  % ensemble

fprintf('\n[download_openmeteo] Completado -> %s\n', out_dir);
end

% =========================================================================
%  HELPERS LOCALES
% =========================================================================

function params = qp(lat, lon, api_key, varargin)
%QP  Construye cell array de parámetros para webread.
params = {'latitude', lat, 'longitude', lon};
for i = 1:2:numel(varargin)
    params = [params, {varargin{i}, varargin{i+1}}]; %#ok<AGROW>
end
if ~isempty(api_key)
    params = [params, {'apikey', api_key}];
end
end

function name = csv_name(prefix, d1, d2)
%CSV_NAME  '<prefix>_YYYYMMDD_YYYYMMDD.csv'.
name = sprintf('%s_%s_%s.csv', prefix, strrep(d1,'-',''), strrep(d2,'-',''));
end

function h = build_hourly(times, fnames, vals)
%BUILD_HOURLY  Rebuilds the hourly struct write_csv expects from the
%  accumulated arrays.
h.time = times;
for j = 1:numel(fnames)
    h.(fnames{j}) = vals(:, j);
end
end

function write_csv(fpath, data, lat, lon, as_of_cell, lead_hours_vec)
%WRITE_CSV  Writes a CSV readable by clima.load_timeseries.
%
%  Format:
%    latitude,<val>
%    longitude,<val>
%    elevation,<val>
%    timezone,UTC
%    <blank line>
%    time,var1,...[,as_of,lead_hours]
%    2022-01-01T00:00,13,...[,01-Jan-2022,0]
%
%  as_of_cell      cell array of strings with the forecast initialisation
%                  date ([] when not applicable)
%  lead_hours_vec  vector of integer lead times in hours
%                  ([] when not applicable)

has_meta = ~isempty(as_of_cell) && ~isempty(lead_hours_vec);

fid = fopen(fpath, 'w', 'n', 'UTF-8');
if fid < 0
    error('download_openmeteo:io', 'No se pudo crear: %s', fpath);
end
cleanup = onCleanup(@() fclose(fid));

% Metadatos de cabecera
elev = 0;
if isfield(data, 'elevation'), elev = data.elevation; end
fprintf(fid, 'latitude,%.6f\n',  lat);
fprintf(fid, 'longitude,%.6f\n', lon);
fprintf(fid, 'elevation,%.1f\n', elev);
fprintf(fid, 'timezone,UTC\n\n');

if ~isfield(data, 'hourly')
    warning('download_openmeteo:write_csv', 'Sin campo hourly en respuesta.');
    return;
end
h      = data.hourly;
times  = h.time;
n_rows = numel(times);
fields = fieldnames(h);
fields = fields(~strcmp(fields, 'time'));
n_vars = numel(fields);

% Precargar valores
vals = NaN(n_rows, n_vars);
for j = 1:n_vars
    v = h.(fields{j});
    if isnumeric(v) && numel(v) == n_rows
        vals(:, j) = double(v(:));
    end
end

% Cabecera de datos
fprintf(fid, 'time');
for j = 1:n_vars
    fprintf(fid, ',%s', fields{j});
end
if has_meta
    fprintf(fid, ',as_of,lead_hours');
end
fprintf(fid, '\n');

% Filas
for r = 1:n_rows
    fprintf(fid, '%s', times{r});
    for j = 1:n_vars
        if isnan(vals(r, j))
            fprintf(fid, ',');
        else
            fprintf(fid, ',%.5g', vals(r, j));
        end
    end
    if has_meta
        fprintf(fid, ',%s,%d', as_of_cell{r}, lead_hours_vec(r));
    end
    fprintf(fid, '\n');
end
end
