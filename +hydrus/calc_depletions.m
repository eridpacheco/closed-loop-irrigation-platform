function dep = calc_depletions(theta_profile, Ch, Cf, Zr_cm, T_pot_mm, Dr_prev_mm, De_prev_mm)
%CALC_DEPLETIONS  Depletions Dr and De from the reference plant's profile.
%
%   dep = hydrus.calc_depletions(theta_profile, Ch, Cf, Zr_cm, T_pot_mm, ...
%                                Dr_prev_mm, De_prev_mm)
%
%   Integrates the water-content profile theta(z) obtained from HYDRUS over the
%   root zone (0 to Zr) and over the evaporative layer (0 to Ze), to give the
%   depletions Dr and De in FAO-56 terms and the reference reserve R_HYDRUS.
%   This is where the reference plant's state is translated into the quantities
%   the plant model and the controller speak in.
%
%   Inputs:
%     theta_profile  Nx1 end-of-day water content [m3/m3]
%     Ch             HYDRUS configuration
%     Cf             FAO-56 configuration
%     Zr_cm          the day's rooting depth [cm, positive]
%     T_pot_mm       daily potential transpiration [mm/day]; accepted and not
%                    read by the body
%     Dr_prev_mm     previous day's Dr [mm], used as a fallback when the root
%                    zone spans too few nodes to integrate
%     De_prev_mm     previous day's De [mm], same fallback for the
%                    evaporative layer
%
%   Output (struct dep):
%     .Dr_mm             root-zone depletion [mm]
%     .De_mm             evaporative-layer depletion [mm]
%     .R_hydrus_mm       reference reserve, W_actual - W_WP [mm]
%     .theta_mean        mean root-zone water content [m3/m3]
%     .W_actual_mm       water held in the root zone [mm]
%     .W_FC_mm           water at field capacity in the root zone [mm]
%     .TAW_mm            total available water in the root zone [mm]
%     .W_evap_actual_mm  water held in the evaporative layer [mm]
%     .TEW_mm            total evaporable water [mm]
%
%   The root-zone mean comes from hydrus.calc_theta_mean_rz, the simulator's
%   single definition of that integral. The evaporative layer is measured from
%   the FAO-56 air-dry floor, 0.5*theta_WP.
%
%   See also hydrus.calc_theta_mean_rz, sim.run_plant, sim.run_reserve_model,
%   fao.Water_Reserve_FAO56.
global fid_log
if isempty(fid_log); fid_log = 1; end

dep = struct();
dep.R_hydrus_mm = NaN;
F = Cf;

dep.theta_mean  = F.theta_fc;

z_nodes_cm = Ch.perfil.z_nodes;
z_abs_cm = -z_nodes_cm;  % profundidad positiva [cm]

%% ---- Zona radicular: Dr, R_hydrus ----
idx_root = z_abs_cm <= Zr_cm;

if sum(idx_root) < 2
    warning('sim_riego:smallZr', ...
        'Zona radicular muy pequena (Zr = %.1f cm), usando Dr del dia anterior.', Zr_cm);
    dep.Dr_mm = Dr_prev_mm;
else
    % Integracion de theta(z) sobre la zona radicular (definicion unica del
    % simulador; la comparte la calibracion del estimador basado en sensores).
    [dep.theta_mean, W_actual_mm] = hydrus.calc_theta_mean_rz(theta_profile, z_nodes_cm, Zr_cm);

    W_FC_mm = F.theta_fc * Zr_cm * 10;     % [mm]
    W_WP_mm = F.theta_wp * Zr_cm * 10;     % [mm]
    TAW_mm  = W_FC_mm - W_WP_mm;                   % [mm]

    % Reserva hidrica HYDRUS: agua por encima del punto de marchitez
    dep.R_hydrus_mm = W_actual_mm - W_WP_mm;

    % Agotamiento: Dr = W_FC - W_actual, limitado a [0, TAW]
    if W_actual_mm > W_FC_mm
        dep.Dr_mm = 0;
    else
        dep.Dr_mm = W_FC_mm - W_actual_mm;
    end
    dep.Dr_mm = max(0, min(dep.Dr_mm, TAW_mm));

    % Diagnostico
    dep.W_actual_mm = W_actual_mm;
    dep.W_FC_mm     = W_FC_mm;
    dep.TAW_mm      = TAW_mm;

    fprintf(fid_log, '    Zona radicular (Zr = %.1f cm):\n', Zr_cm);
    fprintf(fid_log, '      W_FC     = %.2f mm\n', W_FC_mm);
    fprintf(fid_log, '      W_actual = %.2f mm\n', W_actual_mm);
    fprintf(fid_log, '      TAW      = %.2f mm\n', TAW_mm);
    fprintf(fid_log, '      Dr       = %.2f mm\n', dep.Dr_mm);
end

%% ---- Capa superficial de evaporacion: De ----
Ze_cm = F.Ze_m * 100;
idx_evap = z_abs_cm <= Ze_cm;

if sum(idx_evap) < 2
    warning('sim_riego:smallZe', ...
        'Capa de evaporacion muy pequena (Ze = %.1f cm), usando De del dia anterior.', Ze_cm);
    dep.De_mm = De_prev_mm;
else
    z_evap = z_abs_cm(idx_evap);
    theta_evap = theta_profile(idx_evap);
    W_evap_actual_mm = trapz(z_evap, theta_evap) * 10;

    % FAO-56: capa evaporante entre theta_fc y 0.5*theta_wp
    W_evap_FC_mm  = F.theta_fc * Ze_cm * 10;
    W_evap_min_mm = 0.5 * F.theta_wp * Ze_cm * 10;
    TEW_mm = W_evap_FC_mm - W_evap_min_mm;

    if W_evap_actual_mm > W_evap_FC_mm
        dep.De_mm = 0;
    else
        dep.De_mm = W_evap_FC_mm - W_evap_actual_mm;
    end
    dep.De_mm = max(0, min(dep.De_mm, TEW_mm));

    % Diagnostico
    dep.W_evap_actual_mm = W_evap_actual_mm;
    dep.W_evap_FC_mm     = W_evap_FC_mm;
    dep.TEW_mm           = TEW_mm;

    fprintf(fid_log, '    Capa superficial (Ze = %.1f cm):\n', Ze_cm);
    fprintf(fid_log, '      W_FC     = %.2f mm\n', W_evap_FC_mm);
    fprintf(fid_log, '      W_actual = %.2f mm\n', W_evap_actual_mm);
    fprintf(fid_log, '      TEW      = %.2f mm\n', TEW_mm);
    fprintf(fid_log, '      De       = %.2f mm (%.1f%% de TEW)\n', ...
            dep.De_mm, 100*dep.De_mm/TEW_mm);
end

end
