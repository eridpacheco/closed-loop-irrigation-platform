function v = profile_value_at_depth(profile, z_nodes_cm, depth_cm)
%PROFILE_VALUE_AT_DEPTH  Value of a reference-plant profile at one depth.
%
%   v = hydrus.profile_value_at_depth(profile, z_nodes_cm, depth_cm)
%
%   profile     [nodes x time] water content or pressure head
%   z_nodes_cm  [nodes x 1] node elevations; the sign is immaterial, the
%               function works in positive depth
%   depth_cm    depth below the surface [cm], positive downwards
%
%   Returns v [1 x time], linearly interpolated between the two nearest nodes
%   at every time. A depth outside the simulated profile gives NaN, never an
%   extrapolated value.
%
%   Used by the point measurement model of hydrus.calc_virtual_sensors (a
%   tensiometer cup) and by the full-state source of a controlled variable
%   read at a probe (sim.run_sensing).
%
%   See also hydrus.calc_virtual_sensors, control.variable_spec.

z_abs = abs(z_nodes_cm(:));
[z_abs, idx] = sort(z_abs);
P = profile(idx, :);
v = nan(1, size(P, 2));
if isempty(z_abs) || depth_cm < z_abs(1) || depth_cm > z_abs(end)
    return;
end
for t = 1:size(P, 2)
    v(t) = interp1(z_abs, P(:, t), depth_cm, 'linear');
end
end
