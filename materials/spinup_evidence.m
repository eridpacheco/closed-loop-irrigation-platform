%% SPINUP_EVIDENCE  Day 1 with and without the HYDRUS spin-up. No simulation.
%
%  Writes spinup_evidence.txt from two archived runs of the same case (lettuce,
%  sevilla_bioalverde, sown 01-04-2022, pulse at refill 1.0, open loop, real
%  weather):
%    - the reference run of Section 5 (spin-up on), from section5_sources;
%    - the same case with the spin-up off, run by run_section5.m and
%      read from the manifest (B.spinoff).
%
%  Question (manuscript, Platform Architecture, iteration workflow): does a
%  uniform initial profile leave day 1 with almost no actual evaporation? For
%  each run and days 1 to 5: potential and actual evaporation and
%  transpiration of the day (potential as written to ATMOSPH.IN, actual as
%  read back from T_Level.out), irrigation and rain; for day 1, the initial
%  profile and the surface pressure head at every hourly print time of
%  Nod_Inf.out, against -hCritA (hCritA positive, as written to ATMOSPH.IN); and the season totals
%  of metrics.txt. The surface head after each spin-up day of the reference
%  run comes from its execution.log, the only place it is recorded: the
%  spin-up days are not archived.

here = fileparts(mfilename('fullpath'));
addpath(here);
if ~exist('s5_id', 'var'); s5_id = ''; end
if ~exist('humo', 'var'); humo = false; end
B = section5_sources(s5_id, humo);
here = B.out;
addpath(B.root);
runs = struct('label', {'spin-up on (reference run of Section 5)', ...
                        'spin-up off (run_section5.m)'}, ...
              'dir',   {B.ref, B.spinoff});
nd = 5;

out = fullfile(here, 'spinup_evidence.txt');
fid = fopen(out, 'w');
cerrar = onCleanup(@() fclose(fid));
pr = @(varargin) local_print(fid, varargin{:});

pr('SPIN-UP EVIDENCE  (%s, commit %s)\n', B.id, B.short);
pr('Case: lettuce, sevilla_bioalverde, sown 01-04-2022, pulse at refill 1.0, open loop, real weather.\n');
pr('Columns in mm: E_pot, T_pot as written to ATMOSPH.IN; E_act, T_act from T_Level.out; Ie irrigation; P rain.\n');

for r = 1:2
    d = runs(r).dir;
    assert(isfolder(d), 'spinup_evidence:run', 'Run folder not found: %s', d);
    R = load(fullfile(d, 'results_complete.mat'), 'results');  res = R.results;
    C = load(fullfile(d, 'config_used', 'config.mat'));
    S = load(fullfile(d, 'results_summary.mat'));  m = S.summary.metrics;

    pr('\n== %s ==\n', runs(r).label);
    pr('run_id %s | commit %s%s | Cs.spinup.enabled = %d | Ch.initial.theta_hydrus = %.4f\n', ...
       string(res.meta.run_id), C.git.corto, ...
       local_ternary(C.git.sucio, ' (tree with uncommitted changes)', ''), ...
       C.Cs.spinup.enabled, C.Ch.initial.theta_hydrus);

    day1 = fullfile(d, 'daily_outputs', 'day_001');
    hcrit = local_hcrita(fullfile(day1, 'ATMOSPH.IN'));
    nod = hydrus.read_Nod_Inf(fullfile(day1, 'Nod_Inf.out'));
    [~, itop] = max(nod.z);                 % surface node: the highest elevation
    h0 = nod.head(:, 1);
    pr('Day-1 initial profile (Nod_Inf.out, t = 0): h from %.1f to %.1f cm over %d nodes%s\n', ...
       min(h0), max(h0), numel(h0), local_ternary(max(h0) - min(h0) < 1e-6, ', uniform', ''));
    pr('hCritA in ATMOSPH.IN: %g cm (the surface head is bounded below by -hCritA)\n', hcrit);

    pr('%4s %9s %9s %8s %9s %9s %8s %7s %7s\n', 'day', 'E_pot', 'E_act', 'Ea/Ep', 'T_pot', 'T_act', 'Ta/Tp', 'Ie', 'P');
    for k = 1:min(nd, numel(res.forcing.E_pot_mm))
        Ep = res.forcing.E_pot_mm(k);  Ea = sum(res.hydrus.ET.E_act_h(k, :), 'omitnan');
        Tp = res.forcing.T_pot_mm(k);  Ta = sum(res.hydrus.ET.T_act_h(k, :), 'omitnan');
        pr('%4d %9.3f %9.3f %8.3f %9.3f %9.3f %8.3f %7.2f %7.2f\n', ...
           k, Ep, Ea, Ea / Ep, Tp, Ta, Ta / Tp, res.forcing.Ie_mm(k), res.forcing.Prec_mm(k));
    end

    hh = round(nod.t(:) * 24);
    hs = nod.head(itop, :)';
    pr('Day 1, surface-node pressure head at the print times, hour:cm\n  %s\n', ...
       strjoin(compose('%d:%.0f', [hh, hs]), ' '));
    first = find(hs <= -hcrit + 1e-6, 1);
    if isempty(first)
        pr('  the surface node never reaches -hCritA on day 1\n');
    else
        pr('  the surface node reaches -hCritA at hour %d\n', hh(first));
    end
    pr('Day 1, hourly actual evaporation [mm/h]:\n  %s\n', ...
       strjoin(compose('%.3f', res.hydrus.ET.E_act_h(1, :)'), ' '));
    pr('Day 1, hourly potential evaporation [mm/h]:\n  %s\n', ...
       strjoin(compose('%.3f', res.forcing.E_pot_hourly(1, :)'), ' '));
    pr(['Season (metrics.txt): irrigation %.2f mm in %d events | T_act %.2f of %.2f mm, ' ...
        'deficit %.4f | E_act %.2f mm | prediction RMSE %.3f mm\n'], ...
       m.water.riego_mm, m.water.eventos_riego, m.crop.T_act_mm, m.crop.T_pot_mm, ...
       m.crop.deficit_T, m.crop.E_act_mm, m.fidelity.RMSE_mm);
end

% Spin-up days of the reference run, from its log
L = fileread(fullfile(runs(1).dir, 'execution.log'));
tok = regexp(L, 'h_sup = ([-\d\.]+) cm', 'tokens');
pr('\nReference run, surface head after each spin-up day (execution.log): %s cm\n', ...
   strjoin(cellfun(@(t) t{1}, tok, 'UniformOutput', false), ', '));
pr('\nWritten by spinup_evidence.m on %s\n', datestr(now, 'yyyy-mm-dd HH:MM'));
fprintf('spinup_evidence: %s\n', out);


%% ================== funciones locales ==================

function local_print(fid, varargin)
fprintf(fid, varargin{:});
fprintf(1, varargin{:});
end

function s = local_ternary(c, a, b)
if c; s = a; else; s = b; end
end

function hc = local_hcrita(f)
%LOCAL_HCRITA hCritA of the first record of ATMOSPH.IN (fifth column), positive as written.
L = splitlines(string(fileread(f)));
i = find(contains(L, 'tAtm'), 1);
v = sscanf(L(i + 1), '%f');
hc = v(5);
end
