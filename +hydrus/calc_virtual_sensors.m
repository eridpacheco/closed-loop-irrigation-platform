function sensor_data = calc_virtual_sensors(Cs, theta_matrix, z_nodes_cm, h_matrix)
% CALC_VIRTUAL_SENSORS  Hourly series of the virtual sensors.
%
%   sensor_data = hydrus.calc_virtual_sensors(Cs, theta_matrix, z_nodes_cm)
%   sensor_data = hydrus.calc_virtual_sensors(Cs, theta_matrix, z_nodes_cm, h_matrix)
%
% Each sensor declares WHAT it measures and HOW, AT EVERY TIME STEP:
%
%   Type   "theta" (default)  volumetric water content, from theta_matrix
%          "h"                pressure head [cm], from h_matrix
%   Model  "window"           average over [Depth - Range/2, Depth + Range/2],
%                             clamped to the simulated domain, by the
%                             trapezoidal rule with the value interpolated at
%                             both edges: how a TDR, FDR or capacitance probe
%                             averages over its sensing volume. Default for
%                             "theta".
%          "point"            value at Depth, interpolated between the two
%                             nearest nodes; Range is not used. How a
%                             tensiometer cup is represented. Default for "h".
%
% Another measurement model - a depth-weighting kernel, for instance - is one
% more case in the dispatch below and in local_tipo_modelo.
%
% Inputs:
%   Cs            simulation configuration; needs Cs.sensors
%   theta_matrix  [nodes x time] water content
%   z_nodes_cm    [nodes x 1] node elevations; the sign is immaterial, the
%                 function works in positive depth
%   h_matrix      [nodes x time] pressure head [cm]. Optional: without it a
%                 pressure sensor reads NaN
%
% Output:
%   sensor_data  struct array, one element per configured sensor, with .ID,
%                .Depth and .values, a [1 x time] vector of readings
%
% Values that cannot be computed are NaN, NEVER zero: downstream, zero is a
% valid water content and would produce a hugely negative reserve, since only
% NaN is discarded, leaving the controller irrigating every day with nothing to
% warn anyone. A sensor that does not intersect the profile warns and returns
% NaN.
%
%   See also cfg.config_sensores, sim.run_sensing,
%   hydrus.profile_value_at_depth, fao.estimate_reserve_from_sensors.

    if nargin < 4; h_matrix = []; end
    if ~isfield(Cs, 'sensors') || isempty(Cs.sensors)
        sensor_data = [];
        return;
    end

    % --- 1. Preparación de Geometría ---
    z_nodes_cm = z_nodes_cm(:);

    % Trabajamos con profundidad ABSOLUTA POSITIVA (0, 10, 20...)
    % para evitar confusiones con los signos de HYDRUS.
    z_abs = abs(z_nodes_cm);

    % Ordenar nodos por profundidad (necesario para interpolación)
    [z_abs, sort_idx] = sort(z_abs);

    % Reordenar las matrices para que coincidan con z ordenado [Nodos x Tiempo]
    theta_sorted = theta_matrix(sort_idx, :);
    if isempty(h_matrix); h_sorted = []; else; h_sorted = h_matrix(sort_idx, :); end

    [~, n_times] = size(theta_sorted);

    % Límites físicos del perfil simulado
    z_profile_top = min(z_abs);
    z_profile_bot = max(z_abs);

    % Inicializar estructura de salida (NaN, nunca cero: ver la cabecera).
    n_sensors = length(Cs.sensors);
    sensor_data = repmat(struct('ID', '', 'Depth', 0, 'values', nan(1, n_times)), n_sensors, 1);

    % --- 2. Cálculo por Sensor ---
    for s = 1:n_sensors
        S = Cs.sensors(s);
        [magnitud, modelo] = local_tipo_modelo(S);

        if magnitud == "h"
            perfil_sorted = h_sorted;
        else
            perfil_sorted = theta_sorted;
        end

        switch modelo
            case "window"
                if ~isfield(S, 'Depth_cm') || ~isfield(S, 'Range_cm') || isempty(S.Depth_cm) || isempty(S.Range_cm)
                    sensor_data(s).ID = "";
                    sensor_data(s).Depth = NaN;
                    sensor_data(s).values = nan(1, n_times);
                    continue;
                end
                sensor_data(s).ID = S.ID;
                sensor_data(s).Depth = S.Depth_cm;
                if isempty(perfil_sorted)
                    local_sin_perfil(S, magnitud);
                    continue;
                end
                sensor_data(s).values = local_ventana(S, z_abs, perfil_sorted, ...
                    z_profile_top, z_profile_bot, n_times);

            case "point"
                if ~isfield(S, 'Depth_cm') || isempty(S.Depth_cm)
                    sensor_data(s).ID = "";
                    sensor_data(s).Depth = NaN;
                    sensor_data(s).values = nan(1, n_times);
                    continue;
                end
                sensor_data(s).ID = S.ID;
                sensor_data(s).Depth = S.Depth_cm;
                if isempty(perfil_sorted)
                    local_sin_perfil(S, magnitud);
                    continue;
                end
                sensor_data(s).values = hydrus.profile_value_at_depth(perfil_sorted, z_abs, S.Depth_cm);
                if all(isnan(sensor_data(s).values))
                    warning('sim_riego:sensores', ...
                        'El sensor "%s" (%.1f cm) queda fuera del perfil simulado: no produce lectura.', ...
                        string(S.ID), S.Depth_cm);
                end
        end
    end
end


function valores = local_ventana(S, z_abs, perfil_sorted, z_profile_top, z_profile_bot, n_times)
%LOCAL_VENTANA  Window model: the unweighted average over the sensing volume.
    valores = nan(1, n_times);

    % Definir ventana de integración [Z_top, Z_bot]
    z_sens_top = S.Depth_cm - (S.Range_cm / 2);
    z_sens_bot = S.Depth_cm + (S.Range_cm / 2);

    % CLAMP: Ajustar a límites del dominio simulado
    z_sens_top = max(z_sens_top, z_profile_top);
    z_sens_bot = min(z_sens_bot, z_profile_bot);

    height_eff = z_sens_bot - z_sens_top;

    if height_eff < 1e-4
        % Sensor fuera del dominio simulado o ventana colapsada: sin lectura
        % (NaN), no cero. Aguas abajo, NaN se descarta; un cero se creeria.
        warning('sim_riego:sensores', ...
            ['El sensor "%s" (%.1f cm, ventana %.1f cm) no intersecta el ' ...
             'perfil simulado: no produce lectura.'], ...
            string(S.ID), S.Depth_cm, S.Range_cm);
        return;
    end

    % Encontrar nodos que caen ESTRICTAMENTE dentro del sensor
    mask_inner = (z_abs > z_sens_top) & (z_abs < z_sens_bot);
    z_inner = z_abs(mask_inner);

    % --- Bucle temporal (Hora a Hora) ---
    for t = 1:n_times
        perfil_t = perfil_sorted(:, t); % Perfil en el instante t

        % Valores en nodos interiores
        valor_inner = perfil_t(mask_inner);

        % Interpolar valores exactos en los bordes del sensor
        % (Crucial si el borde del sensor cae entre dos nodos)
        valor_top = interp1(z_abs, perfil_t, z_sens_top, 'linear');
        valor_bot = interp1(z_abs, perfil_t, z_sens_bot, 'linear');

        % Construir vectores para integración
        z_integ     = [z_sens_top; z_inner; z_sens_bot];
        valor_integ = [valor_top; valor_inner; valor_bot];

        % Asegurar orden para trapz
        [z_integ, idx_int] = sort(z_integ);
        valor_integ = valor_integ(idx_int);

        % Integrar sobre la ventana y promediar por su altura efectiva
        valores(t) = trapz(z_integ, valor_integ) / height_eff;
    end
end


function [magnitud, modelo] = local_tipo_modelo(S)
%LOCAL_TIPO_MODELO  What a sensor measures and with which model, validated.
    magnitud = "theta";
    if isfield(S, 'Type') && ~isempty(S.Type); magnitud = string(S.Type); end
    if ~any(magnitud == ["theta", "h"])
        error('sim_riego:sensores', ...
            'Sensor "%s": Type "%s" no reconocido. Use "theta" o "h".', string(S.ID), magnitud);
    end
    if magnitud == "theta"; modelo = "window"; else; modelo = "point"; end
    if isfield(S, 'Model') && ~isempty(S.Model); modelo = string(S.Model); end
    if ~any(modelo == ["window", "point"])
        error('sim_riego:sensores', ...
            ['Sensor "%s": Model "%s" no reconocido. Use "window" o "point"; otro ' ...
             'modelo de medicion se anade como un case en hydrus.calc_virtual_sensors.'], ...
            string(S.ID), modelo);
    end
end


function local_sin_perfil(S, magnitud)
%LOCAL_SIN_PERFIL  Warns that the quantity a sensor measures was not supplied.
    warning('sim_riego:sensores', ...
        'El sensor "%s" mide "%s" y no se ha recibido ese perfil: no produce lectura.', ...
        string(S.ID), magnitud);
end
