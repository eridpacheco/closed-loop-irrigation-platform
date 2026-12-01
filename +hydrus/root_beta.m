function beta = root_beta(root_data)
%ROOT_BETA  Normalised root density distribution over the profile nodes.
%
%   beta = hydrus.root_beta(root_data)
%
%   Single implementation of the root distribution b(z), shared by the two
%   files that carry it into HYDRUS-1D: hydrus.write_ROOTDIST_IN and the Beta
%   column of hydrus.write_PROFILE_DAT. It exists so those two cannot drift:
%   the distribution written in one file and the one the solver actually reads
%   from the other must be the same function of depth.
%
%   Inputs, in root_data:
%     .z_nodes       [Nnodes x 1] node elevations [cm], negative downwards
%     .Zr            maximum rooting depth [cm]; the sign is ignored
%     .model         "linear" (default), "uniform", "hoffman_vg" or "vrugt"
%     .z_star_frac   for "vrugt" only: z* = z_star_frac * |Zr|
%
%   Output:
%     beta   [Nnodes x 1] root density [1/cm], zero below the rooting depth
%
%   The models, all normalised so that the integral of b(z) over [0, Zr] is 1:
%     "linear"      b = (2/Zr)(1 - z/Zr)          linear decreasing
%     "uniform"     b = 1/Zr                      constant
%     "hoffman_vg"  b = (3/(2 Zr)) sqrt(1 - z/Zr) square-root profile
%     "vrugt"       b = exp(-z/z*) / [z* (1 - exp(-Zr/z*))] exponential, Raats (1974)
%
%   The name "hoffman_vg" is a label, not an attribution: Hoffman and van
%   Genuchten (1983, Table 2) give an exponential, a trapezoidal and a
%   40-30-20-10 uptake function, none of them this square-root profile.
%   Likewise "vrugt" is the exponential profile of Raats (1974), as given by
%   Vrugt et al. (2001, Eq. 2), not the model of Vrugt et al. (their Eq. 3);
%   z* here is its decay length.
%
%   See also hydrus.write_ROOTDIST_IN, hydrus.write_PROFILE_DAT,
%   fao.root_depth.

z  = root_data.z_nodes(:);
Zr = abs(root_data.Zr);

if isfield(root_data, 'model') && strlength(string(root_data.model)) > 0
    model = string(root_data.model);
else
    model = "linear";
end

beta = zeros(numel(z), 1);
if Zr <= 0
    return;
end

d  = abs(z);                 % profundidad absoluta [cm]
in = d <= Zr;                % nodos dentro de la zona radicular
zn = d(in) / Zr;             % profundidad normalizada [0, 1]

switch model
    case "uniform"
        beta(in) = 1 / Zr;
    case "hoffman_vg"
        beta(in) = (3 / (2*Zr)) * sqrt(1 - zn);
    case "vrugt"
        z_star   = root_data.z_star_frac * Zr;
        beta(in) = exp(-d(in)/z_star) / (z_star * (1 - exp(-Zr/z_star)));
    otherwise   % "linear"
        beta(in) = 2 * (1 - zn) / Zr;
end

end
