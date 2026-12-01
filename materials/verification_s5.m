% VERIFICATION_S5  Read-only extraction of the Platform Verification figures.
%
% Reads the three archived executions of the reference run that section5_sources
% returns (the manifest of run_section5.m gives the runs and the commit) and
% writes verification_s5.txt to results/materials_<id>/ (B.out). It simulates nothing, calls no
% cfg.* function and writes nothing outside its own folder.

here   = fileparts(mfilename('fullpath'));
addpath(here);
if ~exist('s5_id', 'var'); s5_id = ''; end
if ~exist('humo', 'var'); humo = false; end
B      = section5_sources(s5_id, humo);
here = B.out;
root   = B.root;
[~, r1] = fileparts(B.ref);  [~, r2] = fileparts(B.reps{1});  [~, r3] = fileparts(B.reps{2});
runs   = string({r1, r2, r3});   % reference, re-executions
addpath(root);
global fid_log; fid_log = fopen(fullfile(here, 'readers_log.txt'), 'w');  %#ok<GVMIS>
fid = fopen(fullfile(here, 'verification_s5.txt'), 'w');
P = @(varargin) fprintf(fid, varargin{:});

P('PLATFORM VERIFICATION FIGURES - read-only extraction\n');
P('Written   : %s\n', string(datetime('now')));
P('Reference : results/%s ; re-executions: results/%s, results/%s\n', runs(1), runs(2), runs(3));
P('Runs of   : results/%s (run_section5.m), commit %s\n\n', B.id, B.short);

ref_dir = fullfile(root, 'results', runs(1));
L = load(fullfile(ref_dir, 'results_complete.mat'));
r = L.results;  Cs = L.Cs;  Ch = L.Ch;  Cf = L.Cf;
n = numel(r.FAO56.residuo_mm);

%% A. Configuration as archived
P('== A. Configuration as archived (results_complete.mat of the reference run)\n');
P('controller %s | feedback_mode %s | days %d\n', string(Cs.controlador.tipo), string(Cs.feedback_mode), n);
if isfield(Cs.controlador, 'reposicion_factor'); P('reposicion_factor %.3g\n', Cs.controlador.reposicion_factor); end
if isfield(Cs, 'spinup'); P('spinup: '); P('%s ', formattedDisplayText(Cs.spinup)); P('\n'); end
P('Cf.tau_mode %s | Cf.tau %.6g | Cf.p_mode %s\n', string(Cf.tau_mode), Cf.tau, string(Cf.p_mode));
if isfield(Cf, 'tau_fuente'); P('Cf.tau_fuente: %s\n', formattedDisplayText(Cf.tau_fuente)); end
lg = fileread(fullfile(ref_dir, 'execution.log'));
tk = regexp(lg, 'Commit del simulador: (\w+)', 'tokens', 'once');
P('Simulator commit in execution.log: %s\n\n', tk{1});

%% B. Plant-model balance residual
P('== B. FAO-56 plant-model balance residual, results.FAO56.residuo_mm [mm, absolute value]\n');
for i = 1:numel(runs)
    if i == 1; ri = r; else; Li = load(fullfile(root, 'results', runs(i), 'results_complete.mat'), 'results'); ri = Li.results; end
    x = ri.FAO56.residuo_mm;
    [mx, kmx] = max(x);
    P('%s: N finite %d of %d | max %.3e (day %d) | median %.3e | seasonal sum %.3e | days > 0.01 mm: %d\n', ...
        runs(i), nnz(isfinite(x)), numel(x), mx, kmx, median(x, 'omitnan'), sum(x, 'omitnan'), nnz(x > 0.01));
end
P('\n');

%% C. Mean daily evapotranspiration, every available measure
P('== C. Mean daily evapotranspiration over the %d days [mm/day]\n', n);
ETc_fao = sum(r.FAO56.ETc_h, 2);   % [days x 24] -> daily sums (row per day)
ETc_pot = r.forcing.T_pot_mm + r.forcing.E_pot_mm;
P('Days on which plant-model actual ETc exceeds potential ETc: %d\n', nnz(ETc_fao > ETc_pot + 1e-9));
P('ET0 (forcing.ET0_mm)                              : mean %.3f | range %.3f to %.3f\n', mean(r.forcing.ET0_mm), min(r.forcing.ET0_mm), max(r.forcing.ET0_mm));
P('Potential ETc (forcing.T_pot_mm + E_pot_mm)       : mean %.3f | range %.3f to %.3f\n', mean(r.forcing.T_pot_mm + r.forcing.E_pot_mm), min(r.forcing.T_pot_mm + r.forcing.E_pot_mm), max(r.forcing.T_pot_mm + r.forcing.E_pot_mm));
P('Plant-model actual ETc (FAO56.ETc_h, daily sums)  : mean %.3f | range %.3f to %.3f | season %.2f mm\n', mean(ETc_fao), min(ETc_fao), max(ETc_fao), sum(ETc_fao));
P('  size of FAO56.ETc_h: %s\n', mat2str(size(r.FAO56.ETc_h)));
mt  = fileread(fullfile(ref_dir, 'metrics.txt'));
Ta  = str2double(regexp(mt, 'Actual transpiration\s*:\s*([\d.]+)', 'tokens', 'once'));
Ea  = str2double(regexp(mt, 'Actual soil evaporation\s*:\s*([\d.]+)', 'tokens', 'once'));
P('Reference-plant actual T + E (metrics.txt)         : (%.2f + %.2f) / %d = %.3f\n', Ta, Ea, n, (Ta + Ea) / n);
P('results.hydrus.ET fields: %s\n\n', strjoin(string(fieldnames(r.hydrus.ET))', ', '));

%% D. HYDRUS water-balance closure
P('== D. HYDRUS-1D water-balance closure, from results.hydrus.balance (Balance.out)\n');
T_end = nan(n,1); R_end = nan(n,1); R_max = nan(n,1); T_at_Rmax = nan(n,1);
for k = 1:n
    b = r.hydrus.balance{k};
    T_end(k) = b.WatBalT_end * 10;  R_end(k) = b.WatBalR_end;
    [R_max(k), j] = max(b.WatBalR);  T_at_Rmax(k) = b.WatBalT(j) * 10;
end
inp = sum(r.forcing.Ie_mm) + sum(r.forcing.Prec_mm);
P('Input: irrigation %.2f + rainfall %.2f = %.2f mm | irrigation events (days with Ie > 0): %d\n', sum(r.forcing.Ie_mm), sum(r.forcing.Prec_mm), inp, nnz(r.forcing.Ie_mm > 0));
P('End-of-day WatBalT: sum of |.| %.4f mm (%.4f %% of input) | signed sum %+.4f mm | max |.| %.4f mm (day %d)\n', ...
    sum(abs(T_end)), 100*sum(abs(T_end))/inp, sum(T_end), max(abs(T_end)), find(abs(T_end) == max(abs(T_end)), 1));
[w, kw] = max(R_end);
P('End-of-day WatBalR: worst day %d with %.3f %% and |WatBalT| %.4f mm | days above 1 %%: %d | median %.3f %%\n', kw, w, abs(T_end(kw)), nnz(R_end > 1), median(R_end));
[w2, kw2] = max(R_max);
P('Any print time    : worst day %d with %.3f %% and |WatBalT| %.4f mm at that time | days with any print time above 1 %%: %d\n', kw2, w2, abs(T_at_Rmax(kw2)), nnz(R_max > 1));
P('Five worst days by end-of-day WatBalR [day, %%, |WatBalT| mm]:\n');
[~, o] = sort(R_end, 'descend');
for k = o(1:min(5, end))'; P('   %3d  %.3f  %.4f\n', k, R_end(k), abs(T_end(k))); end
P('\n');

%% E. Dry-end check, F. state carry-over, and nodal records: from the raw files
% hydrus.prepare_next_day warns when the lowest head of the profile that closes the day lies below
% -hCritA by more than a relative 1e-4 (the precision with which Nod_Inf.out prints heads), with the
% message "carga por debajo de -hCritA"; hCritA is Ch.atmosph_in.hCritA_cm (sim.run_plant).
P('== E. Dry-end check of hydrus.prepare_next_day: min h of the final profile < -hCritA*(1+1e-4)\n');
% hCritA is the fifth column of every atmospheric record of ATMOSPH.IN.
hc = [];
for k = 1:n
    atm = fileread(fullfile(ref_dir, 'daily_outputs', sprintf('day_%03d', k), 'ATMOSPH.IN'));
    blk = regexp(atm, 'tAtm[^\n]*hCritA[^\n]*\n(.*?)\n\s*end', 'tokens', 'once', 'ignorecase');
    M = sscanf(blk{1}, '%f', [12, Inf])';
    hc = [hc; M(:, 5)]; %#ok<AGROW>
end
hCritA = Ch.atmosph_in.hCritA_cm;
P('hCritA of the run (Ch.atmosph_in.hCritA_cm): %.1f cm | column 5 of the %d atmospheric records of the %d ATMOSPH.IN files: min %g, max %g cm\n', ...
    hCritA, numel(hc), n, min(hc), max(hc));
P('(written positive; the limiting head at the surface is its negative)\n');
lim = -abs(hCritA) * (1 + 1e-4);

Nt = nan(n,1); t_end = nan(n,1); hmin = nan(n,1); imin = nan(n,1); h1 = nan(n,1); h2 = nan(n,1); z2 = nan(n,1);
nrows = nan(n,1); h0_1 = nan(n,1); n_below = nan(n,1); any_hit = false(n,1); dcarry = nan(n,1); dcarry_rel = nan(n,1); h_fin_prev = [];
for k = 1:n
    dd  = fullfile(ref_dir, 'daily_outputs', sprintf('day_%03d', k));
    nod = hydrus.read_Nod_Inf(fullfile(dd, 'Nod_Inf.out'));
    Nt(k) = numel(nod.t);  t_end(k) = nod.t(end);
    hf = nod.head(:, end);
    [hmin(k), imin(k)] = min(hf);  h1(k) = hf(1);  h2(k) = hf(2);  z2(k) = nod.z(2);
    n_below(k) = nnz(hf < lim);
    any_hit(k) = any(nod.head(1, :) <= -abs(hCritA) + 0.5);
    % initial head of this day as HYDRUS read it: column h of PROFILE.DAT
    txt = fileread(fullfile(dd, 'PROFILE.DAT'));
    % node rows only: x and h are written in exponent notation, which excludes the observation-node line
    rows = regexp(txt, '^\s*\d+\s+[-+]?\d\.\d+e[-+]\d+\s+([-+]?\d\.\d+e[-+]\d+)\s+\d+\s+\d+\s+', 'tokens', 'lineanchors');
    h0 = cellfun(@(c) str2double(c{1}), rows)';
    nrows(k) = numel(h0); %#ok<SAGROW>
    h0_1(k) = h0(1); %#ok<SAGROW>  % surface head HYDRUS starts the day from
    if k > 1 && numel(h0) == numel(h_fin_prev)
        dcarry(k) = max(abs(h0 - h_fin_prev));
        dcarry_rel(k) = max(abs(h0 - h_fin_prev) ./ max(abs(h_fin_prev), 1));
    end
    h_fin_prev = hf;
end
al = find(hmin < lim);
[hlow, klow] = min(hmin);
P('Days with the warning condition: %d of %d -> days %s\n', numel(al), n, mat2str(al'));
for k = al'; P('   day %3d: min h %.1f cm at node %d; nodes below the limit: %d\n', k, hmin(k), imin(k), n_below(k)); end
P('Lowest head of any final profile: %.1f cm (day %d, node %d); the limit is %.1f cm\n', hlow, klow, imin(klow), lim);
P('Days whose final profile has its minimum away from the surface node: %d\n', nnz(imin ~= 1));
cl = find(h1 <= -abs(hCritA) + 0.5);
P('Days whose surface node closes the day at -hCritA (within 0.5 cm): %d -> days %s\n', numel(cl), mat2str(cl'));
if ~isempty(cl); P('   on those days h(node 2), at z = %.1f cm, ranges %.1f to %.1f cm\n', z2(1), min(h2(cl)), max(h2(cl))); end
P('Days with the surface node at -hCritA at some hourly record: %d -> days %s\n', nnz(any_hit), mat2str(find(any_hit)'));
% The warning goes to the console of the run, which run_section5.m keeps in log_section5.txt. Every
% log_*.txt of its folder is searched, and the execution.log of the three executions as well.
msg = 'carga por debajo de -hCritA';
lg_b = dir(fullfile(B.dir, 'log_*.txt'));
n_msg_b = 0;
for j = 1:numel(lg_b); n_msg_b = n_msg_b + numel(strfind(fileread(fullfile(lg_b(j).folder, lg_b(j).name)), msg)); end
n_msg_r = 0;
for i = 1:numel(runs); n_msg_r = n_msg_r + numel(strfind(fileread(fullfile(root, 'results', runs(i), 'execution.log')), msg)); end
% MATLAB -batch writes a warning to the console as "[", a backspace and "Warning: ...": count "Warning:".
n_warn_b = 0;
for j = 1:numel(lg_b); n_warn_b = n_warn_b + numel(strfind(fileread(fullfile(lg_b(j).folder, lg_b(j).name)), 'Warning:')); end
P('Warning "%s" in the %d log_*.txt of run_section5.m: %d | in execution.log of the three executions: %d\n', msg, numel(lg_b), n_msg_b, n_msg_r);
P('(those logs do record MATLAB warnings: %d "Warning:" in them)\n\n', n_warn_b);

P('== F. State carry-over and temporal alignment (raw Nod_Inf.out and PROFILE.DAT of the reference run)\n');
P('Nodal records per day: min %d, max %d | final time: min %.4f, max %.4f day\n', min(Nt), max(Nt), min(t_end), max(t_end));
% Solver time steps: one row of Run_Inf.out per step, whose last column (Convergency) is T or F.
n_run = 0; n_st = nan(n,1); n_T = 0; n_F = 0;
for k = 1:n
    cv = hydrus.read_convergence(fullfile(ref_dir, 'daily_outputs', sprintf('day_%03d', k), 'Run_Inf.out'));
    if isnan(cv.n_steps); continue; end
    n_run = n_run + 1;
    n_st(k) = cv.n_steps;  n_T = n_T + cv.n_converged;  n_F = n_F + cv.n_not_converged;
end
P('Run_Inf.out files: %d of %d days | solver time steps %d: converged (T) %d, not converged (F) %d | steps per day: min %d, max %d\n', ...
    n_run, n, sum(n_st, 'omitnan'), n_T, n_F, min(n_st), max(n_st));
P('h(z) closing day k against column h of PROFILE.DAT of day k+1, k = 1..%d:\n', n-1);
P('   PROFILE.DAT rows parsed per day: min %d, max %d (mesh: %d nodes)\n', min(nrows), max(nrows), numel(h_fin_prev));
P('   compared boundaries %d | max |difference| %.3e cm | max relative difference %.3e\n', nnz(isfinite(dcarry)), max(dcarry), max(dcarry_rel));
P('   (Nod_Inf.out prints h with 3 decimals, PROFILE.DAT with 7 significant digits)\n');
P('   boundaries with |difference| > 0.01 cm: %d\n\n', nnz(dcarry > 0.01));

%% G. Timing, from archived time stamps
P('== G. Timing of the three executions, from the modification times of archived files [s]\n');
P('start = run identifier; day k = Balance.out of day_k; end = latest file of the run folder (top level and plots/)\n');
P('%-17s %8s %10s %12s %10s %12s %14s\n', 'run', 'total', 'to day 1', 'days 2-75', 'per day', 'after day 75', 'HYDRUS s/day');
for i = 1:numel(runs)
    rd = fullfile(root, 'results', runs(i));
    t0 = datetime(runs(i), 'InputFormat', 'yyyyMMdd_HHmmss');
    tk = NaT(n,1); cs = nan(n,1);
    for k = 1:n
        f = fullfile(rd, 'daily_outputs', sprintf('day_%03d', k), 'Balance.out');
        d = dir(f);  tk(k) = datetime(d.datenum, 'ConvertFrom', 'datenum');
        c = regexp(fileread(f), 'Calculation time \[sec\]\s+([\d.eE+-]+)', 'tokens', 'once');  cs(k) = str2double(c{1});
    end
    % reproducibility_check.txt is written by run_section5.m after the re-executions, not by the run
    d1 = dir(rd);  d1 = d1(~[d1.isdir] & ~strcmp({d1.name}, 'reproducibility_check.txt'));
    d2 = dir(fullfile(rd, 'plots'));  d2 = d2(~[d2.isdir]);
    dall = [d1; d2];  [~, jl] = max([dall.datenum]);
    te = datetime(dall(jl).datenum, 'ConvertFrom', 'datenum');
    P('   last file written by the run: %s\n', dall(jl).name);
    P('%-17s %8.0f %10.0f %12.0f %10.2f %12.0f %14.3f\n', runs(i), seconds(te - t0), seconds(tk(1) - t0), ...
        seconds(tk(n) - tk(1)), seconds(tk(n) - tk(1)) / (n - 1), seconds(te - tk(n)), mean(cs));
    P('   start %s | day 1 %s | day %d %s | end %s | HYDRUS calculation time, season sum %.1f s\n', ...
        string(t0, 'HH:mm:ss'), string(tk(1), 'HH:mm:ss'), n, string(tk(n), 'HH:mm:ss'), string(te, 'HH:mm:ss'), sum(cs));
    if any(diff(tk) < 0); P('   WARNING: day time stamps are not monotonic\n'); end
end
P('File time stamps resolve to about one second; the run identifier, to one second.\n');
d = dir(fullfile(ref_dir, '*.mat'));
for j = 1:numel(d); P('   %s: %d bytes (%.1f MB, 10^6)\n', d(j).name, d(j).bytes, d(j).bytes / 1e6); end
rc = fileread(fullfile(B.dir, 'reproducibility_check.txt'));
nc = str2double(string(regexp(rc, 'campos numericos comparados\s*:\s*(\d+)', 'tokens')));
ni = str2double(string(regexp(rc, 'identicos bit a bit\s*:\s*(\d+)', 'tokens')));
hy = regexp(rc, 'HYDRUS inputs: (\d+) of (\d+) identical', 'tokens');
hy = str2double(string(vertcat(hy{:})));
P('\n== H. Reproducibility, from results/%s/reproducibility_check.txt\n', B.id);
for i = 1:numel(nc)
    P('   re-execution %d: %d of %d numeric fields identical bit for bit; HYDRUS inputs %d of %d identical byte for byte\n', ...
        i, ni(i), nc(i), hy(i, 1), hy(i, 2));
end

fclose(fid);  fclose(fid_log);
type(fullfile(here, 'verification_s5.txt'))
