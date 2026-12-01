function download_tigge(lat, lon, location_name, start_date, end_date, varargin)
%DOWNLOAD_TIGGE  Downloads the ECMWF ensemble from TIGGE and writes the CSVs.
%
%  Retrieves the ECMWF ensemble (51 members: 1 control and 50 perturbed) from
%  the TIGGE archive, at 6-hourly resolution with a 10-day horizon, issued
%  daily at 00 UTC.
%
%  Writes one CSV per year to data/clima/<location_name>/:
%    tigge_ensemble_2022.csv, tigge_ensemble_2023.csv, ...
%
%  Variables downloaded, enough to compute FAO-56 ET0:
%    temperature_2m    air temperature at 2 m [deg C]
%    dewpoint_2m       dew point at 2 m [deg C]
%    wind_u_10m        U wind component at 10 m [m/s]
%    wind_v_10m        V wind component at 10 m [m/s]
%    ssr_Wm2           net solar radiation [W/m2, 6 h mean]
%    str_Wm2           net thermal radiation [W/m2, 6 h mean]
%    surface_pressure  surface pressure [hPa]
%    precipitation     precipitation [mm, 6 h total]
%
%  To compute FAO-56 ET0 from them:
%    Rs  = ssr_Wm2 / (1 - 0.23)                     % incoming solar radiation
%    Rn  = ssr_Wm2 + str_Wm2                        % net radiation
%    ws2 = sqrt(u^2+v^2) * 4.87/log(67.8*10-5.42)   % wind at 2 m
%    ea  = 0.6108 * exp(17.27*Td/(Td+237.3))        % actual vapour pressure
%
%  IMPORTANT: downloading three years can take several hours. The script
%  resumes automatically, so it is safe to run it again after an interruption.
%
%  Requirements: Python 3 with cdsapi, eccodes, pandas and numpy, and
%  ~/.cdsapirc holding the ECMWF Data Store (ECDS) credentials (see
%  +utils/tigge_download.py).
%
%  Usage:
%    utils.download_tigge(37.388, -5.982, 'sevilla_bioalverde', ...
%        '2022-01-01', '2024-12-31')
%
%    % With options:
%    utils.download_tigge(37.388, -5.982, 'sevilla_bioalverde', ...
%        '2022-01-01', '2024-12-31', 'members', 50, 'batch_days', 5)

% utils.download_tigge(37.331132, -5.937751, 'sevilla_bioalverde', ...
%       '2022-02-17', '2024-12-31', ...
%       'batch_days', 10)
%
%  Parametros opcionales (nombre-valor):
%    'members'    - Se pasa al script de Python, pero ECDS entrega todos los
%                   miembros perturbados: no selecciona nada (default: 50)
%    'batch_days' - Dias por peticion (default: 5)
%    'skip_download' - Solo procesar GRIB existentes (default: false)

p = inputParser();
p.addParameter('members',       50,    @(x) isnumeric(x) && x >= 1);
p.addParameter('batch_days',    5,     @(x) isnumeric(x) && x >= 1);
p.addParameter('skip_download', false, @islogical);
p.parse(varargin{:});
R = p.Results;

% Ruta al script Python
this_dir = fileparts(mfilename('fullpath'));
py_script = fullfile(this_dir, 'tigge_download.py');

if ~exist(py_script, 'file')
    error('download_tigge:noPython', ...
        'No se encuentra %s', py_script);
end

% Construir comando
project_root = fileparts(this_dir);
cmd = sprintf('python "%s" --lat %.6f --lon %.6f --location "%s" --start "%s" --end "%s" --members %d --batch-days %d --output-dir "%s"', ...
    py_script, lat, lon, char(location_name), ...
    char(start_date), char(end_date), ...
    R.members, R.batch_days, project_root);

if R.skip_download
    cmd = [cmd ' --skip-download'];
end

fprintf('[download_tigge] Ejecutando Python...\n');
fprintf('[download_tigge] Comando: %s\n\n', cmd);

% Ejecutar con salida en tiempo real
[status, ~] = system(cmd, '-echo');

if status ~= 0
    warning('download_tigge:pyError', ...
        'El script Python termino con codigo %d. Puede reanudarse ejecutando de nuevo.', status);
else
    fprintf('\n[download_tigge] Completado exitosamente.\n');
end
end
