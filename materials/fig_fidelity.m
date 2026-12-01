%% fig_fidelity.m -- Figure and statistics of the prediction model against the reference plant
% Read-only on the archived reference run that section5_sources returns
% (pulse, open_loop, refill 1.0, 75 days).
%
% R_HYDRUS at every hourly print time is recomputed exactly as
% +plots/generate_all.m (load_depletion_reserve_data) does it: trapezoidal
% integral of theta(z) from Nod_Inf.out over the root zone, with Zr
% interpolated inside the day from results.forcing.Zr_m_hourly, minus theta_WP*Zr.
% R_pred is results.FAO56.R_mm, the plant-model reserve at the START of each
% hour (fao.Water_Reserve_FAO56 header), so element h of day k sits at
% (k-1) + (h-1)/24 days, the same instant as the HYDRUS print at t = (h-1)/24.
% Residual = R_pred - R_HYDRUS on the HYDRUS print times, as in the simulator.
%
% Writes, to results/materials_<id>/ (B.out): fig_fidelity.pdf / .png and fidelity_stats.txt.
% Run from anywhere:  matlab -batch "run('<this file>')"

out_dir = fileparts(mfilename('fullpath'));
addpath(out_dir);
if ~exist('s5_id', 'var'); s5_id = ''; end
if ~exist('humo', 'var'); humo = false; end
B       = section5_sources(s5_id, humo);
out_dir = B.out;
root    = B.root;
run_dir = B.ref;
[~, run_id] = fileparts(run_dir);
addpath(root);

S = load(fullfile(run_dir, 'results_complete.mat'), 'results', 'Ch', 'Cf', 'Cs');
results = S.results;  Ch = S.Ch;  Cf = S.Cf;  Cs = S.Cs;
n_days  = results.meta.n_days;
z_abs   = -Ch.perfil.z_nodes(:);          % depth below surface [cm], positive
daily_dir = fullfile(run_dir, 'daily_outputs');

%% R_HYDRUS at the hourly print times (same algorithm as the simulator's figure)
t_h = [];  R_h = [];  TAW_h = [];
for day = 1:n_days
    nod = hydrus.read_Nod_Inf(fullfile(daily_dir, sprintf('day_%03d', day), 'Nod_Inf.out'));
    if day > 1 && numel(nod.t) > 1          % t = 0 of day k repeats t = 1 of day k-1
        nod.t = nod.t(2:end);  nod.theta = nod.theta(:, 2:end);
    end
    Zr_day_cm_h = results.forcing.Zr_m_hourly(day, :)' * 100;
    for ts = 1:numel(nod.t)
        t_frac = min(max(nod.t(ts), 0), 1);
        Zr = interp1((0:23)/24, Zr_day_cm_h, t_frac, 'linear', 'extrap');
        idx = z_abs <= Zr;
        z_r = z_abs(idx);  th_r = nod.theta(idx, ts);
        if z_r(end) < Zr
            z_r  = [z_r;  Zr];                                         %#ok<AGROW>
            th_r = [th_r; interp1(z_abs, nod.theta(:, ts), Zr, 'linear', 'extrap')]; %#ok<AGROW>
        end
        W = trapz(z_r, th_r) * 10;                                    % [mm]
        t_h(end+1, 1)   = (day - 1) + nod.t(ts);                     %#ok<AGROW>
        R_h(end+1, 1)   = W - Cf.theta_wp * Zr * 10;                 %#ok<AGROW>
        TAW_h(end+1, 1) = (Cf.theta_fc - Cf.theta_wp) * Zr * 10;     %#ok<AGROW>
    end
end

%% R_pred on the same instants
t_p = reshape(((1:n_days) - 1) + ((0:23)')/24, [], 1);          % start of each hour
R_p = reshape(results.FAO56.R_mm(1:n_days, :)', [], 1);
R_p_on_h = interp1(t_p, R_p, t_h, 'linear');                     % NaN only at t = n_days
ok  = isfinite(R_p_on_h);
e   = R_p_on_h(ok) - R_h(ok);
ref = R_h(ok);
% On-grid check: every HYDRUS print time used falls on an R_pred instant
off_grid = max(abs(t_h(ok)*24 - round(t_h(ok)*24)));

st.N      = numel(e);
st.RMSE   = sqrt(mean(e.^2));
st.MAE    = mean(abs(e));
st.bias   = mean(e);
st.maxabs = max(abs(e));
st.NSE    = 1 - sum(e.^2) / sum((ref - mean(ref)).^2);
st.n_neg  = sum(e < 0);
st.min_e  = min(e);
[~, i_min] = min(e);  [~, i_max] = max(abs(e));   % the instant of Max|e|, not of max(e)
tt = t_h(ok);

%% Daily cross-check against metrics.txt (end-of-day values)
refd  = results.hydrus.coupling.R_mm(1:n_days);
predd = results.FAO56.R_daily(1:n_days);
vd    = isfinite(refd) & isfinite(predd);
ed    = predd(vd) - refd(vd);
sd.N = sum(vd);  sd.RMSE = sqrt(mean(ed.^2));  sd.MAE = mean(abs(ed));
sd.bias = mean(ed);  sd.maxabs = max(abs(ed));
sd.NSE = 1 - sum(ed.^2) / sum((refd(vd) - mean(refd(vd))).^2);
sd.n_neg = sum(ed < 0);  sd.min_e = min(ed);

%% Statistics file
fid = fopen(fullfile(out_dir, 'fidelity_stats.txt'), 'w');
fprintf(fid, 'PREDICTION MODEL AGAINST THE REFERENCE PLANT, reference run %s (%s, commit %s)\n', run_id, B.id, B.short);
fprintf(fid, 'controller %s, feedback_mode %s, %d days; generated %s by fig_fidelity.m\n\n', ...
    string(Cs.controlador.tipo), string(Cs.feedback_mode), n_days, char(datetime('now')));
fprintf(fid, 'HOURLY (HYDRUS print times; residual = R_pred - R_HYDRUS)\n');
fprintf(fid, '  N            : %d instants (largest offset from the hourly grid: %.2e h)\n', st.N, off_grid);
fprintf(fid, '  RMSE         : %.3f mm\n', st.RMSE);
fprintf(fid, '  MAE          : %.3f mm\n', st.MAE);
fprintf(fid, '  Bias         : %+.3f mm\n', st.bias);
fprintf(fid, '  Max|e|       : %.3f mm at day %.3f\n', st.maxabs, tt(i_max));
fprintf(fid, '  NSE          : %.4f\n', st.NSE);
fprintf(fid, '  e < 0        : %d of %d instants; min e = %+.4f mm at day %.3f\n', st.n_neg, st.N, st.min_e, tt(i_min));
fprintf(fid, '  e < -0.01 mm : %d instants\n\n', sum(e < -0.01));
fprintf(fid, 'DAILY (end of day, as metrics.txt)\n');
fprintf(fid, '  N %d | RMSE %.3f | MAE %.3f | Bias %+.3f | Max|e| %.3f | NSE %.4f | e<0: %d (min %+.4f)\n', ...
    sd.N, sd.RMSE, sd.MAE, sd.bias, sd.maxabs, sd.NSE, sd.n_neg, sd.min_e);
fprintf(fid, '  differences hourly - daily: RMSE %+.3f, MAE %+.3f, bias %+.3f mm\n', ...
    st.RMSE - sd.RMSE, st.MAE - sd.MAE, st.bias - sd.bias);
fclose(fid);
type(fullfile(out_dir, 'fidelity_stats.txt'));

%% Rainfall, irrigation and the controller's threshold
% The threshold R_RAW the pulse controller compared each morning with the
% plant-model reserve is not in results_complete.mat: it is archived per day in
% the control metrics of the same run (results_summary.mat, metrics.control.series.R_RAW).
% Their irrigation and end-of-day reserve are checked against results_complete.mat.
ol  = load(fullfile(run_dir, 'results_summary.mat')).summary.metrics.control.series;
P_d = results.forcing.Prec_mm(1:n_days);
I_d = results.forcing.Ie_mm(1:n_days);
R_RAW_d = ol.R_RAW(1:n_days);
dI = max(abs(ol.Ie_mm(1:n_days) - I_d));
dR = max(abs(ol.R_ref(1:n_days) - results.hydrus.coupling.R_mm(1:n_days)));
assert(dI == 0 && dR == 0, 'results_summary.mat and results_complete.mat differ (irrigation %g, reserve %g).', dI, dR);
fid = fopen(fullfile(out_dir, 'fidelity_stats.txt'), 'a');
fprintf(fid, ['\nThreshold R_RAW drawn from results_summary.mat of the reference run (series.R_RAW), checked ' ...
              'against results_complete.mat: max |diff| irrigation %g mm, end-of-day R_HYDRUS %g mm.\n'], dI, dR);
fprintf(fid, 'R_RAW %.1f-%.1f mm; irrigation %.1f mm on %d days; rainfall %.1f mm\n', ...
    min(R_RAW_d), max(R_RAW_d), sum(I_d), nnz(I_d > 0), sum(P_d));
fclose(fid);

%% Figure (light background, 190 mm wide: double column in elsarticle)
c_ref = [0 0 0];  c_pred = [0.835 0.369 0];  c_taw = [0.45 0.45 0.45];
c_rain = [0 0.447 0.698];  c_irr = [0.35 0.35 0.35];
fig = figure('Units', 'centimeters', 'Position', [2 2 19 13.5], 'Color', 'w', 'Visible', 'off');
theme(fig, 'light');                     % R2025 defaults to the dark theme
tl = tiledlayout(fig, 6, 1, 'TileSpacing', 'compact', 'Padding', 'compact');

ax0 = nexttile(tl);  hold(ax0, 'on');
bar(ax0, (1:n_days) - 0.68, P_d, 0.36, 'FaceColor', c_rain, 'EdgeColor', 'none', 'DisplayName', 'Rainfall');
bar(ax0, (1:n_days) - 0.32, I_d, 0.36, 'FaceColor', c_irr, 'EdgeColor', 'none', 'DisplayName', 'Irrigation');
ylabel(ax0, '[mm d^{-1}]');
xlim(ax0, [0 n_days]);  ylim(ax0, [0 5*ceil(1.05*max([P_d; I_d])/5)]);
set(ax0, 'XTickLabel', [], 'FontSize', 8, 'Box', 'on');  grid(ax0, 'on');
legend(ax0, 'Location', 'northwest', 'Box', 'off', 'FontSize', 7, 'NumColumns', 2);

ax1 = nexttile(tl, [3 1]);  hold(ax1, 'on');
plot(ax1, t_h, TAW_h, '--', 'Color', c_taw, 'LineWidth', 0.8, 'DisplayName', 'Field capacity (TAW)');
stairs(ax1, [0:n_days-1, n_days], [R_RAW_d; R_RAW_d(end)], ':', 'Color', c_taw, 'LineWidth', 1.1, ...
       'DisplayName', 'R_{RAW}: the controller irrigates when R_{pred} is below it');
plot(ax1, t_h, R_h, '-', 'Color', c_ref, 'LineWidth', 1.1, 'DisplayName', 'R_{HYDRUS} (reference plant)');
plot(ax1, t_p, R_p, '-', 'Color', c_pred, 'LineWidth', 0.9, 'DisplayName', 'R_{pred} (prediction model, open loop)');
ylabel(ax1, 'Root-zone reserve [mm]');
% Bottom right: from the second month on, every curve stays well above the bottom of the axes there
% (layout only; check by eye after new runs)
legend(ax1, 'Location', 'southeast', 'Box', 'off', 'FontSize', 7);
xlim(ax1, [0 n_days]);  ylim(ax1, [0 max([TAW_h; R_h; R_p])*1.05]);
set(ax1, 'XTickLabel', [], 'FontSize', 8, 'Box', 'on');  grid(ax1, 'on');

ax2 = nexttile(tl, [2 1]);  hold(ax2, 'on');
area(ax2, tt, e, 'FaceColor', c_pred, 'FaceAlpha', 0.25, 'EdgeColor', 'none', 'HandleVisibility', 'off');
plot(ax2, tt, e, '-', 'Color', c_pred, 'LineWidth', 0.8);
yline(ax2, 0, 'k-', 'LineWidth', 0.5);
ylabel(ax2, 'R_{pred} - R_{HYDRUS} [mm]');
xlabel(ax2, 'Days after sowing');
xlim(ax2, [0 n_days]);
set(ax2, 'FontSize', 8, 'Box', 'on');  grid(ax2, 'on');
linkaxes([ax0 ax1 ax2], 'x');

exportgraphics(fig, fullfile(out_dir, 'fig_fidelity.pdf'), 'ContentType', 'vector');
exportgraphics(fig, fullfile(out_dir, 'fig_fidelity.png'), 'Resolution', 300);
close(fig);
fprintf('\nfig_fidelity: done.\n');

%% Where the negative residuals fall
fid = fopen(fullfile(out_dir, 'fidelity_stats.txt'), 'a');
neg_days = unique(floor(tt(e < 0)) + 1);
fprintf(fid, '\nNegative hourly residuals fall on day(s): %s\n', mat2str(neg_days'));
fprintf(fid, 'Days 2-75 only (t >= 1): e < 0 in %d instants; min e = %+.4f mm\n', sum(e(tt >= 1) < 0), min(e(tt >= 1)));
fclose(fid);
