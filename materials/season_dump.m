%% season_dump.m -- What changes from one season to another, as archived, for the seasons of Sections 5 and 6
% Read-only on config_used/config.mat and daily_outputs/day_001/ATMOSPH.IN of the runs that
% section5_sources returns. config_dump.txt covers the reference run only; this file gives, for
% each sowing date, the quantities that cfg.config derives from the season:
%   - the crop calendar (sowing date, stage lengths, rooting depth range), Cs.crop and Cf.crop;
%   - hCritA, from the season's mean air humidity and temperature (Ch.atmosph_in.hCritA_cm and
%     hCritA_info, hydrus.hcrita_kelvin), and the value written to ATMOSPH.IN on day 1;
%   - the observer coefficients the library selects for the case (Cs.estimator).
% One run is printed per season: the reference run for 1 Apr 2022 and A5 for 1 Nov 2023. Every
% other run (the re-executions, the run without warm-up and A0-A4) is then grouped by sowing date
% and checked against it: calendar, hCritA and its means must be identical in all of them. The
% observer coefficients are not checked across runs.
%
% Writes, to results/materials_<id>/ (B.out): season_dump.txt.

out_dir = fileparts(mfilename('fullpath'));
addpath(out_dir);
if ~exist('s5_id', 'var'); s5_id = ''; end
if ~exist('humo', 'var'); humo = false; end
B = section5_sources(s5_id, humo);
out_dir = B.out;

%% Every run: the runs of Section 5 from their manifest and A0-A5 from results/section6_runs.txt
runs = unique([string(B.ref); string(B.reps(:)); string(B.spinoff); B.arms(:)], 'stable');

%% The run printed for each season: the reference run and, when it exists, A5
show = string(B.ref);
if numel(B.arms) == 6; show(end + 1) = B.arms(6); end

%% Read the season quantities of every run
n = numel(runs);
Q = struct('run', cell(n, 1), 'sow', [], 'stages', [], 'zr', [], 'hA', [], 'RH', [], 'T', [], 'N', []);
for i = 1:n
    C = load(fullfile(runs(i), 'config_used', 'config.mat'));
    [~, Q(i).run] = fileparts(runs(i));
    Q(i).sow    = string(C.Cs.crop.planting_date);
    st = C.Cf.crop.stage;
    Q(i).stages = [st.initial_days, st.development_days, st.mid_days, st.late_days];
    Q(i).zr     = [C.Cf.crop.Zr_min_m, C.Cf.crop.Zr_max_m];
    Q(i).hA     = C.Ch.atmosph_in.hCritA_cm;
    Q(i).RH     = C.Ch.atmosph_in.hCritA_info.RH_mean_pct;
    Q(i).T      = C.Ch.atmosph_in.hCritA_info.T_mean_C;
    Q(i).N      = C.Ch.atmosph_in.hCritA_info.N;
end
sow_all = [Q.sow];

fid = fopen(fullfile(out_dir, 'season_dump.txt'), 'w');
fprintf(fid, 'SEASONS OF %s (commit %s); generated %s by season_dump.m\n', B.id, B.short, char(datetime('now')));
fprintf(fid, 'source: config_used/config.mat and daily_outputs/day_001/ATMOSPH.IN of each run\n');
fprintf(fid, 'hCritA is positive, as ATMOSPH.IN takes it; the surface pressure head is bounded below by -hCritA\n');
fprintf(fid, '%d runs read (the runs of Section 5 and A0-A5)\n', n);

for s = 1:numel(show)
    C  = load(fullfile(show(s), 'config_used', 'config.mat'));
    [~, rid] = fileparts(show(s));
    q  = Q([Q.run] == rid);
    st = C.Cf.crop.stage;
    E  = C.Cs.estimator;

    % ATMOSPH.IN of day 1: column 5 of every atmospheric record
    atm = splitlines(string(fileread(fullfile(show(s), 'daily_outputs', 'day_001', 'ATMOSPH.IN'))));
    i0  = find(contains(atm, 'tAtm'), 1);
    i1  = find(startsWith(strtrim(atm), 'end'), 1);
    rec = atm(i0 + 1:i1 - 1);  rec = rec(strlength(strtrim(rec)) > 0);
    hc  = arrayfun(@(l) local_col(l, 5), rec);

    % Every run of the same season against the one printed
    g = find(sow_all == q.sow);
    same = arrayfun(@(j) isequal(Q(j).stages, q.stages) && isequal(Q(j).zr, q.zr) && ...
        Q(j).hA == q.hA && Q(j).RH == q.RH && Q(j).T == q.T && Q(j).N == q.N, g);
    if ~all(same)
        error('Season %s: run(s) %s differ from %s in calendar or hCritA.', ...
              q.sow, strjoin(string({Q(g(~same)).run}), ', '), rid);
    end

    fprintf(fid, '\n== Sown %s | run %s (%s) ==\n', q.sow, rid, ...
        local_ternary(s == 1, 'reference run of Section 5', 'A5'));
    fprintf(fid, 'checked against the %d run(s) with this sowing date: calendar, hCritA and its means identical\n', numel(g));
    fprintf(fid, 'crop: %s at %s | stages initial %d, development %d, mid %d, late %d days -> %d days\n', ...
        string(C.Cs.crop.name), string(C.Cs.crop.location), q.stages, sum(q.stages));
    fprintf(fid, 'rooting depth Zr %.2f-%.2f m\n', q.zr);
    fprintf(fid, 'hCritA (Ch.atmosph_in.hCritA_cm, mode %s): %.1f cm, from mean RH %.2f %% and mean T %.2f C over %d hours\n', ...
        string(C.Ch.atmosph_in.hCritA_mode), q.hA, q.RH, q.T, q.N);
    fprintf(fid, 'hCritA in ATMOSPH.IN of day 1, column 5 of the %d records: min %g, max %g cm\n', ...
        numel(hc), min(hc), max(hc));
    fprintf(fid, 'observer (Cs.estimator): sensor %s, model %s, library entry for the case found = %d\n', ...
        string(E.sensor_id), string(E.model), E.coeffs_del_caso);
    fprintf(fid, '  map M1: a %.5f, b %.5f\n', E.a, E.b);
    local_struct(fid, '  zr5', E.zr5);
    local_struct(fid, '  meta', E.meta);
end
fclose(fid);
type(fullfile(out_dir, 'season_dump.txt'));

function v = local_col(l, k)
x = sscanf(l, '%f');
v = x(k);
end

function local_struct(fid, name, S)
% Scalar numeric, logical and string fields of a struct, one line
fn = fieldnames(S);  parts = strings(0);
for j = 1:numel(fn)
    v = S.(fn{j});
    if (isnumeric(v) || islogical(v)) && isscalar(v)
        parts(end + 1) = sprintf('%s %.6g', fn{j}, v);                       %#ok<AGROW>
    elseif (isstring(v) || ischar(v)) && numel(string(v)) == 1
        parts(end + 1) = sprintf('%s %s', fn{j}, string(v));                 %#ok<AGROW>
    end
end
fprintf(fid, '%s: %s\n', name, strjoin(parts, ' | '));
end

function s = local_ternary(c, a, b)
if c; s = a; else; s = b; end
end
