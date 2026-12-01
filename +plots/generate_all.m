function generate_all(Cs, Ch, Cf, results, cl, crop_curves, run_dir)
%GENERATE_ALL  Post-simulation figures, selected by the flags in Cs.plots.
%
%   plots.generate_all(Cs, Ch, Cf, results, cl, crop_curves, run_dir)
%
%   Inputs:
%     Cs           simulation configuration; only Cs.plots is read here
%     Ch           HYDRUS configuration (profile, SELECTOR.IN, soil)
%     Cf           FAO-56 configuration (soil parameters)
%     results      results struct: .meta, .forcing, .FAO56, .hydrus
%     cl           climate struct; only cl.hourly is read here
%     crop_curves  Kcb_day, Kcmax_day, h_day, theta_P2H, theta_P2L
%     run_dir      run folder; figures are written to run_dir/plots
%
%   Writes nine figures, each as PNG and as vector PDF, 18 cm wide and on a
%   white background whatever the theme of the MATLAB session:
%   fao_depletion_evolution, fao_reserve_Rsl_evolution,
%   fao_reserve_R_evolution, et_components, crop_parameters,
%   theta_h_evolution_hourly, theta_profiles, water_inputs_hourly and
%   virtual_sensors_evolution.
%
%   Cs.plots.enabled is the master switch: when false the function returns
%   without writing anything. Each figure has its own flag (fig_depletions,
%   fig_surface_reserve, fig_root_reserve, fig_et_components, fig_crop_params,
%   fig_theta_h_hourly, fig_theta_profiles, fig_water_inputs,
%   fig_virtual_sensors); a flag that is absent counts as enabled.
%
%   One precondition is easy to miss when regenerating figures from an archived
%   run: the soil-profile figures read the per-day HYDRUS output from
%   run_dir/daily_outputs, so that folder must still be on disk. See
%   user_guide.md section 9.3.
%
%   See also sim.finalize, sim.compute_crop_curves, sim.compute_metrics.
global fid_log
if isempty(fid_log); fid_log = 1; end

cfgp = build_plot_config(Cs, Ch, Cf);

% ========== INTERRUPTOR MAESTRO ==========
if isfield(cfgp.plots, 'enabled') && ~cfgp.plots.enabled
    fprintf(fid_log, '   Figure generation disabled (cfgp.plots.enabled = false)\n');
    return;
end

% ========== SETUP ==========
plots_dir = fullfile(run_dir, 'plots');
if ~exist(plots_dir, 'dir'), mkdir(plots_dir); end

n_completed = results.meta.n_days;
base_date   = results.meta.start_date;
daily_dir   = fullfile(run_dir, 'daily_outputs');

fprintf(fid_log, '\n[Plots] Generating selected figures...\n');

% ========== FIGURAS 1-3: Datos compartidos de Nod_Inf (agotamientos/reservas) ==========
need_depl = flag_on(cfgp,'fig_depletions') || flag_on(cfgp,'fig_surface_reserve') || flag_on(cfgp,'fig_root_reserve');
if need_depl
    d = load_depletion_reserve_data(cfgp, results, n_completed, daily_dir);

    if flag_on(cfgp, 'fig_depletions')
        render_fig_depletions(d, cfgp, base_date, plots_dir);
    end
    if flag_on(cfgp, 'fig_surface_reserve')
        render_fig_surface_reserve(d, cfgp, results, base_date, plots_dir);
    end
    if flag_on(cfgp, 'fig_root_reserve')
        render_fig_root_reserve(d, cfgp, results, base_date, plots_dir);
    end
end

% ========== FIGURA 4: Componentes ET ==========
if flag_on(cfgp, 'fig_et_components')
    render_fig_et_components(results, n_completed, base_date, daily_dir, plots_dir);
end

% ========== FIGURA 5: Parametros del cultivo ==========
if flag_on(cfgp, 'fig_crop_params')
    render_fig_crop_params(results, cl, crop_curves, n_completed, plots_dir);
end

% ========== FIGURA 6: theta(t) y h(t) horario ==========
if flag_on(cfgp, 'fig_theta_h_hourly')
    render_fig_theta_h_hourly(cfgp, n_completed, daily_dir, base_date, plots_dir);
end

% ========== FIGURA 7: Perfiles theta(z) interactivos ==========
if flag_on(cfgp, 'fig_theta_profiles')
    render_fig_theta_profiles(cfgp, results, run_dir, plots_dir);
end

% ========== FIGURA 8: Precipitacion y riego ==========
if flag_on(cfgp, 'fig_water_inputs')
    render_fig_water_inputs(results, cl, n_completed, plots_dir);
end

% ========== FIGURA 11: Sensores virtuales ==========
if flag_on(cfgp, 'fig_virtual_sensors')
    render_fig_virtual_sensors(cfgp, results, cl, n_completed, plots_dir);
end

fprintf(fid_log, '[Plots] Done.\n');
end

%% ========================================================================
%  FUNCIONES AUXILIARES
%  ========================================================================

function cfgp = build_plot_config(Cs, Ch, Cf)
%BUILD_PLOT_CONFIG  Packs only the configuration fields this module consumes.
cfgp = struct();
cfgp.plots       = Cs.plots;
cfgp.perfil      = Ch.perfil;
cfgp.selector_in = Ch.selector_in;
cfgp.soil        = Cf.soil;
cfgp.hydrus_soil = Ch.selector_in.B.soil;
cfgp.Ch          = Ch;
cfgp.Cf          = Cf;
cfgp.Cs          = Cs;
end

function ok = flag_on(cfgp, name)
% FLAG_ON  True when the figure flag is on, or absent (absent counts as on).
    if ~isfield(cfgp.plots, name)
        ok = true;   % Por defecto, generar si la bandera no existe
    else
        ok = cfgp.plots.(name);
    end
end

function fig = new_figure(height_cm)
%NEW_FIGURE  A figure 18 cm wide, with the light theme whatever the session uses.
%   theme() does not exist before the releases that have a dark mode.
fig = figure('Units', 'centimeters', 'Position', [2, 2, 18, height_cm], 'Color', 'w');
if exist('theme') ~= 0 %#ok<EXIST>
    theme(fig, 'light');
end
end

function save_figure(fig, plots_dir, name)
%SAVE_FIGURE  Writes a figure as PNG and as vector PDF, with 8.5 pt axes, 8 pt
%   legends and line widths scaled to its size.
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end
ejes = findall(fig, 'Type', 'axes');
set(ejes, 'FontSize', 8.5, 'TitleFontSizeMultiplier', 1, 'TitleFontWeight', 'normal');
for ax = ejes'
    ax.Toolbar.Visible = 'off';
end
set(findall(fig, 'Type', 'legend'), 'FontSize', 8);
set(findall(fig, 'Type', 'constantline'), 'FontSize', 8);
lineas = findall(fig, 'Type', 'line', '-or', 'Type', 'stair', '-or', 'Type', 'constantline');
for L = lineas'
    L.LineWidth = 0.6*L.LineWidth;
end
exportgraphics(fig, fullfile(plots_dir, [name '.png']), 'Resolution', 300);
exportgraphics(fig, fullfile(plots_dir, [name '.pdf']), 'ContentType', 'vector');
fprintf(fid_log, '   -> %s.png, %s.pdf\n', name, name);
end

function c = depth_colors(n)
%DEPTH_COLORS  One color per depth, the same in the sensor and theta(t) figures.
c = parula(n + 1);
c = c(1:n, :);
end

function toggle_visibility(event)
    if strcmp(event.Peer.Visible, 'on')
        event.Peer.Visible = 'off';
    else
        event.Peer.Visible = 'on';
    end
end

%% ========================================================================
%  CARGA DE DATOS: Agotamientos y reservas desde Nod_Inf.out (Figs 1-3)
%  ========================================================================

function d = load_depletion_reserve_data(cfgp, results, n_completed, daily_dir)
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end
% Lee todos los Nod_Inf.out una sola vez y calcula Dr, De, R y derivados.

fprintf(fid_log, '   Computing hourly depletions and reserves from Nod_Inf.out...\n');

z_nodes_cm = cfgp.perfil.z_nodes;
z_abs_cm   = -z_nodes_cm;

theta_fc = cfgp.Cf.theta_fc;
theta_wp = cfgp.Cf.theta_wp;
theta_s  = cfgp.soil.theta_s;
Ze_cm    = cfgp.Cf.Ze_m * 100;

% Vectores para series horarias
time_hourly_depl = [];
Dr_hourly    = [];  De_hourly    = [];
TAW_hourly   = [];  RAW_hourly   = [];
R_hourly     = [];  R_wp_hourly  = [];
R_fc_hourly  = [];
R_max_hourly = [];  R_sl_hourly  = [];

for day = 1:n_completed
    day_dir_k = fullfile(daily_dir, sprintf('day_%03d', day));
    nod_file  = fullfile(day_dir_k, 'Nod_Inf.out');

    if ~exist(nod_file, 'file')
        warning('File not found: %s', nod_file);
        continue;
    end

    nod = hydrus.read_Nod_Inf(nod_file);

    if day > 1 && length(nod.t) > 1
        indices = 2:length(nod.t);
        nod.t     = nod.t(indices);
        nod.theta = nod.theta(:, indices);
    end

    Zr_day_cm_h      = results.forcing.Zr_m_hourly(day,:)' * 100;
    T_pot_hourly_day = results.forcing.T_pot_hourly(day,:)';
    n_timesteps      = length(nod.t);

    for ts = 1:n_timesteps
        t_abs = (day - 1) + nod.t(ts);
        time_hourly_depl(end+1) = t_abs;

        theta_profile = nod.theta(:, ts);

        % --- Zona radicular ---
        t_frac = min(max(nod.t(ts), 0), 1);
        Zr_day = interp1((0:23)/24, Zr_day_cm_h, t_frac, 'linear', 'extrap');
        idx_root = z_abs_cm <= Zr_day;

        if sum(idx_root) < 2
            Dr_hourly(end+1) = 0;   TAW_hourly(end+1) = 0;
            RAW_hourly(end+1) = 0;  R_hourly(end+1) = 0;
            R_wp_hourly(end+1) = 0;
            R_fc_hourly(end+1) = 0; R_max_hourly(end+1) = 0;
        else
            z_root     = z_abs_cm(idx_root);
            theta_root = theta_profile(idx_root);
            if z_root(end) < Zr_day
                theta_zr = interp1(z_abs_cm, theta_profile, Zr_day, 'linear', 'extrap');
                z_root     = [z_root; Zr_day]; %#ok<AGROW>
                theta_root = [theta_root; theta_zr]; %#ok<AGROW>
            end
            W_actual_mm = trapz(z_root, theta_root) * 10;

            W_WP_mm  = theta_wp * Zr_day * 10;
            W_FC_mm  = theta_fc * Zr_day * 10;
            W_sat_mm = theta_s  * Zr_day * 10;

            Tp_h = interp1((0:23)/24, T_pot_hourly_day, t_frac, 'linear', 'extrap');
            theta_P2_ts = fao.feddes_stress_theta(Tp_h * 2.4, cfgp.Ch, cfgp.Cf);
            W_P2_mm = theta_P2_ts * Zr_day * 10;

            TAW_mm = W_FC_mm - W_WP_mm;
            RAW_mm = W_FC_mm - W_P2_mm;

            if W_actual_mm > W_FC_mm
                Dr_mm = 0;
            else
                Dr_mm = W_FC_mm - W_actual_mm;
            end
            Dr_mm = max(0, min(Dr_mm, TAW_mm));

            Dr_hourly(end+1)    = Dr_mm;
            TAW_hourly(end+1)   = TAW_mm;
            RAW_hourly(end+1)   = RAW_mm;
            R_hourly(end+1)     = W_actual_mm - W_WP_mm;
            R_wp_hourly(end+1)  = 0;
            R_fc_hourly(end+1)  = W_FC_mm - W_WP_mm;
            R_max_hourly(end+1) = W_sat_mm - W_WP_mm;
        end

        % --- Capa superficial ---
        idx_evap = z_abs_cm <= Ze_cm;
        if sum(idx_evap) < 2
            De_hourly(end+1)  = 0;
            R_sl_hourly(end+1) = 0;
        else
            z_evap     = z_abs_cm(idx_evap);
            theta_evap = theta_profile(idx_evap);
            W_evap_actual_mm = trapz(z_evap, theta_evap) * 10;
            W_evap_FC_mm     = theta_fc  * Ze_cm * 10;
            W_evap_min_mm    = 0.5 * theta_wp * Ze_cm * 10;
            TEW_mm_loc       = W_evap_FC_mm - W_evap_min_mm;

            if W_evap_actual_mm > W_evap_FC_mm
                De_mm = 0;
            else
                De_mm = W_evap_FC_mm - W_evap_actual_mm;
            end
            De_mm = max(0, min(De_mm, TEW_mm_loc));
            De_hourly(end+1) = De_mm;
            R_sl_hourly(end+1) = W_evap_actual_mm - W_evap_min_mm;
        end
    end

    if mod(day, 10) == 0
        fprintf(fid_log, '       Day %d/%d processed\n', day, n_completed);
    end
end

fprintf(fid_log, '     -> %d time steps processed\n', length(time_hourly_depl));

% Vectores columna
d.time   = time_hourly_depl(:);
d.Dr     = Dr_hourly(:);
d.De     = De_hourly(:);
d.TAW    = TAW_hourly(:);
d.RAW    = RAW_hourly(:);
d.R      = R_hourly(:);
d.R_wp   = R_wp_hourly(:);
d.R_fc   = R_fc_hourly(:);
d.R_max  = R_max_hourly(:);
d.R_sl   = R_sl_hourly(:);
d.TEW    = cfgp.Cf.TEW_mm;
d.REW    = cfgp.Cf.REW_mm;
d.Rsl_max = 1000*(cfgp.soil.theta_s - 0.5*cfgp.Cf.theta_wp)*cfgp.Cf.Ze_m;
d.Rsl_TEW = d.TEW;
d.Rsl_REW = d.TEW - d.REW;
end

%% ========================================================================
%  FIGURA 1: Agotamientos (Dr y De)
%  ========================================================================

function render_fig_depletions(d, cfgp, base_date, plots_dir)
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end

time_dt = base_date + hours(round(d.time * 24));
n_time  = numel(d.time);
time_mid = time_dt(1) + (time_dt(end) - time_dt(1))/2;

TEW_mm = cfgp.Cf.TEW_mm;
REW_mm = cfgp.Cf.REW_mm;

fig1 = new_figure(13);

% --- Subplot 1: Dr ---
subplot(2,1,1);
hold on;

h1 = plot(time_dt, d.TAW, 'r--', 'LineWidth', 1.5, 'DisplayName', 'TAW (total available water)');
h2 = plot(time_dt, d.RAW, '-', 'Color', [0 0.6 0], 'LineWidth', 0.8, 'DisplayName', 'RAW (readily available water)');
h3 = plot(time_dt, d.Dr, 'b-', 'LineWidth', 2, 'DisplayName', 'D_r (root-zone depletion)');

ylabel('Depletion [mm]');
title('Root-zone depletion D_r (hourly resolution)');
lgd = legend([h1, h2, h3], 'Location', 'best');
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
grid on;
xlim([time_dt(1), time_dt(end)]);
xtickformat('dd-MMM-yyyy');
ylim([0, max(d.TAW)*1.1]);
hold off;

% --- Subplot 2: De ---
subplot(2,1,2);
hold on;

fill([time_dt(1); time_dt(end); time_dt(end); time_dt(1)], ...
     [0; 0; REW_mm; REW_mm], ...
     [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(time_mid, REW_mm/2, 'Stage I (energy-limited)', ...
     'HorizontalAlignment', 'center', 'FontSize', 8, 'Color', [0 0.5 0]);

fill([time_dt(1); time_dt(end); time_dt(end); time_dt(1)], ...
     [REW_mm; REW_mm; TEW_mm; TEW_mm], ...
     [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(time_mid, (REW_mm + TEW_mm)/2, 'Stage II (falling-rate)', ...
     'HorizontalAlignment', 'center', 'FontSize', 8, 'Color', [0.6 0.4 0]);

h4 = plot([time_dt(1), time_dt(end)], [TEW_mm, TEW_mm], ...
          'r--', 'LineWidth', 1.5, 'DisplayName', 'TEW (total evaporable water)');
h5 = plot([time_dt(1), time_dt(end)], [REW_mm, REW_mm], ...
          '--', 'Color', [0 0.6 0], 'LineWidth', 1.5, 'DisplayName', 'REW (readily evaporable water)');
h6 = plot(time_dt, d.De, 'b-', 'LineWidth', 2, 'DisplayName', 'D_e (evaporative-layer depletion)');

ylabel('Depletion [mm]');
xlabel('Date');
title('Surface evaporative layer depletion D_e (hourly resolution)');
lgd = legend([h4, h5, h6], 'Location', 'best');
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
grid on;
xlim([time_dt(1), time_dt(end)]);
xtickformat('dd-MMM-yyyy');
ylim([0, TEW_mm*1.2]);
hold off;

save_figure(fig1, plots_dir, 'fao_depletion_evolution');
end

%% ========================================================================
%  FIGURA 2: Reserva hidrica capa superficial (Rsl)
%  ========================================================================

function render_fig_surface_reserve(d, cfgp, results, base_date, plots_dir)
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end

time_dt  = base_date + hours(round(d.time * 24));
time_75  = time_dt(1) + 0.75*(time_dt(end) - time_dt(1));
n_completed = results.meta.n_days;

% Rmax FAO-56 horario
Rmax_plot_hourly = d.R_max;
if isfield(results, 'FAO56') && isfield(results.FAO56, 'Rmax_mm')
    Rmax_FAO_hourly = [];
    for dd = 1:size(results.FAO56.Rmax_mm, 1)
        Rmax_FAO_hourly = [Rmax_FAO_hourly; results.FAO56.Rmax_mm(dd, :)']; %#ok<AGROW>
    end
    n_rmax = min(numel(time_dt), numel(Rmax_FAO_hourly));
    if n_rmax > 0
        Rmax_plot_hourly = Rmax_plot_hourly(:);
        Rmax_plot_hourly(1:n_rmax) = Rmax_FAO_hourly(1:n_rmax);
    end
end
Rmax_plot_hourly = Rmax_plot_hourly(:);
n_plot = min(numel(Rmax_plot_hourly), numel(time_dt));
Rmax_plot_hourly = Rmax_plot_hourly(1:n_plot);

fig2 = new_figure(12);
hold on;

% Zonas sombreadas
fill([time_dt(1); time_dt(end); time_dt(end); time_dt(1)], ...
     [0; 0; d.Rsl_REW; d.Rsl_REW], ...
     [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(time_75, (d.Rsl_REW)/2, 'Stage II (falling-rate)', ...
     'HorizontalAlignment', 'center', 'FontSize', 8, 'Color', [0.6 0.4 0], 'FontWeight', 'bold');

fill([time_dt(1); time_dt(end); time_dt(end); time_dt(1)], ...
     [d.Rsl_REW; d.Rsl_REW; d.Rsl_TEW; d.Rsl_TEW], ...
     [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(time_75, (d.Rsl_REW + d.Rsl_TEW)/2, 'Stage I (energy-limited)', ...
     'HorizontalAlignment', 'center', 'FontSize', 8, 'Color', [0 0.5 0], 'FontWeight', 'bold');

fill([time_dt(1); time_dt(end); time_dt(end); time_dt(1)], ...
     [d.Rsl_TEW; d.Rsl_TEW; d.Rsl_max; d.Rsl_max], ...
     [0.7 0.9 1.0], 'EdgeColor', 'none', 'FaceAlpha', 0.3);
text(time_75, (d.Rsl_TEW + d.Rsl_max)/2, 'Saturation / excess', ...
     'HorizontalAlignment', 'center', 'FontSize', 8, 'Color', [0 0.3 0.7], 'FontWeight', 'bold');

h12 = plot(time_dt, d.Rsl_REW*ones(length(time_dt),1), ...
          'Color', [0.9 0.6 0], 'LineWidth', 1.5, 'LineStyle', '--', ...
          'DisplayName', 'R_{sl,REW} (Stage I/II transition)');
h13 = plot(time_dt, d.Rsl_TEW*ones(length(time_dt),1), ...
          '--', 'Color', [0 0.6 0], 'LineWidth', 1.5, 'DisplayName', 'R_{sl,TEW} (field capacity)');
h14 = plot(time_dt, d.Rsl_max*ones(length(time_dt),1), ...
          'b-', 'LineWidth', 1.5, 'DisplayName', 'R_{sl,max} (saturation)');
h15 = plot(time_dt, d.R_sl, 'k-', 'LineWidth', 2.5, ...
           'DisplayName', 'R_{sl,HYDRUS} (reference plant)');

% FAO-56 lazo abierto
if isfield(results, 'FAO56')
    t_FAO_hours = [];
    R_sl_FAO_hourly = [];
    for dd = 1:size(results.FAO56.R_mm, 1)
        t_day_h = (dd-1)*24 + (0:23);
        t_FAO_hours = [t_FAO_hours; t_day_h(:)]; %#ok<AGROW>
        R_sl_FAO_hourly = [R_sl_FAO_hourly; results.FAO56.Rsl_mm(dd, :)']; %#ok<AGROW>
    end
    t_FAO_hourly_dt = base_date + hours(t_FAO_hours);
    n_fao = numel(R_sl_FAO_hourly);
    t_FAO_hourly_dt = t_FAO_hourly_dt(1:n_fao);
    R_sl_FAO_hourly = R_sl_FAO_hourly(1:n_fao);
    h17 = plot(t_FAO_hourly_dt, R_sl_FAO_hourly, '--', 'Color', [0.8 0.4 0], ...
         'LineWidth', 1.5, 'DisplayName', 'R_{sl,pred} (prediction model)');
    lgd = legend([h15, h17, h12, h13, h14], 'Location', 'northoutside', 'NumColumns', 3);
else
    lgd = legend([h15, h12, h13, h14], 'Location', 'northoutside', 'NumColumns', 3);
end

ylabel('Water reserve [mm]');
xlabel('Date');
title('Surface-layer water reserve R_{sl} (hourly resolution)');
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
grid on;
xlim([time_dt(1), time_dt(end)]);
xtickformat('dd-MMM-yyyy');
ylim([0, d.Rsl_max*1.05]);
hold off;

save_figure(fig2, plots_dir, 'fao_reserve_Rsl_evolution');
end

%% ========================================================================
%  FIGURA 3: Reserva hidrica zona radicular (R)
%  ========================================================================

function render_fig_root_reserve(d, cfgp, results, base_date, plots_dir)
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end

time_dt = base_date + hours(round(d.time * 24));
n_completed = results.meta.n_days;

% Determinar si hay datos para subplot de comparacion
has_comparison = isfield(results, 'FAO56') && ~isempty(d.R);

if has_comparison
    fig3 = new_figure(9.7);
    ax1 = subplot(3, 1, [1 2]);
else
    fig3 = new_figure(11);
    ax1 = gca;
end
hold on;

% Lineas de referencia
h7  = plot(time_dt, d.R_wp, 'r-', 'LineWidth', 1.5, 'DisplayName', 'R_{wp} (wilting point)');

% La consigna diaria: el valor con el que el controlador compara su variable al
% empezar cada dia, reconstruido como en metrics.txt.
S_sp = sim.control_metrics(cfgp.Cs, results, n_completed, cfgp.Ch, cfgp.Cf, '');
R_sp = S_sp.series.R_RAW(:);
h8b = stairs(base_date + days((0:n_completed)'), [R_sp; R_sp(end)], '-', ...
             'LineWidth', 1.5, 'Color', [0.6 0 0.8], ...
             'DisplayName', 'R_{RAW} (daily set-point)');

h9  = plot(time_dt, d.R_fc, '--', 'Color', [0 0.6 0], 'LineWidth', 1.5, 'DisplayName', 'R_{FC} (field capacity)');

% Reserva actual
h11 = plot(time_dt, d.R, 'k-', 'LineWidth', 2.5, 'DisplayName', 'R_{HYDRUS} (reference plant)');
R_top = max([d.R_fc(:); d.R(:)]);

% FAO-56 lazo abierto
t_FAO_hourly_dt = [];
R_FAO_hourly = [];
if isfield(results, 'FAO56')
    t_FAO_hours  = [];
    for dd = 1:size(results.FAO56.R_mm, 1)
        t_day_h = (dd-1)*24 + (0:23);
        t_FAO_hours  = [t_FAO_hours; t_day_h(:)]; %#ok<AGROW>
        R_FAO_hourly = [R_FAO_hourly; results.FAO56.R_mm(dd, :)']; %#ok<AGROW>
    end
    t_FAO_hourly_dt = base_date + hours(t_FAO_hours);
    n_fao = numel(R_FAO_hourly);
    t_FAO_hourly_dt = t_FAO_hourly_dt(1:n_fao);
    R_FAO_hourly    = R_FAO_hourly(1:n_fao);
    % La etiqueta depende del modo: solo en open_loop la trayectoria FAO es libre.
    % En los demas modos el estado se re-inicializa a diario y llamarla "lazo
    % abierto" seria falso.
    fb_mode = "open_loop";
    if isfield(results.meta, 'feedback_mode')
        fb_mode = string(results.meta.feedback_mode);
    end
    switch fb_mode
        case "hydrus_state"
            fao_label = 'R_{pred} (prediction model, updated daily: full state)';
        case "sensor_estimator"
            fao_label = 'R_{pred} (prediction model, updated daily: observer)';
        otherwise
            fao_label = 'R_{pred} (prediction model, free-running)';
    end
    h16 = plot(t_FAO_hourly_dt, R_FAO_hourly, '-', 'Color', [0.8 0.4 0], ...
         'LineWidth', 1.5, 'DisplayName', fao_label);
    h_leg = [h11, h16];
    R_top = max(R_top, max(R_FAO_hourly));

    % Reserva reconstruida desde el sensor virtual. Se calcula en todos los
    % modos; cuando NO se realimenta es un diagnostico pasivo del error de
    % reconstruccion bajo la misma trayectoria de la planta.
    if fb_mode == "sensor_estimator"
        est_label = 'R_{est} (observer, fed back)';
    else
        est_label = 'R_{est} (observer, not fed back)';
    end

    % Puntos de FIN DE DIA: la estimacion que consume el lazo y la que mide
    % metrics.txt (mapa de Cs.estimator, ajustado a pares de fin de dia). Cada
    % punto va en el cierre de su dia.
    if isfield(results.FAO56, 'R_sensor_est')
        R_est_daily = results.FAO56.R_sensor_est(:);
        n_est = min(numel(R_est_daily), n_completed);
        R_est_daily = R_est_daily(1:n_est);
        t_est = base_date + days((1:n_est)');   % cierre del dia k
        ok_est = isfinite(R_est_daily);
        if any(ok_est)
            h17 = plot(t_est(ok_est), R_est_daily(ok_est), 'o', ...
                 'Color', [0 0.6 0.5], 'MarkerFaceColor', [0 0.6 0.5], ...
                 'MarkerSize', 2.5, 'DisplayName', est_label);
            h_leg(end+1) = h17;
            R_top = max(R_top, max(R_est_daily(ok_est)));
        end
    end

    lgd = legend([h_leg, h7, h8b, h9], 'Location', 'northoutside', 'NumColumns', 2);
else
    lgd = legend([h11, h7, h8b, h9], 'Location', 'northoutside', 'NumColumns', 2);
end
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);

ylabel('Water reserve [mm]');
title('Root-zone water reserve R (hourly resolution)');
grid on;
xlim([time_dt(1), time_dt(end)]);
xtickformat('dd-MMM-yyyy');
ylim([0, R_top*1.05]);
if has_comparison
    set(ax1, 'XTickLabel', []);
end
hold off;

% ========== SUBPLOT INFERIOR: Residuo FAO-56 vs HYDRUS ==========
if has_comparison && ~isempty(R_FAO_hourly)
    ax2 = subplot(3, 1, 3);
    hold on;

    % Interpolar FAO-56 a la malla temporal de HYDRUS
    t_hydrus_hours = d.time(:) * 24;
    t_fao_hours_vec = hours(t_FAO_hourly_dt - base_date);
    R_fao_interp = interp1(t_fao_hours_vec, R_FAO_hourly, t_hydrus_hours, 'linear');

    residuo = R_fao_interp - d.R;

    % Eliminar NaN de los bordes de interpolacion
    valid = ~isnan(residuo);
    t_valid = time_dt(valid);
    res_valid = residuo(valid);

    if ~isempty(res_valid)
        % Area sombreada del residuo (positivo = FAO sobreestima, negativo = subestima)
        pos_res = max(res_valid, 0);
        neg_res = min(res_valid, 0);
        area(t_valid, pos_res, 'FaceColor', [0.9 0.6 0.6], 'EdgeColor', 'none', ...
             'FaceAlpha', 0.5, 'DisplayName', 'Prediction model overestimates');
        area(t_valid, neg_res, 'FaceColor', [0.6 0.6 0.9], 'EdgeColor', 'none', ...
             'FaceAlpha', 0.5, 'DisplayName', 'Prediction model underestimates');
        plot(t_valid, res_valid, '-', 'Color', [0.2 0.2 0.2], 'LineWidth', 1.2, ...
             'DisplayName', 'Residual');

        % Linea cero
        plot([time_dt(1), time_dt(end)], [0, 0], 'k--', 'LineWidth', 0.8, ...
             'HandleVisibility', 'off');

        % El titulo no lleva estadisticas: las del modelo de prediccion son las
        % de fin de dia de metrics.txt.
        title('Residual R_{pred} - R_{HYDRUS}, hourly values');

        % Posicion fija: con 'best' la leyenda tapaba un tramo de la curva.
        legend('Location', 'northeast');
    end

    ylabel('\DeltaR [mm]');
    xlabel('Date');
    grid on;
    xlim([time_dt(1), time_dt(end)]);
    xtickformat('dd-MMM-yyyy');
    hold off;

    linkaxes([ax1, ax2], 'x');
end

save_figure(fig3, plots_dir, 'fao_reserve_R_evolution');
end

%% ========================================================================
%  FIGURA 4: Componentes ET (horario)
%  ========================================================================

function render_fig_et_components(results, n_completed, base_date, daily_dir, plots_dir)
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end

fprintf(fid_log, '   Generating ET components figure...\n');

t_ET_hours = [];
ET0_h_vec = [];  E_pot_h_vec = [];  T_pot_h_vec = [];
E_act_h_vec = []; T_act_h_vec = []; ETc_act_h_vec = [];

for dd = 1:n_completed
    t_day_h = (dd-1)*24 + (0:23);
    t_ET_hours    = [t_ET_hours;    t_day_h(:)]; %#ok<AGROW>
    ET0_h_vec     = [ET0_h_vec;     results.forcing.ET0_hourly(dd,:)']; %#ok<AGROW>
    E_pot_h_vec   = [E_pot_h_vec;   results.forcing.E_pot_hourly(dd,:)']; %#ok<AGROW>
    T_pot_h_vec   = [T_pot_h_vec;   results.forcing.T_pot_hourly(dd,:)']; %#ok<AGROW>
    E_act_h_vec   = [E_act_h_vec;   results.FAO56.E_actual_h(dd,:)']; %#ok<AGROW>
    T_act_h_vec   = [T_act_h_vec;   results.FAO56.T_actual_h(dd,:)']; %#ok<AGROW>
    ETc_act_h_vec = [ETc_act_h_vec; results.FAO56.ETc_h(dd,:)']; %#ok<AGROW>
end
t_ET_dt = base_date + hours(t_ET_hours);
ETc_pot_h_vec = E_pot_h_vec + T_pot_h_vec;

% --- Cargar ET real de HYDRUS desde T_Level.out ---
has_hydrus_et = false;
E_hyd_h_vec = []; T_hyd_h_vec = []; ETc_hyd_h_vec = [];

% Intentar leer desde results.hydrus.ET (datos en memoria)
if isfield(results, 'hydrus') && isfield(results.hydrus, 'ET') && any(results.hydrus.ET.E_act_h(:))
    has_hydrus_et = true;
    for dd = 1:n_completed
        E_hyd_h_vec   = [E_hyd_h_vec;   results.hydrus.ET.E_act_h(dd,:)']; %#ok<AGROW>
        T_hyd_h_vec   = [T_hyd_h_vec;   results.hydrus.ET.T_act_h(dd,:)']; %#ok<AGROW>
        ETc_hyd_h_vec = [ETc_hyd_h_vec; results.hydrus.ET.ETc_act_h(dd,:)']; %#ok<AGROW>
    end
else
    % Fallback: leer directamente de daily_outputs (post-procesado)
    try
        for dd = 1:n_completed
            day_dir_k = fullfile(daily_dir, sprintf('day_%03d', dd));
            tl = hydrus.read_T_Level(day_dir_k);
            E_hyd_h_vec   = [E_hyd_h_vec;   tl.E_act_hourly(:)]; %#ok<AGROW>
            T_hyd_h_vec   = [T_hyd_h_vec;   tl.T_act_hourly(:)]; %#ok<AGROW>
            ETc_hyd_h_vec = [ETc_hyd_h_vec; tl.ETc_act_hourly(:)]; %#ok<AGROW>
        end
        has_hydrus_et = true;
    catch
        fprintf(fid_log, '   (!) T_Level.out unavailable; reference-plant ET subplot skipped.\n');
    end
end

% --- Determinar layout ---
if has_hydrus_et
    n_subplots = 3;
    fig_height = 14;
else
    n_subplots = 2;
    fig_height = 10.5;
end

fig4 = new_figure(fig_height);

ax4_1 = subplot(n_subplots,1,1);
hold on;
plot(t_ET_dt, ET0_h_vec, 'k-', 'LineWidth', 1.0, 'DisplayName', 'ET_0');
plot(t_ET_dt, E_pot_h_vec, 'b-', 'LineWidth', 1.0, 'DisplayName', 'E_{pot}');
plot(t_ET_dt, T_pot_h_vec, 'g-', 'LineWidth', 1.0, 'DisplayName', 'T_{pot}');
plot(t_ET_dt, ETc_pot_h_vec, 'r-', 'LineWidth', 1.5, 'DisplayName', 'ET_{c,pot}');
ylabel('ET [mm/h]');
title('Potential evapotranspiration components (hourly)');
lgd = legend('Location', 'best');
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
grid on;
xlim([t_ET_dt(1), t_ET_dt(end)]);
xtickformat('dd-MMM-yyyy');
hold off;

ax4_2 = subplot(n_subplots,1,2);
hold on;
plot(t_ET_dt, E_act_h_vec, 'b-', 'LineWidth', 1.0, 'DisplayName', 'E_{act} (prediction model)');
plot(t_ET_dt, T_act_h_vec, 'g-', 'LineWidth', 1.0, 'DisplayName', 'T_{act} (prediction model)');
plot(t_ET_dt, ETc_act_h_vec, 'r-', 'LineWidth', 1.5, 'DisplayName', 'ET_{c,act} (prediction model)');
ylabel('ET [mm/h]');
if ~has_hydrus_et, xlabel('Date'); end
title('Actual evapotranspiration components: prediction model (hourly)');
lgd = legend('Location', 'best');
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
grid on;
xlim([t_ET_dt(1), t_ET_dt(end)]);
xtickformat('dd-MMM-yyyy');
hold off;

if has_hydrus_et
    ax4_3 = subplot(n_subplots,1,3);
    hold on;
    plot(t_ET_dt, E_hyd_h_vec, 'b-', 'LineWidth', 1.0, 'DisplayName', 'E_{act} (reference plant)');
    plot(t_ET_dt, T_hyd_h_vec, 'g-', 'LineWidth', 1.0, 'DisplayName', 'T_{act} (reference plant)');
    plot(t_ET_dt, ETc_hyd_h_vec, 'r-', 'LineWidth', 1.5, 'DisplayName', 'ET_{c,act} (reference plant)');
    ylabel('ET [mm/h]');
    xlabel('Date');
    title('Actual evapotranspiration components: reference plant (hourly)');
    lgd = legend('Location', 'best');
    lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
    grid on;
    xlim([t_ET_dt(1), t_ET_dt(end)]);
    xtickformat('dd-MMM-yyyy');
    hold off;
    linkaxes([ax4_1, ax4_2, ax4_3], 'x');
else
    linkaxes([ax4_1, ax4_2], 'x');
end

save_figure(fig4, plots_dir, 'et_components');
end

%% ========================================================================
%  FIGURA 5: Coeficientes cultivo y raices
%  ========================================================================

function render_fig_crop_params(results, cl, crop_curves, n_completed, plots_dir)
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end

Kcb_day   = crop_curves.Kcb_day;
Kcmax_day = crop_curves.Kcmax_day;
h_day     = crop_curves.h_day;

t_hourly     = cl.hourly.Time;
Zr_hourly_cm = reshape(results.forcing.Zr_m_hourly', [], 1) * 100;
n_time       = min(numel(t_hourly), numel(Zr_hourly_cm));
t_hourly     = t_hourly(1:n_time);
Zr_hourly_cm = Zr_hourly_cm(1:n_time);

n_comp = results.meta.n_days;
Kcb_hourly   = [];
Kcmax_hourly = [];
h_hourly_cm  = [];
for dd = 1:n_comp
    if dd < n_comp
        Kcb_hourly   = [Kcb_hourly;   linspace(Kcb_day(dd),   Kcb_day(dd+1),   24)']; %#ok<AGROW>
        Kcmax_hourly = [Kcmax_hourly;  linspace(Kcmax_day(dd), Kcmax_day(dd+1), 24)']; %#ok<AGROW>
        h_hourly_cm  = [h_hourly_cm;   linspace(h_day(dd)*100, h_day(dd+1)*100, 24)']; %#ok<AGROW>
    else
        Kcb_hourly   = [Kcb_hourly;   repmat(Kcb_day(dd),   24, 1)]; %#ok<AGROW>
        Kcmax_hourly = [Kcmax_hourly;  repmat(Kcmax_day(dd), 24, 1)]; %#ok<AGROW>
        h_hourly_cm  = [h_hourly_cm;   repmat(h_day(dd)*100, 24, 1)]; %#ok<AGROW>
    end
end

fig5 = new_figure(12);

ax5_1 = subplot(3,1,1);
plot(t_hourly, Kcb_hourly(1:n_time), 'b-', 'LineWidth', 1.5); hold on;
plot(t_hourly, Kcmax_hourly(1:n_time), 'r--', 'LineWidth', 1);
ylabel('Coefficient [-]');
title('Crop coefficients');
lgd = legend('K_{cb}', 'K_{c,max}', 'Location', 'southeast');
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
grid on;
xtickformat('dd-MMM-yyyy');

ax5_2 = subplot(3,1,2);
plot(t_hourly, Zr_hourly_cm, 'g-', 'LineWidth', 1.5);
ylabel('Depth [cm]');
title('Rooting depth');
grid on;
xtickformat('dd-MMM-yyyy');

ax5_3 = subplot(3,1,3);
plot(t_hourly, h_hourly_cm(1:n_time), 'm-', 'LineWidth', 1.5);
ylabel('Height [cm]');
xlabel('Date');
title('Crop height');
grid on;
xtickformat('dd-MMM-yyyy');

linkaxes([ax5_1, ax5_2, ax5_3], 'x');
xlim(ax5_1, [t_hourly(1), t_hourly(end)]);

save_figure(fig5, plots_dir, 'crop_parameters');
end

%% ========================================================================
%  FIGURA 6: theta(t) y h(t) con resolucion horaria
%  ========================================================================

function render_fig_theta_h_hourly(cfgp, n_completed, daily_dir, base_date, plots_dir)
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end

fprintf(fid_log, '   Generating hourly theta(t) and h(t) figure...\n');

z_depths_cm = -cfgp.plots.z_theta_cm;

time_hourly    = [];
theta_hourly   = [];
h_hourly       = [];
z_profile_cm   = [];

for day = 1:n_completed
    day_dir_k = fullfile(daily_dir, sprintf('day_%03d', day));
    nod_file  = fullfile(day_dir_k, 'Nod_Inf.out');

    if ~exist(nod_file, 'file'), continue; end

    nod = hydrus.read_Nod_Inf(nod_file);
    if day > 1 && length(nod.t) > 1
        indices = 2:length(nod.t);
        nod.t     = nod.t(indices);
        nod.theta = nod.theta(:, indices);
        nod.head  = nod.head(:, indices);
    end

    if isempty(z_profile_cm)
        z_profile_cm = nod.z;
        idx_depths = zeros(size(z_depths_cm));
        for i = 1:length(z_depths_cm)
            [~, idx_depths(i)] = min(abs(z_profile_cm + z_depths_cm(i)));
        end
    end

    t_abs = (day - 1) + nod.t;
    time_hourly  = [time_hourly; t_abs]; %#ok<AGROW>
    theta_hourly = [theta_hourly, nod.theta(idx_depths, :)]; %#ok<AGROW>
    h_hourly     = [h_hourly,     nod.head(idx_depths, :)]; %#ok<AGROW>

    if mod(day, 10) == 0
        fprintf(fid_log, '       Day %d/%d processed\n', day, n_completed);
    end
end

if isempty(theta_hourly), return; end

time_hourly_dt = base_date + hours(round(time_hourly * 24));
n_time = min(numel(time_hourly_dt), size(theta_hourly, 2));
time_hourly_dt  = time_hourly_dt(1:n_time);
theta_hourly    = theta_hourly(:, 1:n_time);
h_hourly        = h_hourly(:, 1:n_time);

fig6 = new_figure(11);
tl6 = tiledlayout(fig6, 2, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
colors = depth_colors(length(z_depths_cm));

% --- Subplot 1: theta(t) ---
ax6_1 = nexttile(tl6);
hold on;

for i = 1:length(z_depths_cm)
    plot(time_hourly_dt, theta_hourly(i, :), '-', ...
         'LineWidth', 1.2, 'Color', colors(i, :), ...
         'DisplayName', sprintf('z = %.0f cm', z_depths_cm(i)));
end
plot([time_hourly_dt(1), time_hourly_dt(end)], ...
     [cfgp.Cf.theta_fc, cfgp.Cf.theta_fc], ...
     '--', 'Color', [0 0.6 0], 'LineWidth', 1.5, 'DisplayName', '\theta_{FC} (field capacity)');
plot([time_hourly_dt(1), time_hourly_dt(end)], ...
     [cfgp.Cf.theta_wp, cfgp.Cf.theta_wp], ...
     'r--', 'LineWidth', 1.5, 'DisplayName', '\theta_{WP} (wilting point)');

ylabel('\theta [m^3/m^3]');
title('Volumetric water content (hourly resolution)');
lgd = legend(ax6_1, 'NumColumns', 4);
lgd.Layout.Tile = 'north';
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
grid on;
xlim([time_hourly_dt(1), time_hourly_dt(end)]);
xtickformat('dd-MMM-yyyy');
ylim([cfgp.Cf.theta_wp - 0.01, cfgp.hydrus_soil.theta_s + 0.02]);
set(ax6_1, 'XTickLabel', []);
hold off;

% --- Subplot 2: h(t) ---
ax6_2 = nexttile(tl6);
hold on;

h_min = max(abs(h_hourly(:)))*1.2;
for i = 1:length(z_depths_cm)
    plot(time_hourly_dt, h_hourly(i, :), '-', ...
        'LineWidth', 1.2, 'Color', colors(i, :), 'HandleVisibility', 'off');
end

if isfield(cfgp.selector_in, 'G') && isfield(cfgp.selector_in.G, 'Feddes')
    Feddes = cfgp.selector_in.G.Feddes;
    if isfield(Feddes, 'POpt')
        POpt = -abs(Feddes.POpt);
        plot([time_hourly_dt(1), time_hourly_dt(end)], [POpt, POpt], ...
             'b--', 'LineWidth', 1.5, 'DisplayName', 'P_{Opt} (optimal uptake)');
    end
    if isfield(Feddes, 'P2H')
        P2H = -abs(Feddes.P2H);
        plot([time_hourly_dt(1), time_hourly_dt(end)], [P2H, P2H], ...
             '--', 'Color', [0.9 0.6 0], 'LineWidth', 1.5, 'DisplayName', 'P_{2H} (stress onset, high demand)');
    end

    h_min = max(h_min, abs(Feddes.P2H)*1.2);
end

ylabel('h [cm]');
xlabel('Date');
title('Pressure head (hourly resolution)');
lgd = legend('Location', 'southeast', 'NumColumns', 2);
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
grid on;
xlim([time_hourly_dt(1), time_hourly_dt(end)]);
xtickformat('dd-MMM-yyyy');
ylim([-h_min, 0]);
hold off;

linkaxes([ax6_1, ax6_2], 'x');

save_figure(fig6, plots_dir, 'theta_h_evolution_hourly');
end

%% ========================================================================
%  FIGURA 7: Perfiles theta(z) en zona radicular (interactivo)
%  ========================================================================

function render_fig_theta_profiles(cfgp, results, run_dir, plots_dir)
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end

fprintf(fid_log, '   Generating hourly moisture profiles...\n');

n_completed = results.meta.n_days;
Ie_series = results.forcing.Ie_mm(:)';
[max_Ie, idx_max_Ie] = max(Ie_series);
day_to_plot = idx_max_Ie;

fprintf(fid_log, '     -> Analysing day %d (irrigation: %.1f mm)\n', day_to_plot, max_Ie);

day_dir = fullfile(run_dir, 'daily_outputs', sprintf('day_%03d', day_to_plot));
nod_file = fullfile(day_dir, 'Nod_Inf.out');

if ~exist(nod_file, 'file')
    warning('No data for day %d', day_to_plot);
    return;
end

nod = hydrus.read_Nod_Inf(nod_file);

if length(nod.t) > 24
    indices_time = (length(nod.t)-23):length(nod.t);
else
    indices_time = 1:length(nod.t);
end

times_day = nod.t(indices_time);
theta_day = nod.theta(:, indices_time);
z_nodes   = nod.z;

Zr_current_cm_h = results.forcing.Zr_m_hourly(day_to_plot,:)' * 100;
Zr_current_cm = Zr_current_cm_h(min(length(times_day), numel(Zr_current_cm_h)));
mask_root = z_nodes >= -Zr_current_cm;

z_root    = z_nodes(mask_root);
theta_root = theta_day(mask_root, :);

fig7 = new_figure(8.5);
hold on;

colors = parula(length(times_day));
for t = 1:length(times_day)
    hora_frac = times_day(t);
    hora_aprox = (hora_frac - floor(hora_frac)) * 24;
    if hora_aprox < 0.1, hora_aprox = 24; end
    plot(-z_root, theta_root(:, t), '-', 'Color', colors(t,:), 'LineWidth', 1.5, ...
         'DisplayName', sprintf('%02.0f:00 h', hora_aprox));
end

yline(cfgp.Cf.theta_fc, '--', 'FC', 'Color', [0 0.6 0], 'LineWidth', 2, 'HandleVisibility', 'off');
yline(cfgp.Cf.theta_wp, 'r--', 'WP', 'LineWidth', 2, 'HandleVisibility', 'off');

xlabel('Depth [cm] (0 = surface)');
ylabel('Volumetric water content \theta [m^3/m^3]');
title(sprintf('Root-zone moisture profiles (day %d)', day_to_plot));
grid on;
xlim([0, Zr_current_cm]);
ylim([0, cfgp.hydrus_soil.theta_s]);

lgd = legend('Location', 'eastoutside', 'NumColumns', 2);
title(lgd, 'Hour');
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
hold off;

save_figure(fig7, plots_dir, 'theta_profiles');
end

%% ========================================================================
%  FIGURA 8: Precipitacion y riego (horario)
%  ========================================================================

function render_fig_water_inputs(results, cl, n_completed, plots_dir)
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end

fprintf(fid_log, '   Generating precipitation and irrigation figure...\n');

P_hourly_all = [];
I_hourly_all = [];

for k = 1:n_completed
    p_h = results.forcing.Prec_hourly(k,:)';
    i_h = results.forcing.Ie_hourly(k,:)';
    P_hourly_all = [P_hourly_all; p_h(:)]; %#ok<AGROW>
    I_hourly_all = [I_hourly_all; i_h(:)]; %#ok<AGROW>
end

num_hours = length(P_hourly_all);
time_hourly_all = cl.hourly.Time;
if num_hours + 1 == numel(time_hourly_all)
    P_hourly_all = [0; P_hourly_all];
    I_hourly_all = [0; I_hourly_all];
    num_hours = num_hours + 1;
end
n_time = min(numel(time_hourly_all), num_hours);
time_hourly_all = time_hourly_all(1:n_time);
P_hourly_all = P_hourly_all(1:n_time);
I_hourly_all = I_hourly_all(1:n_time);

total_P  = sum(P_hourly_all);
total_Ie = sum(I_hourly_all);
n_horas_P  = sum(P_hourly_all > 0.05);
n_horas_Ie = sum(I_hourly_all > 0.05);

fig8 = new_figure(8.4);

subplot(2,1,1);
hold on;
h1 = bar(time_hourly_all, I_hourly_all, 'FaceColor', [0.2 0.5 1.0], ...
         'EdgeColor', 'none', 'BarWidth', 1, ...
         'DisplayName', sprintf('Irrigation (%d h, %.1f mm total)', n_horas_Ie, total_Ie));
h2 = bar(time_hourly_all, P_hourly_all, 'FaceColor', [0.4 0.8 1.0], ...
         'EdgeColor', 'none', 'BarWidth', 1, 'FaceAlpha', 0.7, ...
         'DisplayName', sprintf('Rainfall (%d h, %.1f mm total)', n_horas_P, total_P));
ylabel('Intensity [mm/h]');
title(sprintf('Hourly water inputs (total = %.1f mm)', total_P + total_Ie));
lgd = legend([h1, h2], 'Location', 'best');
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
grid on;
xlim([time_hourly_all(1), time_hourly_all(end)]);
xtickformat('dd-MMM-yyyy');
hold off;

subplot(2,1,2);
hold on;
P_acum = cumsum(P_hourly_all);
Ie_acum = cumsum(I_hourly_all);
total_acum = P_acum + Ie_acum;
h3 = area(time_hourly_all, total_acum, 'FaceColor', [0.4 0.8 1.0], 'EdgeColor', 'none', ...
          'FaceAlpha', 0.6, 'DisplayName', 'Cumulative irrigation plus rainfall');
h4 = area(time_hourly_all, Ie_acum, 'FaceColor', [0.2 0.5 1.0], 'EdgeColor', 'none', ...
          'FaceAlpha', 0.8, 'DisplayName', 'Cumulative irrigation');
plot(time_hourly_all, total_acum, '-', 'Color', [0.3 0.7 0.9], 'LineWidth', 1.5, 'HandleVisibility', 'off');
plot(time_hourly_all, Ie_acum, 'b-', 'LineWidth', 1.5, 'HandleVisibility', 'off');
ylabel('Water input [mm]');
xlabel('Date');
title('Cumulative water inputs (hourly)');
lgd = legend([h4, h3], 'Location', 'northwest');
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
grid on;
xlim([time_hourly_all(1), time_hourly_all(end)]);
xtickformat('dd-MMM-yyyy');
hold off;

save_figure(fig8, plots_dir, 'water_inputs_hourly');
end

%% ========================================================================
%  FIGURA 11: Sensores virtuales (humedad volumetrica)
%  ========================================================================

function render_fig_virtual_sensors(cfgp, results, cl, n_completed, plots_dir)
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end

fprintf(fid_log, '   Generating virtual sensor figure...\n');

if ~isfield(results.hydrus, 'sensors') || isempty(results.hydrus.sensors) || isempty(results.hydrus.sensors{1})
    fprintf(fid_log, '   [!] No sensor data found.\n');
    return;
end

sensors_ref    = results.hydrus.sensors{1};
n_sensors_plot = length(sensors_ref);
sensor_ids     = {sensors_ref.ID};
sensor_depths  = [sensors_ref.Depth];

time_hourly_sensors = [];
sensor_data_all = cell(1, n_sensors_plot);

for k = 1:n_completed
    hora_ini = (k-1)*24 + 1;
    hora_fin = min(k*24, numel(cl.hourly.Time));
    t_vec = cl.hourly.Time(hora_ini:hora_fin);
    n_hours_day = numel(t_vec);
    time_hourly_sensors = [time_hourly_sensors; t_vec]; %#ok<AGROW>

    day_sensors = results.hydrus.sensors{k};
    if length(day_sensors) == n_sensors_plot
        for s = 1:n_sensors_plot
            vals = day_sensors(s).values(:);
            if numel(vals) < n_hours_day
                vals = [vals; nan(n_hours_day - numel(vals), 1)]; %#ok<AGROW>
            else
                vals = vals(1:n_hours_day);
            end
            sensor_data_all{s} = [sensor_data_all{s}; vals]; %#ok<AGROW>
        end
    else
        for s = 1:n_sensors_plot
            sensor_data_all{s} = [sensor_data_all{s}; nan(n_hours_day,1)]; %#ok<AGROW>
        end
    end
end

fig11 = new_figure(6.9);
% Misma disposicion que la figura de theta(t) y h(t), para que el eje del
% tiempo tenga el mismo ancho en las dos y puedan imprimirse a la misma escala.
tl11 = tiledlayout(fig11, 1, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
ax11 = nexttile(tl11);
hold on;

% Se dibujan las profundidades de Cs.plots.depth_sensors_cm (ausente = todas) y
% siempre la sonda que lee el observador, con trazo mas grueso.
id_obs = "";
if isfield(cfgp.Cs, 'estimator') && isfield(cfgp.Cs.estimator, 'sensor_id')
    id_obs = string(cfgp.Cs.estimator.sensor_id);
end
es_obs  = string(sensor_ids) == id_obs;
dibujar = true(1, n_sensors_plot);
if isfield(cfgp.plots, 'depth_sensors_cm')
    dibujar = ismember(sensor_depths, cfgp.plots.depth_sensors_cm) | es_obs;
end
idx_sen = find(dibujar);
[~, orden] = sort(sensor_depths(idx_sen));
idx_sen = idx_sen(orden);
colors_sen = depth_colors(numel(idx_sen));
for i = 1:numel(idx_sen)
    s = idx_sen(i);
    if es_obs(s)
        plot(time_hourly_sensors, sensor_data_all{s}, '-', ...
             'LineWidth', 2, 'Color', colors_sen(i,:), ...
             'DisplayName', sprintf('z = %.0f cm (read by the observer)', sensor_depths(s)));
    else
        plot(time_hourly_sensors, sensor_data_all{s}, '-', ...
             'LineWidth', 1, 'Color', colors_sen(i,:), ...
             'DisplayName', sprintf('z = %.0f cm', sensor_depths(s)));
    end
end

% Lineas de referencia
yline(cfgp.Cf.theta_fc, '--', 'Color', [0 0.6 0], 'LineWidth', 1.5, ...
      'DisplayName', '\theta_{FC} (field capacity)');
yline(cfgp.Cf.theta_wp, 'r--', 'LineWidth', 1.5, ...
      'DisplayName', '\theta_{WP} (wilting point)');

ylabel('\theta [m^3/m^3]');
xlabel('Date');
title('Virtual soil-moisture sensor readings (hourly resolution)');
lgd = legend(ax11, 'NumColumns', 4);
lgd.Layout.Tile = 'north';
lgd.ItemHitFcn = @(src,event) toggle_visibility(event);
grid on;

if ~isempty(time_hourly_sensors)
    xlim([time_hourly_sensors(1), time_hourly_sensors(end)]);
    xtickformat('dd-MMM-yyyy');
end
ylim([cfgp.Cf.theta_wp - 0.01, cfgp.hydrus_soil.theta_s + 0.02]);
hold off;

save_figure(fig11, plots_dir, 'virtual_sensors_evolution');
end

