function R_hat_mm = estimate_reserve_from_sensors(theta_sensor, Zr_m, theta_wp, a, b)
%ESTIMATE_RESERVE_FROM_SENSORS  Root-zone reserve reconstructed from one probe.
%
%   R_hat_mm = fao.estimate_reserve_from_sensors(theta_sensor, Zr_m, ...
%                                                theta_wp, a, b)
%
%   The data-driven soft sensor of the feedback-reconstruction slot. It
%   rebuilds the root-zone reserve R_est [mm] from a SINGLE point reading of
%   water content, in two steps:
%     1) representativeness map:  theta_bar = a*theta_sensor + b
%     2) FAO-56 reserve form:     R = 1000 * Zr_m * (theta_bar - theta_wp)
%
%   theta_sensor  water content read by the virtual sensor [m3/m3]
%   Zr_m          rooting depth [m]
%   theta_wp      water content at wilting point [m3/m3]
%   a, b          calibrated affine coefficients (a dimensionless, b in m3/m3)
%
%   Works element by element: theta_sensor and Zr_m may be scalars, one
%   end-of-day value, or vectors of the same length, the hourly series of the
%   day with each hour's own rooting depth.
%
%   R_hat_mm is NOT clipped, so it may fall below zero or above TAW: it is an
%   estimated state, not a physical water content, symmetrically with the
%   full-state branch.
%
%   See also fao.estimate_reserve_from_sensors_zr, fao.estimator_scores,
%   sim.run_reserve_model, cfg.pick_estimator_coeffs.

theta_bar = a * theta_sensor + b;
R_hat_mm  = 1000 * Zr_m .* (theta_bar - theta_wp);
end
