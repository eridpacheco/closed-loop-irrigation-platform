function sensor_data = fixture_window_sensors(Cs, theta_matrix, z_nodes_cm)
%FIXTURE_WINDOW_SENSORS  Frozen reference implementation of the window model, for t1 only.
%
%   sensor_data = fixture_window_sensors(Cs, theta_matrix, z_nodes_cm)
%
%   A self-contained implementation of the window measurement model of
%   hydrus.calc_virtual_sensors (the trapezoidal average of theta over
%   [Depth_cm - Range_cm/2, Depth_cm + Range_cm/2], with the window ends
%   interpolated), written before that function dispatched several models,
%   with its comments removed. t1_modelos_medicion.m checks that the window
%   branch of hydrus.calc_virtual_sensors gives exactly what this gives. It is
%   not part of the platform and nothing else calls it.
    if ~isfield(Cs, 'sensors') || isempty(Cs.sensors)
        sensor_data = [];
        return;
    end

    z_nodes_cm = z_nodes_cm(:);

    z_abs = abs(z_nodes_cm);

    [z_abs, sort_idx] = sort(z_abs);

    theta_sorted = theta_matrix(sort_idx, :);

    [n_nodes, n_times] = size(theta_sorted);

    z_profile_top = min(z_abs);
    z_profile_bot = max(z_abs);

    n_sensors = length(Cs.sensors);
    sensor_data = repmat(struct('ID', '', 'Depth', 0, 'values', nan(1, n_times)), n_sensors, 1);

    for s = 1:n_sensors
        S = Cs.sensors(s);
        if ~isfield(S, 'Depth_cm') || ~isfield(S, 'Range_cm') || isempty(S.Depth_cm) || isempty(S.Range_cm)
            sensor_data(s).ID = "";
            sensor_data(s).Depth = NaN;
            sensor_data(s).values = nan(1, n_times);
            continue;
        end
        z_sens_top = S.Depth_cm - (S.Range_cm / 2);
        z_sens_bot = S.Depth_cm + (S.Range_cm / 2);

        z_sens_top = max(z_sens_top, z_profile_top);
        z_sens_bot = min(z_sens_bot, z_profile_bot);

        height_eff = z_sens_bot - z_sens_top;
        sensor_data(s).ID = S.ID;
        sensor_data(s).Depth = S.Depth_cm;

        if height_eff < 1e-4
            warning('sim_riego:sensores', ...
                ['El sensor "%s" (%.1f cm, ventana %.1f cm) no intersecta el ' ...
                 'perfil simulado: no produce lectura.'], ...
                string(S.ID), S.Depth_cm, S.Range_cm);
            sensor_data(s).values = nan(1, n_times);
            continue;
        end

        mask_inner = (z_abs > z_sens_top) & (z_abs < z_sens_bot);
        z_inner = z_abs(mask_inner);

        for t = 1:n_times
            theta_t = theta_sorted(:, t);

            theta_inner = theta_t(mask_inner);

            theta_top_val = interp1(z_abs, theta_t, z_sens_top, 'linear');
            theta_bot_val = interp1(z_abs, theta_t, z_sens_bot, 'linear');

            z_integ     = [z_sens_top; z_inner; z_sens_bot];
            theta_integ = [theta_top_val; theta_inner; theta_bot_val];

            [z_integ, idx_int] = sort(z_integ);
            theta_integ = theta_integ(idx_int);

            water_content_cm = trapz(z_integ, theta_integ);

            sensor_data(s).values(t) = water_content_cm / height_eff;
        end
    end
end

