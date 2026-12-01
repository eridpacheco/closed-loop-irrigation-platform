function R_h = calc_reserve_hourly(theta_hourly, Ch, Cf, Zr_m_h)
%CALC_RESERVE_HOURLY  Reference-plant reserve at the end of each hour of the day.
%
%   R_h = hydrus.calc_reserve_hourly(theta_hourly, Ch, Cf, Zr_m_h)
%
%   Inputs:
%     theta_hourly  [nodes x 24] water-content profiles at the END of each hour,
%                   as sim.run_plant leaves them in day.theta_hourly
%     Ch            HYDRUS configuration (node elevations in Ch.perfil.z_nodes)
%     Cf            FAO-56 configuration (theta_wp)
%     Zr_m_h        [24 x 1] rooting depth of each hour [m]
%
%   Output:
%     R_h  [24 x 1] reserve R_HYDRUS = W_actual - W_WP [mm] of each hourly
%          profile over its own rooting depth; NaN in an hour whose root zone
%          spans fewer than two nodes, and NaN(24,1) when the day has no
%          24 hourly profiles
%
%   Same integral and same arithmetic as hydrus.calc_depletions, which gives
%   the end-of-day value: hydrus.calc_theta_mean_rz over [0, Zr] and
%   W_WP = theta_wp * Zr_cm * 10. The last column of theta_hourly is the
%   end-of-day profile (hydrus.prepare_next_day takes the same last time level
%   of Nod_Inf.out), so R_h(24) equals the day's R_HYDRUS bit for bit.
%
%   It is the hourly series that the controller receives under
%   feedback_mode = "hydrus_state" (ctx.horario.R_hydrus, sim.run_controller);
%   it is computed and archived in every mode (results.horario.R_hydrus).
%
%   See also hydrus.calc_depletions, hydrus.calc_theta_mean_rz, sim.run_plant.

R_h = nan(24, 1);
if isempty(theta_hourly) || size(theta_hourly, 2) ~= 24 || numel(Zr_m_h) ~= 24
    return;
end
for j = 1:24
    % Misma expresion que sim.run_plant/hydrus.calc_depletions para el cierre:
    % Zr en cm como Zr_m*100, W_WP = theta_wp*Zr_cm*10.
    Zr_cm = Zr_m_h(j) * 100;
    [~, W_actual_mm] = hydrus.calc_theta_mean_rz(theta_hourly(:, j), Ch.perfil.z_nodes, Zr_cm);
    if isnan(W_actual_mm); continue; end
    W_WP_mm = Cf.theta_wp * Zr_cm * 10;
    R_h(j)  = W_actual_mm - W_WP_mm;
end
end
