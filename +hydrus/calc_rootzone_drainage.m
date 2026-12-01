function DP_mm = calc_rootzone_drainage(nod, Zr_m_h)
%CALC_ROOTZONE_DRAINAGE  Water crossing the BASE OF THE ROOT ZONE in one day.
%
%   DP_mm = hydrus.calc_rootzone_drainage(nod, Zr_m_h)
%
%   Inputs:
%     nod     struct from hydrus.read_Nod_Inf; uses .t [days], .z [cm,
%             negative downwards] and .flux [cm/day] per node and per instant
%     Zr_m_h  rooting depth of each hour of the day [m], 24x1
%
%   Output:
%     DP_mm   NET flux accumulated over the day through z = -Zr [mm].
%             Positive means water leaving the root zone downwards; negative
%             means net capillary rise into it.
%
%   Why the base of the root zone and not the base of the column: the flux
%   through the lower boundary of the profile (BALANCE.OUT, T_Level.out)
%   measures the deep profile draining, which over a season barely responds to
%   irrigation, since the wetting front never reaches 2 m. What a controller
%   can waste is the water that escapes below the roots, and this is it.
%
%   The flux is interpolated linearly between nodes at the rooting depth of
%   each instant, since the root zone grows within the day, and integrated in
%   time by trapezoids over the records HYDRUS returns.
%
%   TWO LIMITATIONS TO DECLARE WHENEVER THE NUMBER IS USED:
%
%   1. Quadrature. Unlike the totals HYDRUS accumulates internally
%      (sum(vBot) in T_Level.out, exact at every internal step), this
%      integrates 25 hourly snapshots. Under drip pulses of one or two hours
%      the flux has sub-hourly transients and the trapezoid can bias the
%      result. It serves to COMPARE configurations under the same
%      discretisation; an absolute value would need a denser TPrint or a closed
%      daily balance.
%
%   2. Moving boundary. The integral is the flux through the INSTANTANEOUS base
%      of the root zone, without the Leibniz term (dZr/dt) theta(-Zr) for the
%      advance of the boundary. Water that crosses -Zr(t) today may lie inside
%      the root zone tomorrow as the roots grow, so the value OVERESTIMATES the
%      water definitively lost. The bias is small under slow root growth, but
%      it is not zero.
%
%   See also hydrus.read_Nod_Inf, sim.run_plant, sim.compute_metrics.

if isempty(nod) || ~isfield(nod, 'flux') || isempty(nod.flux)
    DP_mm = NaN;
    return;
end

t  = nod.t(:);                 % [dias]
z  = nod.z(:);                 % [cm], negativa hacia abajo
Nt = numel(t);
if Nt < 2
    DP_mm = NaN;
    return;
end

% interp1 exige abscisas crecientes: la malla de HYDRUS va de 0 a -200 cm.
[z_asc, ord] = sort(z, 'ascend');
flux_asc = nod.flux(ord, :);

% Profundidad radicular en el INSTANTE de cada registro, interpolada sobre la
% malla horaria (Zr_m_h(h) es el valor al cierre de la hora h, es decir t=h/24).
% Se interpola en vez de emparejar por posicion porque el emparejamiento
% posicional solo es correcto si HYDRUS devuelve exactamente los 24 registros
% horarios: con menos registros asignaria en silencio el Zr de las ultimas
% horas a los primeros instantes del dia.
Zr_h_cm = Zr_m_h(:) * 100;
if isscalar(Zr_h_cm)
    Zr_cm_t = repmat(Zr_h_cm, Nt, 1);
else
    t_h     = (1:numel(Zr_h_cm))' / 24;
    Zr_cm_t = interp1(t_h, Zr_h_cm, t, 'linear', 'extrap');
end

v_rz = nan(Nt, 1);
for j = 1:Nt
    v_rz(j) = interp1(z_asc, flux_asc(:, j), -Zr_cm_t(j), 'linear', 'extrap');
end

% HYDRUS da el flujo negativo cuando el agua baja: se invierte el signo para
% reportar el drenaje positivo. trapz sobre t [dias] con v en [cm/dia] -> [cm].
DP_mm = -trapz(t, v_rz) * 10;

end
