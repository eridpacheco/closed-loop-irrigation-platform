%% above_fc.m -- How far R_HYDRUS rises above TAW (field capacity) in the reference run (read-only)
% Recomputes R_HYDRUS at the hourly print times exactly as fig_fidelity.m and
% counts the instants and days where it exceeds TAW. Writes above_fc.txt.
here = fileparts(mfilename('fullpath'));
run(fullfile(here, 'fig_fidelity.m'));   % leaves t_h, R_h, TAW_h, B, run_id in the workspace
here = B.out;
x = R_h - TAW_h;
fid = fopen(fullfile(here, 'above_fc.txt'), 'w');
fprintf(fid, 'R_HYDRUS - TAW at the hourly print times, reference run %s (%s, commit %s)\n', run_id, B.id, B.short);
fprintf(fid, 'instants %d | above TAW %d | max %.2f mm at day %.3f\n', numel(x), nnz(x > 0), max(x), t_h(find(x == max(x), 1)));
d = unique(floor(t_h(x > 0)) + 1);
fprintf(fid, 'days with some instant above TAW: %d (first day %d)\n', numel(d), min(d));
fprintf(fid, 'above TAW by more than 2 mm: %d instants\n', nnz(x > 2));
fclose(fid); type(fullfile(here, 'above_fc.txt'));
