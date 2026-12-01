function tf = usa_prevision(Cs)
%USA_PREVISION  Does this controller need the forecast window?
%
%   tf = control.usa_prevision(Cs)
%
%   The single place where the forecast-consuming controllers are registered.
%   sim.load_and_prepare_climate asks here whether to read the forecast
%   archive, sim.prepare_daily_forcing whether to assemble the day's window,
%   sim.init_results whether to preallocate the archived plan, and cfg.config
%   whether to resolve the forecast file.
%
%   One list in one place, because a literal comparison of the controller name
%   in each of those sites fails silently: a forecast controller under another
%   name would receive an empty window and decide a whole season without a
%   forecast and without a warning.
%
%   Adding a forecast controller means adding its name HERE as well as to
%   control.compute_daily_irrigation_mm.
%
%   See also control.fuente_prevision, control.compute_daily_irrigation_mm,
%   clima.load_forecast_tigge, sim.prepare_daily_forcing.

CON_PREVISION = "forecast_rh";

tf = ismember(lower(string(Cs.controlador.tipo)), CON_PREVISION);

end
