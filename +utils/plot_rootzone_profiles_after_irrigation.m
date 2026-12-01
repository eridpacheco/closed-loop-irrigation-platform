function fig = plot_rootzone_profiles_after_irrigation(workspace_input, x_hours, threshold_mm_h)
%PLOT_ROOTZONE_PROFILES_AFTER_IRRIGATION
% Soil moisture profiles in the root zone, x hours after each irrigation event.
%
%   fig = utils.plot_rootzone_profiles_after_irrigation(workspace, x_hours)
%   fig = utils.plot_rootzone_profiles_after_irrigation(workspace, x_hours, ...
%                                                       threshold_mm_h)
%   fig = utils.plot_rootzone_profiles_after_irrigation(workspace_mat_file, ...)
%
% Fields read from workspace:
%   workspace.results  results struct of the run; the irrigation events are
%                      located in results.forcing.Ie_hourly and the profiles
%                      are read from Nod_Inf.out under daily_outputs/day_XXX
%   workspace.Cs       simulation configuration
%   workspace.Cf       FAO-56 configuration
%   workspace.run_dir  run folder holding daily_outputs/
%
% x_hours         hours after the end of each irrigation event
% threshold_mm_h  hourly rate above which an hour counts as irrigation
%                 (default 0.05 mm/h)
%
% workspace_input may be a struct or the path to a .mat holding results, Cs,
% Cf and run_dir. run_dir is not stored in results_complete.mat, so when a path
% is given it is taken from the folder of the .mat itself.
%
% See also utils.postirrig_moisture_profiles, plots.generate_all.

if nargin < 3 || isempty(threshold_mm_h)
    threshold_mm_h = 0.05;
end

if ischar(workspace_input) || (isstring(workspace_input) && isscalar(workspace_input))
    data = load(workspace_input);
    if isfield(data, 'workspace')
        workspace = data.workspace;
    else
        workspace = data;
    end
    % run_dir no se guarda en results_complete.mat; se deriva de la ruta del .mat
    if ~isfield(workspace, 'run_dir')
        workspace.run_dir = fileparts(char(workspace_input));
    end
else
    workspace = workspace_input;
end

results = workspace.results;
Cs      = workspace.Cs;
Cf      = workspace.Cf;
run_dir = workspace.run_dir;

n_completed = size(results.forcing.Ie_hourly, 1);
profiles = struct('z', {}, 'theta', {}, 'label', {}, 'day', {}, 'event', {});
events = struct('day', {}, 'start_hour', {}, 'end_hour', {}, 'start_abs', {}, 'end_abs', {});

for day = 1:n_completed
    riego_hourly = results.forcing.Ie_hourly(day,:)';
    event_hours = find(riego_hourly > threshold_mm_h);
    if isempty(event_hours)
        continue;
    end

    % Detectar finales de eventos (segmentos contiguos)
    breaks = [true; diff(event_hours) > 1];
    start_idxs = event_hours(breaks);
    end_idxs = [event_hours(find(diff(event_hours) > 1)); event_hours(end)];

    for e = 1:numel(end_idxs)
        events(end+1).day = day;
        events(end).start_hour = start_idxs(e);
        events(end).end_hour = end_idxs(e);
        events(end).start_abs = (day - 1) * 24 + start_idxs(e);
        events(end).end_abs = (day - 1) * 24 + end_idxs(e);
    end
end

if isempty(events)
    warning('No se encontraron eventos de riego con datos suficientes.');
    fig = [];
    return;
end

% Vector de precipitacion horaria absoluta (hora 1 = primera hora del dia 1)
prec_abs = reshape(results.forcing.Prec_hourly(1:n_completed,:)', [], 1);

for e = 1:numel(events)
    target_abs = events(e).end_abs + x_hours;
    if e < numel(events) && events(e + 1).start_abs <= target_abs
        continue;
    end

    % Descartar si hay precipitacion en [start_riego, end_riego + x_hours]
    window_end = min(target_abs, numel(prec_abs));
    if any(prec_abs(events(e).start_abs:window_end) > 0)
        continue;
    end

    target_day = floor((target_abs - 1) / 24) + 1;
    if target_day > n_completed
        continue;
    end
    target_hour = target_abs - (target_day - 1) * 24;

    day_dir = fullfile(run_dir, 'daily_outputs', sprintf('day_%03d', target_day));
    nod_file = fullfile(day_dir, 'Nod_Inf.out');
    if ~exist(nod_file, 'file')
        continue;
    end

    nod = hydrus.read_Nod_Inf(nod_file);

    if length(nod.t) > 24
        indices_time = (length(nod.t)-23):length(nod.t);
    else
        indices_time = 1:length(nod.t);
    end

    times_day = nod.t(indices_time);
    theta_day = nod.theta(:, indices_time);
    z_nodes = nod.z;

    Zr_current_cm_h = results.forcing.Zr_m_hourly(target_day,:) * 100;
    Zr_current_cm = Zr_current_cm_h(min(target_hour, numel(Zr_current_cm_h)));
    mask_root = z_nodes >= -Zr_current_cm;

    z_root = z_nodes(mask_root);
    depth_root = -z_root;
    theta_root = theta_day(mask_root, :);

    hour_vals = mod(times_day, 1) * 24;
    hour_vals(hour_vals < 0.1) = 24;

    [delta, idx_time] = min(abs(hour_vals - target_hour));
    if delta > 0.6
        continue;
    end

    profiles(end+1).z = depth_root; %#ok<AGROW>
    profiles(end).theta = theta_root(:, idx_time);
    profiles(end).label = sprintf('Día %d Riego %d (+%.1f h)', ...
        events(e).day, e, x_hours);
    profiles(end).day = events(e).day;
    profiles(end).event = e;
end

if isempty(profiles)
    warning('No se encontraron eventos de riego con datos suficientes.');
    fig = [];
    return;
end

fig = figure('Position', [300, 300, 1000, 700]);
hold on;

colors = parula(numel(profiles));

max_z = -inf;
for i = 1:numel(profiles)
    max_z = max(max_z, max(profiles(i).z));
    plot(profiles(i).z, profiles(i).theta, '-', ...
        'Color', colors(i, :), ...
        'LineWidth', 1.5, ...
        'DisplayName', profiles(i).label);
end

% Referencias
if isfield(Cf, 'theta_fc')
    yline(Cf.theta_fc, 'g--', 'CC', 'LineWidth', 2);
end
if isfield(Cf, 'theta_wp')
    yline(Cf.theta_wp, 'r--', 'PMP', 'LineWidth', 2);
end

xlabel('Profundidad [cm] (0 = Superficie)');
ylabel('Humedad Volumétrica \theta [m^3/m^3]');

if isfield(Cs, 'soil') && isfield(Cs.soil, 'theta_s')
    ylim([0, Cs.soil.theta_s]);
end

xlim([0, max_z]);
grid on;

plot_title = sprintf('Humedad en zona radicular (+%.1f h tras riego)', x_hours);
title(plot_title);
subtitle('Haz clic en la leyenda para ocultar/mostrar curvas');

lgd = legend('Location', 'eastoutside');
title(lgd, 'Evento');
lgd.ItemHitFcn = @(src, event) toggle_visibility(event);

hold off;
end

function toggle_visibility(event)
    if strcmp(event.Peer.Visible, 'on')
        event.Peer.Visible = 'off';
    else
        event.Peer.Visible = 'on';
    end
end
