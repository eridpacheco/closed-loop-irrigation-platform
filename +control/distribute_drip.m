function irrig = distribute_drip(dose_mm, Cs)
%DISTRIBUTE_DRIP  Spreads a dose [mm] over a 24x1 hourly vector.
%
%   irrig = control.distribute_drip(dose_mm, Cs)
%
%   Full hours at the drip system's nominal rate
%   caudal_gotero_lts / area_planta_m2, starting at Cs.riego.hora_inicio, then
%   a partial final hour. A dose that needs more hours than the day has left is
%   truncated, and irrig.total_mm reports what was really distributed rather
%   than what was asked for: reporting the requested dose would make the
%   accounted water differ from the applied water.
%
%   Output irrig:
%     .hourly      24x1 irrigation rate [mm/h]
%     .total_mm    water actually distributed [mm]
%     .duration_h  hours with irrigation active
%
%   It is a function of its own, and not a local function of the dispatcher,
%   so that the dispatcher and control.controller_forecast_rh shape the dose
%   with the SAME code: the controller simulates the day with this hourly
%   profile before choosing the dose, and the plant must receive exactly that
%   profile.
%
%   A partial final hour below 1e-4 mm is discarded, so the applied depth can
%   fall short of the dose by that much.
%
%   See also control.compute_daily_irrigation_mm, control.controller_forecast_rh.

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

% El total reportado es el agua REALMENTE distribuida. Si la dosis excede las
% horas que quedan de dia, el bucle de arriba la trunca; reportar dose_mm haria
% que el agua contabilizada no fuese la aplicada.
irrig.total_mm = sum(irrig.hourly);

end
