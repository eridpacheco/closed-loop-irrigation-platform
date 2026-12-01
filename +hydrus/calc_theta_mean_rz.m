function [theta_mean, W_mm] = calc_theta_mean_rz(theta_profile, z_nodes_cm, Zr_cm)
%CALC_THETA_MEAN_RZ  Mean root-zone water content, by integrating theta(z).
%
%   [theta_mean, W_mm] = hydrus.calc_theta_mean_rz(theta_profile, ...
%                                                  z_nodes_cm, Zr_cm)
%
%   Integrates the reference plant's water-content profile from the surface
%   down to the rooting depth and returns the mean water content and the
%   equivalent depth of water.
%
%   Inputs:
%     theta_profile  Nx1 profile of water content [m3/m3]
%     z_nodes_cm     Nx1 node elevations, NEGATIVE downwards, HYDRUS convention
%                    with z = 0 at the surface
%     Zr_cm          rooting depth [cm, positive]
%
%   Outputs:
%     theta_mean  mean water content over the root zone [m3/m3]; NaN when the
%                 root zone does not span at least two nodes
%     W_mm        depth of water held in the root zone [mm]
%
%   This is the simulator's SINGLE definition of the root-zone mean. Both
%   hydrus.calc_depletions, for the daily reference from the end-of-day
%   profile, and the soft-sensor calibration, for the hourly reference, go
%   through it. Change the integration rule here and it changes in both places
%   at once.
%
%   The profile is integrated by the trapezoidal rule, with theta interpolated
%   at Zr when no node falls exactly on the boundary.
%
%   See also hydrus.calc_depletions, sim.collect_estimator_pairs,
%   hydrus.calc_virtual_sensors.

theta_profile = theta_profile(:);
z_abs_cm      = -z_nodes_cm(:);        % profundidad positiva [cm]

idx_root = z_abs_cm <= Zr_cm;

if sum(idx_root) < 2
    theta_mean = NaN;
    W_mm       = NaN;
    return;
end

z_root     = z_abs_cm(idx_root);
theta_root = theta_profile(idx_root);

% Interpolar theta en Zr si el ultimo nodo no cae exactamente en la frontera
if z_root(end) < Zr_cm
    theta_zr   = interp1(z_abs_cm, theta_profile, Zr_cm, 'linear', 'extrap');
    z_root     = [z_root; Zr_cm];
    theta_root = [theta_root; theta_zr];
end

% W = integral(theta dz) [cm * m3/m3] -> [mm] (x10)
W_mm       = trapz(z_root, theta_root) * 10;
theta_mean = W_mm / (Zr_cm * 10);

end
