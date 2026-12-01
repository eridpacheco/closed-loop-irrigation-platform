function Ie_mm = controller_pulse(R_prev_mm, R_RAW_mm, R_fc_mm, Cs)
%CONTROLLER_PULSE  Threshold controller: irrigate when the reserve drops below R_RAW.
%
%   Ie_mm = control.controller_pulse(R_prev_mm, R_RAW_mm, R_fc_mm, Cs)
%
%   Irrigates only when the controlled variable at the start of the day is
%   below the stress threshold. The dose then refills a fraction of the gap to
%   field capacity:
%
%       Ie = f_rep * (R_fc - R_prev)   if R_prev < R_RAW,   0 otherwise
%
%   R_RAW is the set-point of the day, which sim.prepare_daily_forcing builds
%   with the evapotranspiration of the previous day: the controller decides at
%   the start of the day, before that day's is known.
%
%   f_rep is Cs.controlador.reposicion_factor, and 1 when the field is absent,
%   which is full refill to field capacity. Partial refill (f_rep below 1) is a
%   different operating point, not a smaller version of the same one.
%
%   The dose returned here is what the controller asks for. What the drip
%   system can actually deliver in the hours left in the day is decided in
%   control.compute_daily_irrigation_mm.
%
%   See also control.compute_daily_irrigation_mm.

if R_prev_mm < R_RAW_mm
    if isfield(Cs.controlador, 'reposicion_factor')
        factor = Cs.controlador.reposicion_factor;
    else
        factor = 1;
    end
    Ie_mm = factor * (R_fc_mm - R_prev_mm);
else
    Ie_mm = 0.0;
end

end
