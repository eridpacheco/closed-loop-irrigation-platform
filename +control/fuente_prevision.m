function f = fuente_prevision(Cs)
%FUENTE_PREVISION  Where the forecast window of a forecast controller comes from.
%
%   f = control.fuente_prevision(Cs)
%
%   Returns "tigge", the default -- the TIGGE archive read by
%   clima.load_forecast_tigge -- or "oraculo": the OBSERVED season served as a
%   perfect forecast. The oracle is an experimental arm, not a mode of
%   operation. It bounds what a better forecast could give this controller, so
%   that the gap between the two arms is the value of the forecast information.
%
%   What "perfect" means, exactly: the daily totals the controller consumes --
%   rainfall, ET0, u2 and RHmin of days k..k+H-1 -- are the ones the plant will
%   see. Not their hourly shape: the controller spreads them flat over 24 h
%   under both sources. Nor is it the best irrigation with perfect foresight:
%   it is this rule with perfect foresight.
%
%   One rule, one place: cfg.config, sim.load_and_prepare_climate and
%   sim.prepare_daily_forcing all ask here, so they cannot disagree. An unknown
%   value is an error, not a default.
%
%   See also control.usa_prevision, sim.prepare_daily_forcing.

f = "tigge";
if isfield(Cs, 'controlador') && isfield(Cs.controlador, 'fuente_prevision')
    f = lower(string(Cs.controlador.fuente_prevision));
end
assert(ismember(f, ["tigge", "oraculo"]), 'sim_riego:controlador', ...
    'fuente_prevision "%s" no reconocida. Opciones: "tigge", "oraculo".', f);

end
