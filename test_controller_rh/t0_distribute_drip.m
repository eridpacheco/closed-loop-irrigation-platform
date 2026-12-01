%% T0 - control.distribute_drip reproduce un reparto de referencia congelado
%
%  control.distribute_drip es fichero propio para que el despachador
%  (control.compute_daily_irrigation_mm) y control.controller_forecast_rh
%  repartan el riego con la MISMA funcion. Esta prueba la compara con una
%  copia congelada del reparto (local_vieja, abajo) sobre una rejilla de dosis
%  que incluye los bordes: cero, la hora parcial descartada por debajo de
%  1e-4 mm, multiplos exactos de la intensidad y dosis que no caben en el dia.
%
%  Sin HYDRUS y sin clima: cuesta milisegundos.
%
%  Ejecutar desde la raiz:  run('test_controller_rh/t0_distribute_drip')

root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

Cs = struct();
Cs.riego.caudal_gotero_lts = 2.0;
Cs.riego.area_planta_m2    = 0.5;

rng(20260917);
dosis = [0, 1e-5, 1e-4, 0.5, 1, 3.99, 4, 4.0001, 7.3, 16, 63.9, 64, 65, 100, 200, ...
         80*rand(1, 200)];

n = 0;
for hora = [0 8 23]
    Cs.riego.hora_inicio = hora;
    for D = dosis
        nueva = control.distribute_drip(D, Cs);
        vieja = local_vieja(D, Cs);
        assert(isequal(nueva.hourly, vieja.hourly) && ...
               isequal(nueva.total_mm, vieja.total_mm) && ...
               isequal(nueva.duration_h, vieja.duration_h), ...
            't0: distribute_drip difiere de la local con D = %.6g mm y hora %d.', D, hora);
        n = n + 1;
    end
end

fprintf('T0 PASS (%d dosis x hora de inicio, identicas bit a bit)\n', n);


function irrig = local_vieja(dose_mm, Cs)
% Copia congelada del reparto horario del goteo, escrita aparte para comparar.
irrig = struct();
irrig.hourly = zeros(24, 1);

if dose_mm <= 0
    irrig.total_mm   = 0;
    irrig.duration_h = 0;
    return;
end

caudal_lts = Cs.riego.caudal_gotero_lts;
area_m2    = Cs.riego.area_planta_m2;
intensidad_nominal = caudal_lts / area_m2;   % [mm/h]

hora_inicio_idx = Cs.riego.hora_inicio + 1;  % MATLAB base-1
n_horas_full = floor(dose_mm / intensidad_nominal);
remanente_mm = mod(dose_mm, intensidad_nominal);

current_idx = hora_inicio_idx;
for h = 1:n_horas_full
    if current_idx <= 24
        irrig.hourly(current_idx) = intensidad_nominal;
        current_idx = current_idx + 1;
    end
end

if remanente_mm > 1e-4 && current_idx <= 24
    irrig.hourly(current_idx) = remanente_mm;
    irrig.duration_h = n_horas_full + 1;
else
    irrig.duration_h = n_horas_full;
end

irrig.total_mm = sum(irrig.hourly);
end
