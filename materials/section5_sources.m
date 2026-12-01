function B = section5_sources(s5_id, permitir_humo)
%SECTION5_SOURCES  Where the runs of Sections 5 and 6 are, read from their records.
%
%   B = section5_sources()             the most recent results/section5_<id>/ (smoke excluded)
%   B = section5_sources(s5_id)        a given one, e.g. "section5_20261128_090000"
%   B = section5_sources(s5_id, true)  a smoke folder too, to check that the scripts run;
%                                      nothing it gives is reportable (B.smoke is true)
%
%   Every script of this folder takes its inputs from here, so no run identifier, folder or
%   commit is typed by hand. The runs of Section 5 come from the manifest that run_section5.m
%   writes; the runs of Section 6, from results/section6_runs.txt, which run_arm.m appends to
%   (the last line of each arm).
%
%   B.root (the repository), B.dir, B.id, B.commit (full), B.short (7 characters), B.smoke,
%   B.out (where the scripts write: results/materials_<id>/), B.ref (reference run folder),
%   B.reps (its two re-executions), B.spinoff (the reference run without warm-up),
%   B.estimator_season (season the observer coefficients were fitted on), B.arms (6x1 string,
%   the run folders of A0..A5; empty when results/section6_runs.txt does not exist or the
%   folder is a smoke one) and
%   B.arm_ids (their run identifiers).

if nargin < 2; permitir_humo = false; end
B.root = fileparts(fileparts(mfilename('fullpath')));
res = fullfile(B.root, 'results');
if nargin < 1 || isempty(s5_id)
    % Only section5_<yyyymmdd_HHMMSS>: a smoke folder or another name must not pass for it.
    d = dir(fullfile(res, 'section5_2*'));
    d = d([d.isdir] & ~cellfun(@isempty, regexp({d.name}, '^section5_\d{8}_\d{6}$', 'once')));
    assert(~isempty(d), 'section5_sources:none', 'No section5_<id> folder in %s.', res);
    [~, o] = sort({d.name});
    s5_id = d(o(end)).name;
end
B.id  = char(s5_id);
B.dir = fullfile(res, B.id);
m = load(fullfile(B.dir, 'manifest.mat')).manifest;
B.smoke = logical(m.smoke);
assert(~B.smoke || permitir_humo, 'section5_sources:smoke', ...
    '%s is a smoke folder: nothing in it is reportable.', B.id);
B.commit = char(m.commit);  B.short = B.commit(1:min(7, end));
B.out = fullfile(res, ['materials_' B.id]);
if ~isfolder(B.out); mkdir(B.out); end

B.ref     = char(local_dir(res, m.ref));
B.reps    = cellstr(arrayfun(@(x) local_dir(res, x), string(m.reps(:))));
B.spinoff = char(local_dir(res, m.spinoff));
B.estimator_season = string(m.estimator_season);

B.arms = strings(0, 1);  B.arm_ids = strings(0, 1);
f6 = fullfile(res, 'section6_runs.txt');
% A smoke folder runs on synthetic weather: the real runs of A0-A5 are not mixed with it.
if isfile(f6) && ~B.smoke
    L = splitlines(strtrim(fileread(f6)));
    B.arm_ids = strings(6, 1);
    for a = 0:5
        linea = L(startsWith(L, sprintf('A%d ', a)));
        assert(~isempty(linea), 'section5_sources:arm', 'No run of A%d in %s.', a, f6);
        B.arm_ids(a + 1) = strtrim(extractAfter(string(linea{end}), ' '));
    end
    B.arms = arrayfun(@(x) local_dir(res, x), B.arm_ids);
end
end

function d = local_dir(res, d)
%LOCAL_DIR A run folder as a record stores it, checked to exist.
d = string(d);
if ~isfolder(d); d = string(fullfile(res, d)); end
assert(isfolder(d), 'section5_sources:dir', 'Folder not found: %s', d);
end
