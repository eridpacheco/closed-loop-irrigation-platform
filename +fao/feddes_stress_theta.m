function theta_P2 = feddes_stress_theta(Tp_cm_d, Ch, Cf)
% FEDDES_STRESS_THETA  Water content at the Feddes stress threshold, P2H to P2L.
%
%   theta_P2 = fao.feddes_stress_theta(Tp_cm_d, Ch, Cf)
%
%   In the Feddes model as implemented by HYDRUS-1D, the pressure head at which
%   root water uptake starts to be reduced (h3, called P2 here) depends on the
%   potential transpiration rate Tp:
%
%     Tp >= r2H       ->  P2 = P2H   (high demand: stress at wetter soil)
%     Tp <= r2L       ->  P2 = P2L   (low demand: stress at drier soil)
%     r2L < Tp < r2H  ->  linear interpolation
%
%   Reference: HYDRUS-1D 4.17 manual, Table 12.7, Block G, which gives this
%   interpolation scheme, taken from SWATRE. The sink term it feeds is
%   Eq. (2.7), S = alpha(h) Sp; the shape of alpha(h) itself is given by
%   Fig. 2.1 and its surrounding text, not by a numbered equation
%   (Feddes et al., 1978).
%
%   Inputs:
%     Tp_cm_d  potential transpiration rate [cm/day], scalar or vector
%     Ch       HYDRUS configuration, with selector_in.G.Feddes and
%              selector_in.B.soil
%     Cf       FAO-56 configuration; accepted but not read, so that the HYDRUS
%              and FAO sides stay separated in the signature
%
%   Output:
%     theta_P2  volumetric water content at P2 [m3/m3], the size of Tp_cm_d
%
%   Used by sim.prepare_daily_forcing when the controller's raw_mode is
%   "theta_P2H", to derive the controller's set-point R_RAW from the potential
%   transpiration of the previous day (Tp = r2H, hence P2H, on day 1), and by
%   sim.control_metrics to rebuild it.
%
%   BE PRECISE ABOUT WHICH PLANT. There are two, and they define stress
%   differently: the REFERENCE plant (HYDRUS) reduces uptake through the Feddes
%   alpha(h) computed here, while the PLANT MODEL (FAO-56, fao.Water_Reserve_FAO56)
%   reduces it below R_RAW = (1 - p) TAW, its Eq. 84. This function returns the
%   first, and it does NOT change the second: the plant model keeps its own
%   threshold whatever raw_mode says, because that threshold is FAO-56's physics
%   and not a tuning knob. Under raw_mode = "theta_P2H" the controller therefore
%   fires at a reserve where the plant model is already reducing transpiration.
%   That is a legitimate choice of set-point, not an inconsistency -- but which
%   choice is coherent depends on where the controlled variable comes from:
%
%     feedback_mode = "hydrus_state"                  state is HYDRUS's reserve
%                                                     -> "theta_P2H" matches it
%     feedback_mode = "open_loop" | "sensor_estimator" state is the FAO reserve
%                                                     -> "fao56_p" matches it
%
%   LIMITATION, and it is the serious one. Feddes acts POINTWISE on h(z); this
%   threshold is applied to the reserve AVERAGED over the root zone. The two
%   agree only if the profile is uniform. Under drip it often is not: a dry top
%   layer over a wetter subsoil gives a mean reserve that looks comfortable
%   while uptake from the dry layer is already reduced. A mean-reserve
%   threshold cannot represent a pointwise pressure threshold under
%   stratification.
%
%   See also fao.vg_theta_at, sim.prepare_daily_forcing,
%   cfg.config_controlador.

    %#ok<NASGU> Cf queda en la firma para separar HYDRUS/FAO sin cambiar comportamiento.
    P2H = Ch.selector_in.G.Feddes.P2H;   % [cm], e.g. -400
    P2L = Ch.selector_in.G.Feddes.P2L;   % [cm], e.g. -600
    r2H = Ch.selector_in.G.Feddes.r2H;   % [cm/d], e.g. 0.5
    r2L = Ch.selector_in.G.Feddes.r2L;   % [cm/d], e.g. 0.1

    % Fracción de interpolación: 0 → P2H (alta demanda), 1 → P2L (baja demanda)
    frac = max(0, min(1, (r2H - Tp_cm_d) ./ (r2H - r2L)));

    % Presión interpolada P2 [cm] (negativa)
    P2 = P2H + (P2L - P2H) .* frac;

    % Convertir a θ mediante van Genuchten
    theta_P2 = fao.vg_theta_at(abs(P2), 'cm', Ch.selector_in.B.soil);
end
