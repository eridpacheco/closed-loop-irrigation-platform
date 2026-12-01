function R_hat_mm = estimate_reserve_from_sensors_zr(theta_sensor, Zr_m, theta_wp, a, b, c, d)
%ESTIMATE_RESERVE_FROM_SENSORS_ZR  Soft sensor with a rooting-depth dependent map.
%
%   R_hat_mm = fao.estimate_reserve_from_sensors_zr(theta_sensor, Zr_m, ...
%                                                   theta_wp, a, b, c, d)
%
%   Variant of the soft sensor in which the representativeness map depends on
%   rooting depth:
%
%     1) theta_bar = (a + c*Zr_m) * theta_sensor + (b + d*Zr_m)
%     2) R         = 1000 * Zr_m * (theta_bar - theta_wp)
%
%   Why. The sensor sits at a FIXED depth while the root zone GROWS through the
%   cycle: early on the probe covers almost the whole root zone, and by the end
%   only its upper part. A constant-coefficient map averages two geometrically
%   different situations, and its error grows with Zr. Here the slope and the
%   offset of the map vary linearly with Zr, which recovers that dependence
%   without leaving least squares behind: the model is still LINEAR IN THE
%   PARAMETERS (a, b, c, d), with regressors
%   [theta_sensor, 1, Zr*theta_sensor, Zr].
%
%   With c = d = 0 it reduces exactly to fao.estimate_reserve_from_sensors.
%   With d = 0 alone it is the map M5, "affine_zr_slope", in which only the
%   slope depends on Zr: sim.run_reserve_model calls this function that way.
%
%   theta_sensor  water content read by the virtual sensor [m3/m3]
%   Zr_m          rooting depth [m]
%   theta_wp      water content at wilting point [m3/m3]
%   a, b          the part independent of Zr (a dimensionless, b in m3/m3)
%   c, d          the dependence on Zr (c in 1/m, d in m3/m3 per m)
%
%   Works element by element: scalars for the end of day, or vectors of the
%   same length for the hourly series, each hour with its own Zr.
%
%   R_hat_mm is NOT clipped: it is an estimated state, not a physical water
%   content, symmetrically with the full-state branch.
%
%   See also fao.estimate_reserve_from_sensors, fao.estimator_scores,
%   sim.run_reserve_model.

theta_bar = (a + c .* Zr_m) .* theta_sensor + (b + d .* Zr_m);
R_hat_mm  = 1000 * Zr_m .* (theta_bar - theta_wp);

end
