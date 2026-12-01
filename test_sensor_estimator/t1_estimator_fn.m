% t1_estimator_fn.m - checks the pure soft-sensor function
addpath(fileparts(fileparts(mfilename('fullpath'))));  % raiz del simulador

% Caso identidad: a=1, b=0 -> R = 1000*Zr*(theta_s - theta_wp)
R = fao.estimate_reserve_from_sensors(0.20, 0.30, 0.10, 1.0, 0.0);
assert(abs(R - 30.0) < 1e-9, 't1a: esperado 30 mm, obtenido %.6f', R);

% Caso afin: a=0.9, b=0.02
% theta_bar = 0.9*0.25 + 0.02 = 0.245 ; R = 1000*0.35*(0.245-0.12) = 43.75
R2 = fao.estimate_reserve_from_sensors(0.25, 0.35, 0.12, 0.9, 0.02);
assert(abs(R2 - 43.75) < 1e-9, 't1b: esperado 43.75 mm, obtenido %.6f', R2);

% Sin recorte: reserva negativa permitida
R3 = fao.estimate_reserve_from_sensors(0.08, 0.30, 0.10, 1.0, 0.0);
assert(R3 < 0, 't1c: se esperaba R<0 sin recorte, obtenido %.6f', R3);

% Uso vectorial: serie horaria, cada hora con su propio Zr (la calibracion y
% la evaluacion aplican el mapa a los pares horarios de la temporada).
th = [0.20; 0.25; 0.30];
Zr = [0.30; 0.32; 0.34];
Rv = fao.estimate_reserve_from_sensors(th, Zr, 0.10, 1.0, 0.0);
esperado = 1000 * Zr .* (th - 0.10);
assert(isequal(size(Rv), size(th)), 't1d: la salida no conserva la forma del vector');
assert(max(abs(Rv - esperado)) < 1e-9, 't1e: la evaluacion vectorial no es elemento a elemento');

% --- Plug-in dependiente de Zr: theta_bar = (a + c*Zr)*theta_s + (b + d*Zr) ---

% Con c=d=0 debe reducirse EXACTAMENTE al mapa afin.
for th = [0.15 0.22 0.31]
    for zz = [0.15 0.35]
        R1 = fao.estimate_reserve_from_sensors(th, zz, 0.11, 0.95, 0.012);
        R2 = fao.estimate_reserve_from_sensors_zr(th, zz, 0.11, 0.95, 0.012, 0, 0);
        assert(abs(R1 - R2) < 1e-12, 't1f: con c=d=0 no coincide con el mapa afin');
    end
end

% Caso con dependencia de Zr, calculado a mano:
% theta_bar = (0.9 + 0.2*0.30)*0.25 + (0.01 - 0.02*0.30) = 0.96*0.25 + 0.004 = 0.244
% R = 1000*0.30*(0.244 - 0.10) = 43.2
Rz = fao.estimate_reserve_from_sensors_zr(0.25, 0.30, 0.10, 0.9, 0.01, 0.2, -0.02);
assert(abs(Rz - 43.2) < 1e-9, 't1g: esperado 43.2 mm, obtenido %.6f', Rz);

% Vectorial con Zr variable
thv = [0.20; 0.25];  zrv = [0.20; 0.30];
Rv2 = fao.estimate_reserve_from_sensors_zr(thv, zrv, 0.10, 0.9, 0.01, 0.2, -0.02);
esp2 = 1000*zrv.*((0.9 + 0.2*zrv).*thv + (0.01 - 0.02*zrv) - 0.10);
assert(max(abs(Rv2 - esp2)) < 1e-9, 't1h: evaluacion vectorial incorrecta');

fprintf('T1 PASS\n');
