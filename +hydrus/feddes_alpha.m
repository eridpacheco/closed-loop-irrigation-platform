function [a, h3] = feddes_alpha(h, F, Tp)
% FEDDES_ALPHA  Feddes water stress response alpha(h), as HYDRUS-1D applies it.
%   [a, h3] = hydrus.feddes_alpha(h, F, Tp)
%
%   Inputs:
%     h   pressure head [cm], any shape
%     F   Ch.selector_in.G.Feddes: P0, POpt, P2H, P2L, P3 [cm], r2H, r2L [cm/d]
%     Tp  potential transpiration RATE at that time [cm/d], scalar
%
%   Outputs:
%     a   reduction factor, 0 to 1, same shape as h
%     h3  limiting head used [cm]
%
%   alpha is 0 above P0 (too wet), rises linearly to 1 at POpt, stays at 1 down
%   to h3, falls linearly to 0 at P3 and is 0 below (HYDRUS-1D 4.17 manual,
%   Eq. 2.7 and the figure captioned Fig. 2.2, which the manual's text cites as
%   Fig. 2.1). h3 is interpolated between P2H (Tp >= r2H) and P2L
%   (Tp <= r2L), manual Table 12.7, record 5a.
%
%   One rule, one place: analyze_root_uptake.m and hydrus.split_uptake_deficit
%   both call it. fao.feddes_stress_theta repeats the h3 interpolation to turn
%   it into a water content for the controller's threshold.
%
%   See also hydrus.split_uptake_deficit, fao.feddes_stress_theta.

if Tp >= F.r2H
    h3 = F.P2H;
elseif Tp <= F.r2L
    h3 = F.P2L;
else
    h3 = F.P2H + (F.P2L - F.P2H) / (F.r2H - F.r2L) * (F.r2H - Tp);
end

a = ones(size(h));
m = h <= F.P0 & h > F.POpt;   a(m) = (h(m) - F.P0) / (F.POpt - F.P0);
m = h <= h3   & h > F.P3;     a(m) = (h(m) - F.P3) / (h3 - F.P3);
a(h > F.P0 | h <= F.P3) = 0;
end
