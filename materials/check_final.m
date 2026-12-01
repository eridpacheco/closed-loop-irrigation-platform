%% check_final.m -- Every run of Sections 5 and 6: balance residual, probe readings rejected, split closure (read-only)
% Walks the runs that section5_sources returns: the reference run, its two re-executions, the
% run without warm-up and A0-A5. Writes check_final_output.txt to results/materials_<id>/ (B.out):
% per run, max |plant-model balance residual| (series.residuo_mm of the control metrics in
% results_summary.mat), probe readings rejected (n_rechazos), closure of the wet/dry split
% (cierre_feddes) and the commit the run recorded. The runs of Section 5 must carry the commit
% of their manifest; A0-A5 are listed with their own.
here = fileparts(mfilename('fullpath'));
addpath(here);
if ~exist('s5_id', 'var'); s5_id = ''; end
if ~exist('humo', 'var'); humo = false; end
B = section5_sources(s5_id, humo);
here = B.out;

runs = [string(B.ref); string(B.reps(:)); string(B.spinoff); B.arms(:)];
kind = ["reference"; repmat("re-execution", numel(B.reps), 1); "reference, no warm-up"; ...
        "A" + string((0:numel(B.arms) - 1)')];

fid = fopen(fullfile(here, 'check_final_output.txt'), 'w');
fprintf(fid, 'RUNS OF %s (commit %s) AND OF SECTION 6; generated %s by check_final.m\n\n', ...
    B.id, B.short, char(datetime('now')));
fprintf(fid, '%-22s %-18s %10s %6s %7s %s\n', 'run', 'folder', 'max_res', 'rech', 'cierre', 'commit');
max_res = 0;  rech = 0;  otro = 0;  cierres = [];
for i = 1:numel(runs)
    S = load(fullfile(runs(i), 'results_summary.mat')).summary.metrics.control;
    c = load(fullfile(runs(i), 'config_used', 'config.mat'));
    [~, carpeta] = fileparts(runs(i));
    r = max(abs(S.series.residuo_mm), [], 'includenan');
    fprintf(fid, '%-22s %-18s %10.2e %6d %7.3f %s%s\n', kind(i), carpeta, r, S.n_rechazos, ...
        S.cierre_feddes, string(c.git.corto), local_ternary(c.git.sucio, ' (dirty)', ''));
    max_res = max(max_res, r);  rech = rech + S.n_rechazos;  cierres(end+1) = S.cierre_feddes; %#ok<SAGROW>
    if i <= numel(B.reps) + 2
        otro = otro + ~startsWith(B.commit, string(c.git.corto));
    end
end
fprintf(fid, ['\nruns: %d | largest residual %.2e mm | probe readings rejected: %d | closure %.3f to %.3f | ' ...
              'runs of Section 5 with another commit: %d\n'], numel(runs), max_res, rech, min(cierres), ...
        max(cierres), otro);
fclose(fid);  type(fullfile(here, 'check_final_output.txt'));

function s = local_ternary(c, a, b)
if c; s = a; else; s = b; end
end
