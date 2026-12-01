%% check_arms.m -- Each run of Section 6 against the archived run of the same arm
% Read-only. results/section6_runs.txt lists every run of A0-A5 in the order run_arm.m made
% them. For each arm, the LAST run is compared with the FIRST one, the run archived for the
% article: every numeric field of results_complete.mat at zero tolerance (compare_runs), and
% every numeric field of the control metrics of results_summary.mat, daily series included.
% The commit of each run and the state of its tree are recorded. With one run of an arm only,
% there is nothing to compare and the file says so.
%
% Writes, to results/materials_<id>/ (B.out): section6_runs.txt, and section6_table.txt,
% the side-by-side table of utils.tabulate_runs for the last run of each arm.

here = fileparts(mfilename('fullpath'));
addpath(here);
if ~exist('s5_id', 'var'); s5_id = ''; end
B = section5_sources(s5_id);
addpath(B.root);
res = fullfile(B.root, 'results');

L = splitlines(strtrim(fileread(fullfile(res, 'section6_runs.txt'))));
fid = fopen(fullfile(B.out, 'section6_runs.txt'), 'w');
P = @(varargin) local_both(fid, varargin{:});
P('RUNS OF SECTION 6: last run of each arm against the first (results/section6_runs.txt); generated %s by check_arms.m\n\n', ...
  char(datetime('now')));
for a = 0:5
    lineas = L(startsWith(L, sprintf('A%d ', a)));
    assert(~isempty(lineas), 'check_arms:missing', 'No run of A%d in section6_runs.txt.', a);
    base = strtrim(extractAfter(string(lineas{1}), ' '));
    nuevo = strtrim(extractAfter(string(lineas{end}), ' '));
    cb = load(fullfile(res, base, 'config_used', 'config.mat'));
    cn = load(fullfile(res, nuevo, 'config_used', 'config.mat'));
    P('A%d %s (commit %s dirty=%d) | archived %s (commit %s dirty=%d) | %s %s | %d figures\n', a, ...
      nuevo, cn.git.corto, cn.git.sucio, base, cb.git.corto, cb.git.sucio, ...
      string(cn.Cs.controlador.tipo), string(cn.Cs.feedback_mode), ...
      numel(dir(fullfile(res, nuevo, 'plots', '*.pdf'))));
    if base == nuevo
        P('    only one run of this arm: nothing compared\n');
        continue
    end
    out = evalc('e = compare_runs(char(fullfile(res, base)), char(fullfile(res, nuevo)));');
    P('    results_complete.mat: %d numeric fields compared, %d differ\n', e.n, e.distintos);
    if e.distintos > 0
        P('%s\n', out);
    end
    sb = load(fullfile(res, base, 'results_summary.mat')).summary.metrics.control;
    sn = load(fullfile(res, nuevo, 'results_summary.mat')).summary.metrics.control;
    [n, dif] = comparar(sb, sn, "");
    P('    control metrics: %d numeric fields compared, %d differ\n', n, numel(dif));
    for d = dif
        P('    differs: %s\n', d);
    end
end
fclose(fid);
utils.tabulate_runs(B.arm_ids', fullfile(B.out, 'section6_table.txt'));

function local_both(fid, varargin)
fprintf(fid, varargin{:});
fprintf(varargin{:});
end

function [n, dif] = comparar(a, b, pre)
%COMPARAR Numeric fields of a that are also in b.
n = 0; dif = strings(1, 0);
fuera = ["runtime", "meta", "run_id", "run_dir", "nombre", "feedback_mode", "modelo", "coef", "plan", "nota_feddes"];
for f = string(fieldnames(a))'
    if any(f == fuera) || ~isfield(b, f); continue; end
    x = a.(f); y = b.(f);
    if isstruct(x) && isstruct(y)
        [m, e] = comparar(x, y, pre + f + ".");
        n = n + m; dif = [dif, e]; %#ok<AGROW>
    elseif isnumeric(x) && isnumeric(y)
        n = n + 1;
        if ~isequaln(x(:), y(:)); dif(end+1) = pre + f; end %#ok<AGROW>
    end
end
end
