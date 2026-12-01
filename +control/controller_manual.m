function Ie_mm = controller_manual(day_idx, Cs)
%CONTROLLER_MANUAL  Fixed schedule: a set volume every few days, open loop.
%
%   Ie_mm = control.controller_manual(day_idx, Cs)
%
%   Applies Cs.controlador.manual.cantidad_litros every
%   Cs.controlador.manual.frecuencia_dias days, starting on day 1, and nothing
%   in between. The volume is converted to a depth over the area assigned to
%   each plant, Cs.riego.area_planta_m2, using 1 L/m2 = 1 mm.
%
%   It reads no plant state, so it is the open-loop reference against which the
%   feedback controllers are compared. Returns zero if the manual block is
%   missing or if either parameter is not positive.
%
%   See also control.compute_daily_irrigation_mm, control.controller_pulse.

if ~isfield(Cs.controlador, 'manual')
    Ie_mm = 0.0;
    return;
end

cada_x_dias = Cs.controlador.manual.frecuencia_dias;
volumen_litros = Cs.controlador.manual.cantidad_litros;

if cada_x_dias <= 0 || volumen_litros <= 0
    Ie_mm = 0.0;
    return;
end

if mod(day_idx - 1, cada_x_dias) == 0
    area_m2 = Cs.riego.area_planta_m2;
    Ie_mm = volumen_litros / area_m2; % 1 L/m² = 1 mm
else
    Ie_mm = 0.0;
end

end
