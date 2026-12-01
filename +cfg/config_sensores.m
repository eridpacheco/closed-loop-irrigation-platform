function Cs = config_sensores(Cs)
%CONFIG_SENSORES  Declares the virtual soil-moisture sensors.
%
%   Cs = cfg.config_sensores(Cs)
%
%   Defines Cs.sensors, an array in which each element gives a sensor ID, its
%   installation depth and its vertical sensing range, both in cm and positive
%   downwards from the surface. The reading itself is computed elsewhere:
%   hydrus.calc_virtual_sensors integrates the water content of the
%   reference-plant profile over the window [Depth - Range/2, Depth + Range/2]
%   by the trapezoidal rule, which is how a TDR, FDR or capacitance probe
%   averages over its volume of influence. A window that does not intersect the
%   simulated profile yields NaN, never zero.
%
%   Two optional fields per sensor select what it measures and how; empty or
%   absent means the default, so the sensors below are water-content probes
%   averaged over their window:
%     Type   "theta" (default) | "h", pressure head, as a tensiometer reads it
%     Model  "window" (default for "theta") | "point" (default for "h"): the
%            value at Depth_cm, with Range_cm unused
%   A pressure probe is declared as, for instance,
%     Cs.sensors(12).ID = "T_{12cm}"; Cs.sensors(12).Depth_cm = 12;
%     Cs.sensors(12).Range_cm = []; Cs.sensors(12).Type = "h";
%   None is declared here.
%
%   Sensors 1 to 10 form a diagnostic rake from 5 to 31 cm. Sensor 11,
%   "S_{est}", is the one the soft sensor reads when feedback_mode is
%   "sensor_estimator": 15 cm deep, window [11.5, 18.5] cm, below the 10 cm
%   evaporative layer. The 7 cm window is the probe the research group uses in
%   the field, which measures a cylinder 7 cm in diameter, installed
%   horizontally, so 3.5 cm above and below its axis (stated by the authors).
%   The depth is the middle of the root zone at full development (Zr_max
%   0.30 m), the single-sensor rule of Peters et al. (2013, Washington State
%   University Extension FS083E), and the depth at which Hendrickx et al.
%   (2026, Water Resources Research, doi:10.1029/2025WR041324, p. 6) install
%   sensors horizontally and calibrate them to the 0 to 30 cm layer. A sweep
%   over 6 to 28 cm with this configuration (sweep_sensor_depth.m and
%   analyze_sensor_depth.m, on the three seasons named next) found the
%   best depth moving with the season (17-20 cm in April 2024, 15 cm in
%   November 2023, 12 cm in January 2024) and no depth better than 15 cm in
%   all three.
%
%   See also hydrus.calc_virtual_sensors, fao.estimate_reserve_from_sensors,
%   cfg.pick_estimator_coeffs.

Cs.sensors = struct();

% --- SENSOR 1 ---
Cs.sensors(1).ID       = "S_{5cm}";
Cs.sensors(1).Depth_cm = 5.0;   % Profundidad central de instalacion [cm]
Cs.sensors(1).Range_cm = 7.0;    % Rango de influencia vertical [cm]
                                % (Integra desde Depth - Range/2 hasta Depth + Range/2)
% --- SENSOR 2 ---
Cs.sensors(2).ID       = "S_{8cm}";
Cs.sensors(2).Depth_cm = 8.0;
Cs.sensors(2).Range_cm = 7.0;

% --- SENSOR 3 ---
Cs.sensors(3).ID       = "S_{10cm}";
Cs.sensors(3).Depth_cm = 10.0;
Cs.sensors(3).Range_cm = 7.0;

% --- SENSOR 4 ---
Cs.sensors(4).ID       = "S_{14cm}";
Cs.sensors(4).Depth_cm = 14.0;
Cs.sensors(4).Range_cm = 7.0;
% --- SENSOR 5 ---
Cs.sensors(5).ID       = "S_{17cm}";
Cs.sensors(5).Depth_cm = 17.0;
Cs.sensors(5).Range_cm = 7.0;
% --- SENSOR 6 ---
Cs.sensors(6).ID       = "S_{20cm}";
Cs.sensors(6).Depth_cm = 20.0;
Cs.sensors(6).Range_cm = 7.0;
% --- SENSOR 7 ---
Cs.sensors(7).ID       = "S_{23cm}";
Cs.sensors(7).Depth_cm = 23.0;
Cs.sensors(7).Range_cm = 7.0;
% --- SENSOR 8 ---
Cs.sensors(8).ID       = "S_{25cm}";
Cs.sensors(8).Depth_cm = 25.0;
Cs.sensors(8).Range_cm = 7.0;
% --- SENSOR 9 ---
Cs.sensors(9).ID       = "S_{28cm}";
Cs.sensors(9).Depth_cm = 28.0;
Cs.sensors(9).Range_cm = 7.0;

% --- SENSOR 10 ---
Cs.sensors(10).ID       = "S_{31cm}";
Cs.sensors(10).Depth_cm = 31.0;
Cs.sensors(10).Range_cm = 7.0;

% --- SENSOR DEDICADO DEL ESTIMADOR (feedback_mode="sensor_estimator") ---
% La ventana de 7 cm es la de la sonda que usa el grupo en campo: mide un
% cilindro de 7 cm de diametro, instalada en horizontal (3.5 cm por encima y por
% debajo de su eje; dato de los autores).
% Profundidad 15 cm, ventana [11.5, 18.5] cm, por debajo de la capa evaporante
% (Ze = 10 cm): la mitad de la zona radicular desarrollada (Zr_max 0.30 m), que es
% la regla para una sola sonda de Peters et al. (2013, WSU Extension FS083E), y la
% profundidad a la que Hendrickx et al. (2026, WRR, doi:10.1029/2025WR041324,
% p. 6) instalan las sondas en horizontal, calibradas contra la capa 0-30 cm. El
% barrido de 6 a 28 cm con esta configuracion (sweep_sensor_depth.m y
% analyze_sensor_depth.m, en las tres temporadas que siguen) dio la mejor
% profundidad cambiando con la temporada (17-20 cm en abr-2024, 15 en nov-2023,
% 12 en ene-2024) y ninguna mejor que 15 cm en las tres.
Cs.sensors(11).ID       = "S_{est}";
Cs.sensors(11).Depth_cm = 15.0;
Cs.sensors(11).Range_cm = 7.0;

end
