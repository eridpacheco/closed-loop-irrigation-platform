function [Kcb_adj, Kcmax] = kcb_climate_adjust(Kcb_tab, h_m, u2, RHmin, aplicar)
%KCB_CLIMATE_ADJUST  Climatic adjustment of Kcb (FAO-56 Eq. 70) and Kcmax (Eq. 72).
%
%   [Kcb_adj, Kcmax] = fao.kcb_climate_adjust(Kcb_tab, h_m, u2, RHmin, aplicar)
%
%   The single implementation of the two equations. fao.kcb_curve calls it for
%   the season's curve on the observed climate; a controller that projects the
%   forecast climate can call it on that climate, so that the two can never
%   carry different copies of the same regression.
%
%       adj   = [0.04 (u2 - 2) - 0.004 (RHmin - 45)] (h/3)^0.3
%       Kcb   = Kcb_tab + adj    where `aplicar` is true, Kcb_tab elsewhere
%       Kcb   = max(Kcb, 0)
%       Kcmax = max(1.2 + adj, Kcb + 0.05)
%
%   DOMAIN. The arguments are clipped to the ranges FAO-56 gives for this
%   regression -- 1 <= u2 <= 6 m/s, 20 <= RHmin <= 80 %, 0.1 <= h <= 10 m --
%   before adj is computed. The Spanish edition states them with Eq. 62 and
%   Eq. 65, whose text also asks for the limits to be checked; with Eq. 70 it
%   prints the u2 and RHmin ranges and, by a misprint, repeats the RHmin range
%   where the h range should be. Clipping is this implementation's way of
%   honouring the limits: FAO-56 asks for them to be checked, not for a
%   particular treatment. The same clipped adj enters Eq. 72, whose text gives
%   no range of its own. Clipping is harmless when already inside.
%
%   `aplicar` is NOT a climate input. FAO-56 adjusts only the mid- and
%   late-season Kcb, and only when the tabulated value is 0.45 or more (FAO-56
%   writes "greater than 0.45" in the text and "if >= 0.45" in the list of
%   symbols of Eq. 70; this code uses the latter); the caller
%   decides that from the crop stage. Kcmax uses the adjustment on EVERY day.
%
%   All inputs may be scalars or column vectors of the same length.
%
%   Inputs:
%     Kcb_tab  tabulated Kcb of the day, from the crop stage [-]
%     h_m      crop height [m]
%     u2       mean wind speed at 2 m [m/s]
%     RHmin    minimum relative humidity [%]
%     aplicar  logical: apply Eq. 70 to Kcb on this day
%
%   See also fao.kcb_curve, fao.calc_fc.

% min/max de MATLAB ignoran un NaN y devolverian el limite: un dato climatico
% ausente pasaria por un valor del borde del dominio sin aviso. Se para aqui.
assert(all(isfinite(u2(:))) && all(isfinite(RHmin(:))) && all(isfinite(h_m(:))), ...
    'sim_riego:kcb_climate_adjust', ...
    'u2, RHmin y h deben ser finitos: falta un dato climatico diario o la altura del cultivo.');

u2c = min(max(u2,    1),  6);
HRc = min(max(RHmin, 20), 80);
hc  = min(max(h_m,   0.1), 10);

adj = (0.04*(u2c - 2) - 0.004*(HRc - 45)) .* (hc/3).^0.3;

Kcb_adj = Kcb_tab;
aplicar = logical(aplicar);
Kcb_adj(aplicar) = Kcb_tab(aplicar) + adj(aplicar);
Kcb_adj = max(Kcb_adj, 0);

Kcmax = max(1.2 + adj, Kcb_adj + 0.05);

end
