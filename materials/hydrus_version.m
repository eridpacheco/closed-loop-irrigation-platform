%% hydrus_version.m -- Version of the HYDRUS-1D computational module in every run of Sections 5 and 6 (read-only)
% The executable prints a banner ("version 4.14 ... Last modified: ...") that
% hydrus.run_hydrus archives, day by day, in
% <run>/daily_outputs/day_NNN/run_hydrus_log.txt. This script reads that banner
% for every day of every run that section5_sources returns: the reference run,
% its two re-executions, the reference run without warm-up and A0-A5.
% Writes hydrus_version.txt to results/materials_<id>/ (B.out).
here = fileparts(mfilename('fullpath'));
addpath(here);
if ~exist('s5_id', 'var'); s5_id = ''; end
if ~exist('humo', 'var'); humo = false; end
B = section5_sources(s5_id, humo);
here = B.out;

runs = [string(B.ref); string(B.reps(:)); string(B.spinoff); B.arms(:)];
kind = ["reference"; repmat("re-execution", numel(B.reps), 1); "reference, no warm-up"; ...
        "A" + string((0:numel(B.arms) - 1)')];

fid = fopen(fullfile(here, 'hydrus_version.txt'), 'w');
fprintf(fid, 'HYDRUS-1D BANNER OF EVERY RUN OF %s (commit %s) AND OF SECTION 6; generated %s by hydrus_version.m\n', ...
    B.id, B.short, char(datetime('now')));
fprintf(fid, 'Source: daily_outputs/day_NNN/run_hydrus_log.txt of each run, every day read.\n\n');
fprintf(fid, '%-28s %-18s %5s  %s\n', 'run', 'folder', 'days', 'version | last modified');
all_v = strings(0, 1);  n_days = 0;
for k = 1:numel(runs)
    logs = dir(fullfile(runs(k), 'daily_outputs', 'day_*', 'run_hydrus_log.txt'));
    assert(~isempty(logs), 'hydrus_version:nolog', 'No run_hydrus_log.txt under %s', runs(k));
    v = strings(numel(logs), 1);
    for d = 1:numel(logs)
        t = fileread(fullfile(logs(d).folder, logs(d).name));
        ver = regexp(t, 'version\s+([\d.]+)', 'tokens', 'once');
        mod = regexp(t, 'Last modified:\s*([A-Za-z]+,\s*\d{4})', 'tokens', 'once');
        assert(~isempty(ver) && ~isempty(mod), 'hydrus_version:banner', ...
            'No version banner in %s', fullfile(logs(d).folder, logs(d).name));
        v(d) = string(ver{1}) + " | " + string(mod{1});
    end
    u = unique(v);
    [~, name] = fileparts(runs(k));
    fprintf(fid, '%-28s %-18s %5d  %s\n', kind(k), name, numel(logs), strjoin(u, ' ; '));
    all_v = [all_v; u]; %#ok<AGROW>
    n_days = n_days + numel(logs);
end
fprintf(fid, '\nruns: %d | days read: %d | distinct banners: %s\n', numel(runs), n_days, ...
    strjoin(unique(all_v), ' ; '));
fclose(fid);  type(fullfile(here, 'hydrus_version.txt'));
