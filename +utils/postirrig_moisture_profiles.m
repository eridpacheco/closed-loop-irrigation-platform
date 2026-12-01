% POSTIRRIG_MOISTURE_PROFILES
%
% Post-simulation analysis script.
% Draws the soil moisture profile theta(z) at several hours after each
% irrigation event, so that the redistribution of water within the root zone
% after an application can be seen.
%
% For each hourly offset (1 h, 2 h, ..., hours h) it calls
% utils.plot_rootzone_profiles_after_irrigation, which locates the irrigation
% events in the workspace, extracts the theta(z) profile from Nod_Inf.out and
% draws one figure per hourly offset, with the profile of every event at that
% offset after the end of its irrigation.
%
% Events with rainfall above umbral_prec anywhere in the window
% [start of irrigation, end of irrigation + offset] are excluded, since the
% profile would reflect both the irrigation and the rain.
%
% USAGE:
%   - With workspace_file = '' (the default) the script picks the .mat of the
%     most recent run under results/ automatically.
%   - For a particular run, set the path explicitly:
%       workspace_file = 'results/YYYYMMDD_HHMMSS/results_complete.mat';
%   - Adjust 'hours' and 'umbral_prec' to the analysis wanted.
%   - Run from the project root.
%
% SETTINGS:
%   workspace_file  path to the .mat holding the run's results struct
%                   (empty = most recent run)
%   hours           number of post-irrigation hours to analyse (1 to hours)
%   umbral_prec     rainfall [mm] above which an event is excluded

% ── Configuración ────────────────────────────────────────────────────────
workspace_file = '';      % dejar vacío para usar la última simulación
hours          = 8;      % horizonte de análisis: de 1 h a 'hours' h post-riego
umbral_prec    = 0.05;    % [mm] umbral de precipitación para filtrar eventos

% ── Auto-detección del .mat si no se especificó ruta ─────────────────────
if isempty(workspace_file)
    % Directorio raíz del proyecto (dos niveles por encima de +utils/)
    root_dir     = fileparts(fileparts(mfilename('fullpath')));
    results_root = fullfile(root_dir, 'results');

    % Listar subcarpetas de results/ (cada una es una ejecución yyyymmdd_HHMMSS)
    entries = dir(results_root);
    entries = entries([entries.isdir] & ~ismember({entries.name}, {'.','..'}));

    if isempty(entries)
        error('postirrig_moisture_profiles: no se encontraron simulaciones en %s', results_root);
    end

    % Ordenar por fecha de modificación y tomar la más reciente
    [~, idx]       = max([entries.datenum]);
    last_run_dir   = fullfile(results_root, entries(idx).name);
    workspace_file = fullfile(last_run_dir, 'results_complete.mat');

    fprintf('Usando ultima simulacion: %s\n', entries(idx).name);
end

% Verificar que el archivo existe antes de continuar
if ~isfile(workspace_file)
    error('postirrig_moisture_profiles: archivo no encontrado: %s', workspace_file);
end

% ── Generación de figuras ─────────────────────────────────────────────────
% Para cada instante post-riego, genera una figura con los perfiles θ(z)
% de todos los eventos de riego que no coincidieron con precipitación.
for i = 1:hours
    utils.plot_rootzone_profiles_after_irrigation(workspace_file, i, umbral_prec)
end
