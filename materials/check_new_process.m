%% check_new_process.m -- The reference run of Section 5 against A0, made in another MATLAB process
% Read-only. run_section5.m makes the reference run and its two re-executions in ONE MATLAB
% process; run_arm.m makes A0 in a process of its own, with the configuration of the reference
% run. This script checks that the two configurations are the same and compares the two runs:
%   1) config_used/config.mat: every field of Cs, Ch and Cf, strings included;
%   2) results_complete.mat: compare_runs, every numeric field at zero tolerance;
%   3) the HYDRUS-1D input files of every day (SELECTOR.IN, ATMOSPH.IN, PROFILE.DAT,
%      ROOTDIST.IN, METEO.IN and HYDRUS1D.DAT), byte for byte;
%   4) metrics.txt, line by line (the first line names the run, so it differs).
% Stops when the configurations differ: then the comparison would say nothing.
%
% Writes, to results/materials_<id>/ (B.out): new_process_check.txt.

here = fileparts(mfilename('fullpath'));
addpath(here);
if ~exist('s5_id', 'var'); s5_id = ''; end
B = section5_sources(s5_id);
addpath(B.root);
assert(numel(B.arms) == 6, 'check_new_process:arms', 'No runs of A0-A5 in results/section6_runs.txt.');
ref = char(B.ref);  a0 = char(B.arms(1));

ca = load(fullfile(ref, 'config_used', 'config.mat'));
cb = load(fullfile(a0, 'config_used', 'config.mat'));
dif = {};
for s = {'Cs', 'Ch', 'Cf'}
    dif = [dif, local_diff(ca.(s{1}), cb.(s{1}), s{1})]; %#ok<AGROW>
end

fid = fopen(fullfile(B.out, 'new_process_check.txt'), 'w');
P = @(varargin) local_both(fid, varargin{:});
P('REFERENCE RUN OF SECTION 5 AGAINST A0, TWO MATLAB PROCESSES; generated %s by check_new_process.m\n', ...
  char(datetime('now')));
P('Run A: %s (reference run of %s, run_section5.m)\n', ref, B.id);
P('Run B: %s (A0, run_arm.m)\n', a0);
P('Commits: A %s (dirty %d) | B %s (dirty %d)\n\n', ca.git.commit, ca.git.sucio, cb.git.commit, cb.git.sucio);

P('== 1. Configuration (Cs, Ch, Cf), every field, strings included\n');
P('fields that differ or exist on one side only: %d\n', numel(dif));
for i = 1:numel(dif); P('   %s\n', dif{i}); end
if ~isempty(dif)
    fclose(fid);
    error('check_new_process:config', 'The two runs do not share a configuration: nothing compared.');
end

P('\n== 2. results_complete.mat, compare_runs (numeric fields, zero tolerance)\n');
txt = evalc('e = compare_runs(ref, a0);');
P('numeric fields compared %d | identical %d | different %d\n', e.n, e.iguales, e.distintos);
if e.distintos > 0; P('%s\n', txt); end

P('\n== 3. HYDRUS-1D input files of every day, byte for byte\n');
nombres = {'SELECTOR.IN', 'ATMOSPH.IN', 'PROFILE.DAT', 'ROOTDIST.IN', 'METEO.IN', 'HYDRUS1D.DAT'};
da = dir(fullfile(ref, 'daily_outputs', 'day_*'));  da = da([da.isdir]);
db = dir(fullfile(a0, 'daily_outputs', 'day_*'));   db = db([db.isdir]);
P('days archived: A %d, B %d, same day folders: %d\n', numel(da), numel(db), isequal({da.name}, {db.name}));
n = 0;  ig = 0;  fal = 0;
for i = 1:numel(da)
    for j = 1:numel(nombres)
        f1 = fullfile(ref, 'daily_outputs', da(i).name, nombres{j});
        f2 = fullfile(a0, 'daily_outputs', da(i).name, nombres{j});
        n = n + 1;
        if isfile(f1) && isfile(f2)
            ig = ig + isequal(local_bytes(f1), local_bytes(f2));
        else
            fal = fal + 1;
        end
    end
end
P('files compared %d | identical %d | different %d | missing on one side %d\n', n, ig, n - ig - fal, fal);

P('\n== 4. metrics.txt, line by line\n');
la = splitlines(fileread(fullfile(ref, 'metrics.txt')));
lb = splitlines(fileread(fullfile(a0, 'metrics.txt')));
k = 0;
for i = 1:min(numel(la), numel(lb))
    if ~strcmp(la{i}, lb{i})
        k = k + 1;
        P('   line %d\n     A: %s\n     B: %s\n', i, la{i}, lb{i});
    end
end
P('lines: A %d, B %d | lines that differ: %d\n', numel(la), numel(lb), k + abs(numel(la) - numel(lb)));
fclose(fid);


%% ================== local functions ==================

function d = local_diff(a, b, ruta)
%LOCAL_DIFF Paths of the fields that differ, or exist on one side only.
d = {};
if isstruct(a) && isstruct(b) && isequal(size(a), size(b))
    fa = fieldnames(a);  fb = fieldnames(b);
    sa = setdiff(fa, fb);  sb = setdiff(fb, fa);
    for k = 1:numel(sa); d{end+1} = [ruta '.' sa{k} '  (only in A)']; end %#ok<AGROW>
    for k = 1:numel(sb); d{end+1} = [ruta '.' sb{k} '  (only in B)']; end %#ok<AGROW>
    c = intersect(fa, fb);
    for j = 1:numel(a)
        for i = 1:numel(c)
            r = ruta;  if numel(a) > 1; r = sprintf('%s(%d)', ruta, j); end
            d = [d, local_diff(a(j).(c{i}), b(j).(c{i}), [r '.' c{i}])]; %#ok<AGROW>
        end
    end
elseif ~isequaln(a, b)
    d{end+1} = [ruta '  (value differs)'];
end
end

function b = local_bytes(ruta)
fid = fopen(ruta, 'r');  b = fread(fid, Inf, '*uint8');  fclose(fid);
end

function local_both(fid, varargin)
fprintf(varargin{:});
fprintf(fid, varargin{:});
end
