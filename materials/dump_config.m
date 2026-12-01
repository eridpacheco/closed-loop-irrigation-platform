%% dump_config.m -- Configuration of the reference run, as archived, for the case-study table
% Read-only on results_complete.mat of the reference run that
% section5_sources returns. Writes config_dump.txt to results/materials_<id>/ (B.out):
% one line per field path, scalar and short values printed, long arrays
% summarised by size, min and max.

out_dir = fileparts(mfilename('fullpath'));
addpath(out_dir);
if ~exist('s5_id', 'var'); s5_id = ''; end
if ~exist('humo', 'var'); humo = false; end
B       = section5_sources(s5_id, humo);
out_dir = B.out;
run_dir = B.ref;
[~, run_id] = fileparts(run_dir);
S = load(fullfile(run_dir, 'results_complete.mat'), 'Cs', 'Ch', 'Cf');

fid = fopen(fullfile(out_dir, 'config_dump.txt'), 'w');
fprintf(fid, 'CONFIGURATION OF RUN %s (%s, commit %s)\n', run_id, B.id, B.short);
fprintf(fid, 'source: results_complete.mat (Cs, Ch, Cf); generated %s by dump_config.m\n\n', char(datetime('now')));
names = {'Cs', 'Ch', 'Cf'};
for i = 1:numel(names)
    local_dump(fid, names{i}, S.(names{i}));
end
fclose(fid);
fprintf('dump_config: done.\n');

function local_dump(fid, path, v)
if isstruct(v)
    if numel(v) > 1
        for j = 1:numel(v)
            local_dump(fid, sprintf('%s(%d)', path, j), v(j));
        end
        return
    end
    fn = fieldnames(v);
    for j = 1:numel(fn)
        local_dump(fid, [path '.' fn{j}], v.(fn{j}));
    end
elseif istable(v) || istimetable(v)
    fprintf(fid, '%s = <%s %dx%d>\n', path, class(v), height(v), width(v));
elseif isnumeric(v) || islogical(v)
    if numel(v) <= 12
        fprintf(fid, '%s = %s\n', path, mat2str(v, 6));
    else
        fprintf(fid, '%s = <%s %s, min %g, max %g>\n', path, class(v), mat2str(size(v)), ...
            min(v(:)), max(v(:)));
    end
elseif isstring(v) || ischar(v)
    s = string(v);
    if numel(s) <= 12
        fprintf(fid, '%s = %s\n', path, strjoin("""" + s(:)' + """", ' '));
    else
        fprintf(fid, '%s = <string %s>\n', path, mat2str(size(s)));
    end
elseif iscell(v)
    if numel(v) <= 12
        for j = 1:numel(v)
            local_dump(fid, sprintf('%s{%d}', path, j), v{j});
        end
    else
        fprintf(fid, '%s = <cell %s>\n', path, mat2str(size(v)));
    end
elseif isa(v, 'function_handle')
    fprintf(fid, '%s = @%s\n', path, func2str(v));
elseif isdatetime(v) || isduration(v)
    fprintf(fid, '%s = %s\n', path, strjoin(string(v(:)'), ' '));
else
    fprintf(fid, '%s = <%s>\n', path, class(v));
end
end
