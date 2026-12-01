%% fig_compare.m -- A0-A4 of Section 6 side by side
% Read-only: the daily series of metrics.control archived in results_summary.mat of the
% last run of each arm in results/section6_runs.txt (sim.control_metrics). One row per
% run, with common axes: the reference plant at the close of each day, the value the
% controller received at the start of each day, the daily set-point, irrigation and rainfall.
%
% Writes, to results/materials_<id>/ (B.out): fig_compare.pdf / .png.

here = fileparts(mfilename('fullpath'));
addpath(here);
if ~exist('s5_id', 'var'); s5_id = ''; end
B = section5_sources(s5_id);
addpath(B.root);
res = fullfile(B.root, 'results');

assert(numel(B.arm_ids) == 6, 'fig_compare:missing', 'No runs of A0-A5 in results/section6_runs.txt.');
ids = B.arm_ids(1:5)';
nom = ["A0  pulse, open loop", "A1  forecast-driven, open loop", ...
       "A2  pulse, virtual sensor and observer M1", ...
       "A3  pulse, virtual sensor and observer M2", ...
       "A4  pulse, full state"];

fig = figure('Units', 'centimeters', 'Position', [2, 2, 18, 11.2], 'Color', 'w');
theme(fig, 'light');
tl = tiledlayout(fig, 5, 1, 'TileSpacing', 'compact', 'Padding', 'compact');
ax = gobjects(1, 5);
for i = 1:5
    s = load(fullfile(res, ids(i), 'results_summary.mat')).summary.metrics.control.series;
    n = numel(s.Ie_mm);
    k = (1:n)';
    ax(i) = nexttile(tl);
    hold(ax(i), 'on');
    b1 = bar(ax(i), k - 0.5, s.Ie_mm(:), 0.9, 'FaceColor', [0.2 0.5 1], 'EdgeColor', 'none', ...
             'DisplayName', 'Daily irrigation');
    b2 = bar(ax(i), k - 0.5, s.Prec_mm(:), 0.9, 'FaceColor', [0.6 0.85 1], 'EdgeColor', 'none', ...
             'DisplayName', 'Daily rainfall');
    p1 = stairs(ax(i), (0:n)', [s.R_RAW(:); s.R_RAW(end)], '-', 'Color', [0.6 0 0.8], ...
                'LineWidth', 0.8, 'DisplayName', 'Daily set-point R_{RAW}');
    p2 = plot(ax(i), k, s.R_ref(:), 'k-', 'LineWidth', 1.1, ...
              'DisplayName', 'Reference plant, close of the day');
    p3 = plot(ax(i), k - 1, s.R_ctrl(:), '.', 'Color', [0.8 0.4 0], 'MarkerSize', 6, ...
              'DisplayName', 'Value the controller received');
    text(ax(i), 0.8, 45, nom(i), 'FontSize', 8, 'VerticalAlignment', 'middle');
    xlim(ax(i), [0, n]);
    ylim(ax(i), [0, 50]);
    yticks(ax(i), [0 20 40]);
    grid(ax(i), 'on');
    ylabel(ax(i), '[mm]');
    if i < 5
        ax(i).XTickLabel = [];
    else
        xlabel(ax(i), 'Days after sowing');
    end
    ax(i).FontSize = 8.5;
    ax(i).Toolbar.Visible = 'off';
    if i == 1
        lgd = legend(ax(i), [p2, p3, p1, b1, b2], 'NumColumns', 3, 'FontSize', 8);
        lgd.Layout.Tile = 'north';
    end
end
exportgraphics(fig, fullfile(B.out, 'fig_compare.pdf'), 'ContentType', 'vector');
exportgraphics(fig, fullfile(B.out, 'fig_compare.png'), 'Resolution', 300);
disp(ids);
