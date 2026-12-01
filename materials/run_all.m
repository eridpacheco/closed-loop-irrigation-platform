%% run_all.m -- Regenerate the materials of Sections 5 and 6 from their archived runs (read-only)
% Set s5_id before running to name the runs of Section 5 ("section5_<id>", written by
% run_section5.m); without it, the most recent one under results/ is used. The runs of
% Section 6 are the last run of each arm in results/section6_runs.txt (run_arm.m). Every
% script writes to results/materials_<id>/.
%   matlab -batch "run('<this folder>/run_all.m')"
%   matlab -batch "s5_id = 'section5_<id>'; run('<this folder>/run_all.m')"
here_all = fileparts(mfilename('fullpath'));
if ~exist('s5_id', 'var'); s5_id = ''; end
if ~exist('humo', 'var'); humo = false; end   % true: a smoke folder, to check that the scripts run
scripts = {'verification_s5.m', 'fig_fidelity.m', 'fidelity_balance.m', ...
           'dump_config.m', 'season_dump.m', 'check_mesh.m', 'check_final.m', 'hydrus_version.m', ...
           'atmosph_forcing.m', 'spinup_evidence.m', 'above_fc.m'};
if ~humo
    scripts = [scripts, {'check_arms.m', 'check_new_process.m', 'fig_compare.m'}];
end
for i_all = 1:numel(scripts)
    fprintf('\n######## %s\n', scripts{i_all});
    run(fullfile(here_all, scripts{i_all}));
    clearvars -except here_all s5_id humo scripts i_all
    close all
end
