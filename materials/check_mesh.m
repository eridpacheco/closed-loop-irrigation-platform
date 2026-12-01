%% check_mesh.m -- Mesh of the reference run, zone by zone (read-only; writes mesh_check.txt)
% Reference run that section5_sources returns.
here = fileparts(mfilename('fullpath'));
addpath(here);
if ~exist('s5_id', 'var'); s5_id = ''; end
if ~exist('humo', 'var'); humo = false; end
B = section5_sources(s5_id, humo);
here = B.out;
[~, run_id] = fileparts(B.ref);
S = load(fullfile(B.ref, 'results_complete.mat'), 'Ch');
z = sort(-S.Ch.perfil.z_nodes(:));          % depth [cm], 0..200
dz = diff(z);
fid = fopen(fullfile(here, 'mesh_check.txt'), 'w');
fprintf(fid, 'MESH OF RUN %s (%s, commit %s): %d nodes, depth %g to %g cm\n', run_id, B.id, B.short, numel(z), min(z), max(z));
edges = [0 10 30 200];
for i = 1:3
    in = z >= edges(i) - 1e-9 & z <= edges(i+1) + 1e-9;
    d = dz(z(1:end-1) >= edges(i) - 1e-9 & z(2:end) <= edges(i+1) + 1e-9);
    fprintf(fid, '  %g-%g cm: %d nodes including both ends, spacing %s cm\n', edges(i), edges(i+1), sum(in), mat2str(unique(round(d, 6))'));
end
fprintf(fid, '  distinct spacings over the whole column: %s cm\n', mat2str(unique(round(dz, 6))'));
fclose(fid); type(fullfile(here, 'mesh_check.txt'));
