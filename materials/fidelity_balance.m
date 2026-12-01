%% fidelity_balance.m -- Seasonal terms of the root-zone balance in each account, reference run (read-only)
% Part (b) of the fidelity table of the paper. Reads results_complete.mat of the reference run of
% the reference run that section5_sources returns and writes fidelity_balance.txt to
% results/materials_<id>/ (B.out):
%   - transpiration and soil evaporation: plant model, sums of results.FAO56.T_actual_h and
%     E_actual_h; reference plant, sums of results.hydrus.ET.T_act_h and E_act_h, checked against
%     the totals of the run's metrics.txt;
%   - drainage through the root-zone base: plant model, sum of results.FAO56.DP_h, which is gross;
%     reference plant, sum of results.hydrus.coupling.DP_rz_mm, the NET flux through the moving base
%     of the root zone (+hydrus/calc_rootzone_drainage.m: 25 hourly profiles per day, no term for the
%     advance of the boundary), with the days on which it is upward and their sum;
%   - the residual R_pred - R_HYDRUS at the close of the last day and its largest absolute value over
%     the closes of day (results.FAO56.R_daily and results.hydrus.coupling.R_mm, as in metrics.txt);
%   - rainfall and irrigation of the forcing.
% The file gives the terms; it does not say which share of the residual each term explains.

here = fileparts(mfilename('fullpath'));
addpath(here);
if ~exist('s5_id', 'var'); s5_id = ''; end
if ~exist('humo', 'var'); humo = false; end
B = section5_sources(s5_id, humo);
out_dir = B.out;
addpath(B.root);
[~, run_id] = fileparts(B.ref);
S = load(fullfile(B.ref, 'results_complete.mat'), 'results');
r = S.results;
n = r.meta.n_days;

Tf  = sum(r.FAO56.T_actual_h(1:n, :), 'all');
Ef  = sum(r.FAO56.E_actual_h(1:n, :), 'all');
DPf = sum(r.FAO56.DP_h(1:n, :), 'all');
n_neg_f = nnz(r.FAO56.DP_h(1:n, :) < 0);
Th  = sum(r.hydrus.ET.T_act_h(1:n, :), 'all', 'omitnan');
Eh  = sum(r.hydrus.ET.E_act_h(1:n, :), 'all', 'omitnan');
dph = r.hydrus.coupling.DP_rz_mm(1:n);  dph = dph(:);
DPh = sum(dph, 'omitnan');
up  = dph < 0;
P   = sum(r.forcing.Prec_mm(1:n));
I   = sum(r.forcing.Ie_mm(1:n));
e   = r.FAO56.R_daily(1:n) - r.hydrus.coupling.R_mm(1:n);  e = e(:);
[emax, kmax] = max(abs(e));

% The reference-plant totals are those of metrics.txt
mt = fileread(fullfile(B.ref, 'metrics.txt'));
Ta = str2double(regexp(mt, 'Actual transpiration\s*:\s*([\d.]+)', 'tokens', 'once'));
Ea = str2double(regexp(mt, 'Actual soil evaporation\s*:\s*([\d.]+)', 'tokens', 'once'));
assert(abs(Ta - Th) < 0.01 && abs(Ea - Eh) < 0.01, ...
    'fidelity_balance: T or E of the reference plant differ from metrics.txt (%.2f/%.2f, %.2f/%.2f).', Th, Ta, Eh, Ea);

fid = fopen(fullfile(out_dir, 'fidelity_balance.txt'), 'w');
fprintf(fid, ['SEASONAL TERMS OF THE ROOT-ZONE BALANCE IN EACH ACCOUNT, reference run %s ' ...
    '(%s, commit %s); generated %s by fidelity_balance.m\n'], run_id, B.id, B.short, char(datetime('now')));
fprintf(fid, 'forcing over the %d days: rainfall %.2f mm, irrigation %.2f mm\n\n', n, P, I);
fprintf(fid, '%-38s %12s %16s %12s\n', 'term [mm]', 'plant model', 'reference plant', 'difference');
fprintf(fid, '%-38s %12.2f %16.2f %+12.2f\n', 'Transpiration', Tf, Th, Tf - Th);
fprintf(fid, '%-38s %12.2f %16.2f %+12.2f\n', 'Soil evaporation', Ef, Eh, Ef - Eh);
fprintf(fid, '%-38s %12.2f %16.2f %+12.2f\n', 'Drainage through the root-zone base', DPf, DPh, DPf - DPh);
fprintf(fid, '\nplant-model drainage: gross, sum of FAO56.DP_h (hours with a negative value: %d)\n', n_neg_f);
fprintf(fid, ['reference-plant drainage: net flux through the moving base of the root zone (DP_rz_mm); ' ...
    'upward on %d of %d days, %.2f mm in all; downward on %d days, %.2f mm\n'], ...
    nnz(up), n, sum(dph(up)), nnz(dph > 0), sum(dph(dph > 0)));
fprintf(fid, 'residual R_pred - R_HYDRUS at the close of day %d: %+.2f mm\n', n, e(n));
fprintf(fid, 'largest |residual| at a close of day: %.2f mm (day %d)\n', emax, kmax);
fprintf(fid, 'reference-plant T and E equal the totals of metrics.txt (%.2f, %.2f mm) within 0.01 mm\n', Ta, Ea);
fclose(fid);
type(fullfile(out_dir, 'fidelity_balance.txt'));
