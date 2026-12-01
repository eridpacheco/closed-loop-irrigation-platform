%% run_section5.m -- The runs of Section 5: the reference run, two re-executions and one without warm-up
% Runs main.m as it stands three times in this MATLAB process, compares the two re-executions
% with the first, and runs the same case once more with the HYDRUS warm-up (spin-up) switched
% off, for spinup_evidence.m. Every number of Section 5 and of the warm-up paragraph of the
% Supplementary Material is read from these runs by the scripts of this folder, through
% section5_sources.m.
%
% main.m is not edited: its cfg.config call is checked afterwards against the canonical case
% (lettuce, sevilla_bioalverde, sown 01-04-2022, pulse at refill 1.0, open loop, real
% weather). The run without warm-up goes through a temporary copy of main.m with one line
% added after that call, `Cs.spinup.enabled = false;`, and is checked the same way.
%
% Refuses to start on a tree with uncommitted changes to tracked files, or when main.m or
% this script are not tracked by git: every number must come from one commit. STOPS when a
% re-execution is not identical to the first run: every numeric field of
% results_complete.mat at zero tolerance (compare_runs) and the five HYDRUS input files of
% every day, byte for byte. The record is written before stopping.
%
% Writes results/section5_<yyyymmdd_HHMMSS>/ with:
%   manifest.mat               the commit, the run folders (ref, reps, spinoff) and the
%                              coefficient season of the observer library
%   manifest.txt               the same, as text
%   reproducibility_check.txt  the comparison of the re-executions with the first run
%   log_section5.txt           the console of the whole process, HYDRUS warnings included
%
% Set smoke = true in the workspace for a 3-day trial on synthetic weather (test_mode): the
% folder is then results/section5smoke_<id>/, the tree may be dirty, and none of its numbers is
% reportable.
%
%   matlab -sd <root> -batch "addpath('<root>'); addpath('<root>/materials'); run_section5"

s5_root = fileparts(fileparts(mfilename('fullpath')));
addpath(s5_root);
if ~exist('smoke', 'var'); smoke = false; end

s5_git = utils.git_commit(s5_root);
if ~smoke
    assert(s5_git.commit ~= "desconocido", 'run_section5:git', ...
        'git could not be asked for the commit: the runs of Section 5 need their provenance.');
    assert(~s5_git.sucio, 'run_section5:dirty', ...
        'Tracked files have uncommitted changes:\n%s\nEvery number of Section 5 comes from ONE commit.', ...
        s5_git.estado);
    for s5_f = ["main.m", "materials/run_section5.m"]
        [s5_st, ~] = system(sprintf('git -C "%s" ls-files --error-unmatch "%s"', s5_root, s5_f));
        assert(s5_st == 0, 'run_section5:untracked', '%s is not tracked by git.', s5_f);
    end
end

if smoke; s5_pref = 'section5smoke_'; else; s5_pref = 'section5_'; end
s5_dir = fullfile(s5_root, 'results', [s5_pref datestr(now, 'yyyymmdd_HHMMSS')]);
mkdir(s5_dir);
diary(fullfile(s5_dir, 'log_section5.txt'));

s5_dirs = strings(3, 1);
for s5_r = 1:3
    fprintf('\n=== Reference run, execution %d of 3 ===\n', s5_r);
    s5_dirs(s5_r) = local_main(s5_root, smoke, false);
end
s5_season = strings(3, 1);
for s5_r = 1:3
    s5_season(s5_r) = local_canonico(s5_dirs(s5_r), s5_git, smoke, true);
end

% --- the two re-executions against the first
s5_txt = sprintf(['REPRODUCIBILITY CHECK\nReference run : %s\nRe-executions : %s\n                %s\n' ...
    'Simulator commit: %s\nMethod        : compare_runs, every numeric field at zero tolerance; ' ...
    'HYDRUS input files compared byte by byte\n'], s5_dirs(1), s5_dirs(2), s5_dirs(3), s5_git.commit);
s5_ok = true;
for s5_r = 2:3
    s5_out = evalc('s5_e = compare_runs(char(s5_dirs(1)), char(s5_dirs(s5_r)));');
    [s5_n, s5_igual, s5_faltan] = local_entradas(s5_dirs(1), s5_dirs(s5_r));
    s5_txt = sprintf(['%s\n--- execution %d against execution 1\n%s\nHYDRUS inputs: %d of %d identical ' ...
                      'byte for byte (%d missing in one of the two runs)\n'], ...
                     s5_txt, s5_r, s5_out, s5_igual, s5_n, s5_faltan);
    s5_ok = s5_ok && s5_e.n > 0 && s5_e.distintos == 0 && s5_n > 0 && s5_igual == s5_n;
end
fprintf('%s', s5_txt);
local_write(fullfile(s5_dirs(1), 'reproducibility_check.txt'), s5_txt);
local_write(fullfile(s5_dir, 'reproducibility_check.txt'), s5_txt);
assert(s5_ok, 'run_section5:reproducibility', ...
    'STOP. The re-executions of the reference run are not identical to it.');

% --- the same run without warm-up
fprintf('\n=== Reference run without warm-up ===\n');
s5_sin = local_main(s5_root, smoke, true);
local_canonico(s5_sin, s5_git, smoke, false);

% --- manifest
manifest = struct('commit', s5_git.commit, 'corto', s5_git.corto, 'smoke', smoke, ...
                  'fecha', string(datestr(now, 'yyyy-mm-dd HH:MM:SS')), ...
                  'ref', s5_dirs(1), 'reps', s5_dirs(2:3), 'spinoff', s5_sin, ...
                  'estimator_season', s5_season(1), 'estado_git', s5_git.estado);
save(fullfile(s5_dir, 'manifest.mat'), 'manifest');
local_write(fullfile(s5_dir, 'manifest.txt'), sprintf(['RUNS OF SECTION 5\ncommit         : %s\n' ...
    'smoke          : %d\nwritten        : %s\nreference run  : %s\nre-executions  : %s\n' ...
    '                 %s\nwithout warm-up: %s\nobserver coefficients fitted on: %s\n'], ...
    manifest.commit, smoke, manifest.fecha, manifest.ref, manifest.reps(1), manifest.reps(2), ...
    manifest.spinoff, manifest.estimator_season));
fprintf('\nSection 5 done: %s\n', s5_dir);
diary off


%% ================== local functions ==================

function d = local_main(root, smoke, sin_spinup)
%LOCAL_MAIN Runs main.m and returns the folder of the run.
%   main.m starts with `clear all`, which here only empties the workspace of THIS function:
%   that is why it runs from a function and not from the script. For the smoke trial and for
%   the run without warm-up a temporary copy is run, edited on lines checked to exist.
run_dir = ''; %#ok<NASGU>  main.m sets it
txt = fileread(fullfile(root, 'main.m'));
txt2 = txt;
if sin_spinup
    ancla = '"test_days", 5);';
    assert(count(txt2, ancla) == 1, 'run_section5:main', ...
        'main.m does not end its cfg.config call with `%s` exactly once.', ancla);
    txt2 = strrep(txt2, ancla, [ancla newline ...
        'Cs.spinup.enabled = false;   % run_section5: run without warm-up']);
end
if smoke
    txt3 = strrep(txt2, '"test_mode", false', '"test_mode", true');
    assert(~strcmp(txt2, txt3), 'run_section5:main', '`"test_mode", false` not found in main.m.');
    txt4 = strrep(txt3, '"test_days", 5', '"test_days", 3');
    assert(~strcmp(txt3, txt4), 'run_section5:main', '`"test_days", 5` not found in main.m.');
    txt2 = txt4;
end
if strcmp(txt, txt2)
    run(fullfile(root, 'main.m'));
else
    tmp = fullfile(tempdir, 'main_section5.m');
    fid = fopen(tmp, 'w');  fwrite(fid, txt2);  fclose(fid);
    run(tmp);
end
d = string(run_dir);
assert(strlength(d) > 0 && isfolder(d), 'run_section5:main', 'main.m left no run folder.');
end

function season = local_canonico(d, g, smoke, spinup)
%LOCAL_CANONICO The run is the canonical case, with the expected warm-up and the commit of
%   this script. Returns the season the observer coefficients were fitted on.
c = load(fullfile(d, 'config_used', 'config.mat'));
assert(string(c.Cs.crop.location) == "sevilla_bioalverde" && ...
       string(c.Cs.crop.name) == "lechuga" && ...
       string(c.Cs.crop.planting_date) == "01-04-2022" && ...
       string(c.Cs.controlador.tipo) == "pulse" && ...
       c.Cs.controlador.reposicion_factor == 1 && ...
       string(c.Cs.feedback_mode) == "open_loop" && ...
       string(c.Cs.forcing_mode) == "climate" && ...
       logical(c.Cs.test_mode.enabled) == smoke && ...
       logical(c.Cs.spinup.enabled) == spinup, 'run_section5:case', ...
    'STOP. main.m is not configured with the canonical case (%s).', d);
assert(smoke || (c.git.commit == g.commit && ~c.git.sucio), 'run_section5:commit', ...
    'STOP. %s ran on commit %s, not on %s.', d, c.git.commit, g.commit);
season = string(c.Cs.estimator.meta.season);
end

function [n, iguales, faltan] = local_entradas(dir_a, dir_b)
%LOCAL_ENTRADAS Compares the HYDRUS inputs of every day byte by byte.
%   faltan counts those missing in one of the two runs: a different file is not a missing one.
nombres = {'SELECTOR.IN', 'ATMOSPH.IN', 'PROFILE.DAT', 'ROOTDIST.IN', 'METEO.IN'};
dias = dir(fullfile(dir_a, 'daily_outputs', 'day_*'));
dias = dias([dias.isdir]);
n = 0;  iguales = 0;  faltan = 0;
for i = 1:numel(dias)
    for j = 1:numel(nombres)
        fa = fullfile(dir_a, 'daily_outputs', dias(i).name, nombres{j});
        fb = fullfile(dir_b, 'daily_outputs', dias(i).name, nombres{j});
        n = n + 1;
        if isfile(fa) && isfile(fb)
            iguales = iguales + isequal(local_bytes(fa), local_bytes(fb));
        else
            faltan = faltan + 1;
        end
    end
end
end

function b = local_bytes(ruta)
fid = fopen(ruta, 'r');
b = fread(fid, Inf, '*uint8');
fclose(fid);
end

function local_write(ruta, txt)
fid = fopen(ruta, 'w');
assert(fid > 0, 'run_section5:write', 'Cannot write %s.', ruta);
fprintf(fid, '%s', txt);
fclose(fid);
end
