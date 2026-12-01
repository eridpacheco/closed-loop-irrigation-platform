function b = read_profile_beta(dd, z)
% READ_PROFILE_BETA  Root distribution HYDRUS-1D actually reads: the Beta column of PROFILE.DAT.
%   b = hydrus.read_profile_beta(dd)
%   b = hydrus.read_profile_beta(dd, z)
%
%   dd is the folder holding PROFILE.DAT (e.g. results/<run>/daily_outputs/day_NNN).
%   Returns Beta per node, unnormalized. With z, the node elevations of
%   Nod_Inf.out [cm], it checks that both files describe the same nodes.
%
%   The solver takes the root distribution from this column, not from
%   ROOTDIST.IN. A column of zeros means HYDRUS-1D is not seeing the configured
%   distribution, whatever ROOTDIST.IN says.
%
%   See also hydrus.write_PROFILE_DAT, analyze_root_uptake.

L  = readlines(fullfile(dd, 'PROFILE.DAT'));
i0 = find(contains(L, 'Beta'), 1);
assert(~isempty(i0), 'sim_riego:hydrus', 'PROFILE.DAT de %s no tiene la cabecera con Beta.', dd);
n  = sscanf(L(i0), '%d', 1);
M  = zeros(n, 6);
for k = 1:n
    v = sscanf(L(i0+k), '%f');
    M(k,:) = v(1:6);
end
if nargin > 1
    assert(n == numel(z) && max(abs(M(:,2) - z(:))) < 1e-6, 'sim_riego:hydrus', ...
        'PROFILE.DAT de %s no tiene los mismos nodos que Nod_Inf.out.', dd);
end
b = M(:,6);
end
