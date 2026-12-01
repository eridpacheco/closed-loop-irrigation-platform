function [a, b, meta, encontrado] = pick_estimator_coeffs(crop, planting_month)
%PICK_ESTIMATOR_COEFFS  Selects the soft-sensor coefficients for the case.
%
%   [a, b, meta, encontrado] = cfg.pick_estimator_coeffs(crop, planting_month)
%
%   +cfg/sensor_estimator_coeffs.m is an AUTO-GENERATED file holding a LIBRARY
%   of calibrations, one per crop and planting month. This function is the
%   selection logic, written by hand and therefore stable across regenerations
%   of that file.
%
%   Outputs a and b are the affine coefficients that map the sensor reading to
%   the mean root-zone water content, meta is the full calibration record, and
%   encontrado is true only when the set belongs to this crop and month.
%
%   Why the key includes the planting month and not only the crop: the relation
%   between a point sensor reading and the mean root-zone water content depends
%   on the irrigation regime. With many wetting and drying cycles there is
%   signal enough to identify it; under a rainfall-dominated regime, with a wet
%   and uniform profile, there is not. A set fitted under one regime and applied
%   to the other can be worse than not calibrating at all, so the mismatch is
%   reported.
%
%   If no set matches, the first of the library is returned with a warning and
%   encontrado is false: using coefficients from another regime is a legitimate
%   choice in a transfer study, but it has to be explicit. An empty library is
%   an error. A file that holds a single set instead of a library returns the
%   identity (a = 1, b = 0) with a warning instead of aborting, so that
%   calibrate_sensor_estimator.m - which calls cfg.config before it can rewrite
%   the file - can still run and rewrite it.
%
%   See also cfg.sensor_estimator_coeffs, cfg.config,
%   fao.estimate_reserve_from_sensors.

S = cfg.sensor_estimator_coeffs();

% Fichero con un solo juego en lugar de una biblioteca (no devuelve un cell).
% Se cae a la identidad en vez de abortar: asi la propia calibracion, que llama
% a cfg.config antes de poder reescribir el fichero, puede ejecutarse y
% reescribirlo.
if ~iscell(S)
    warning('sim_riego:estimador', ...
        ['+cfg/sensor_estimator_coeffs.m esta en el formato antiguo (un solo ' ...
         'juego). Se usa la identidad (a=1, b=0) hasta que se ejecute ' ...
         'calibrate_sensor_estimator.m, que lo migra a biblioteca.']);
    a = 1.0;
    b = 0.0;
    meta = struct('season', 'sin calibrar (fichero en formato antiguo)', ...
                  'crop', "", 'planting_month', NaN);
    encontrado = false;
    return;
end

if isempty(S)
    error('sim_riego:estimador', ...
        ['La biblioteca de coeficientes esta vacia. Ejecute ' ...
         'calibrate_sensor_estimator.m.']);
end

claves = strings(numel(S), 1);
idx = [];
for i = 1:numel(S)
    claves(i) = sprintf('%s/mes %d', S{i}.crop, S{i}.planting_month);
    if string(S{i}.crop) == string(crop) && S{i}.planting_month == planting_month
        idx = i;
        break;
    end
end

encontrado = ~isempty(idx);
if ~encontrado
    idx = 1;
    warning('sim_riego:estimador', ...
        ['No hay coeficientes calibrados para %s con siembra en el mes %d. ' ...
         'Se usan los de %s: los coeficientes NO son transferibles entre ' ...
         'regimenes de riego. Disponibles: %s.'], ...
        string(crop), planting_month, claves(1), ...
        char(strjoin(claves, ', ')));
end

meta = S{idx};
a    = meta.a;
b    = meta.b;

end
