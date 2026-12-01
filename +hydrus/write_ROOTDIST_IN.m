function write_ROOTDIST_IN(root_data, output_dir)
% WRITE_ROOTDIST_IN  Writes the normalised root distribution to ROOTDIST.IN, as a record.
%
% With lRoot = false, as cfg.config_hydrus sets it, HYDRUS-1D does not read
% this file: the solver takes the distribution from the Beta column of
% PROFILE.DAT (hydrus.root_beta, hydrus.write_PROFILE_DAT). ROOTDIST.IN keeps
% a readable copy of the same distribution next to each day's inputs.
%
%   hydrus.write_ROOTDIST_IN(root_data, output_dir)
%
% Input:
%   root_data  struct with:
%       .z_nodes      node elevations [cm], negative downwards
%       .Zr           rooting depth [cm]; its sign is ignored
%       .model        "linear", "uniform", "hoffman_vg" or "vrugt"
%       .z_star_frac  for "vrugt" only: z* = z_star_frac * |Zr|
%
% Models, all normalised so that the integral of b(z) over the root zone is 1:
%   "linear"      b = (2/Zr)(1 - z/Zr)         linear decreasing
%   "uniform"     b = 1/Zr                     constant
%   "hoffman_vg"  b = (3/(2Zr)) sqrt(1 - z/Zr) square-root profile
%   "vrugt"       b proportional to exp(-z/z*) Raats (1974), as given by Vrugt et al. (2001, Eq. 2)
%
% The name "hoffman_vg" is a label, not an attribution (see hydrus.root_beta):
% none of the uptake functions of Hoffman and van Genuchten (1983, Table 2) is
% this form.
%
% Writes ROOTDIST.IN into output_dir. sim.run_plant calls it every day, since
% the rooting depth changes daily.
%
%   See also cfg.config_hydrus, sim.run_plant, fao.root_depth.
global fid_log
if isempty(fid_log); fid_log = 1; end

filepath = fullfile(output_dir, 'ROOTDIST.IN');
fid = fopen(filepath, 'w');
assert(fid > 0, 'No se pudo abrir %s para escritura', filepath);

NumNP = length(root_data.z_nodes);

% El modelo de distribucion vive en hydrus.root_beta, compartido con la columna
% Beta de PROFILE.DAT: ese es el fichero que el solver lee de verdad, y los dos
% no pueden describir raices distintas.
beta = hydrus.root_beta(root_data);

if isfield(root_data, 'model'); model = string(root_data.model); else; model = "linear"; end

% Cabecera
fprintf(fid, 'Pcp_File_Version=4\n');
fprintf(fid, '%d\n', NumNP);

for i = 1:NumNP
    fprintf(fid, '%8.2f %10.6f\n', root_data.z_nodes(i), beta(i));
end

fclose(fid);
fprintf(fid_log, '✓ ROOTDIST.IN escrito (%s): %s\n', model, filepath);
end