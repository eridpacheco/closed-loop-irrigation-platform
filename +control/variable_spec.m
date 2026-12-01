function spec = variable_spec(Cs)
%VARIABLE_SPEC  The controlled variable declared for the controller, validated.
%
%   spec = control.variable_spec(Cs)
%
%   Cs.controlador.variable names the quantity the controller regulates:
%     "R"      root-zone water reserve [mm], the default and the variable of
%              every controller shipped
%     "theta"  volumetric water content at the virtual probe
%              Cs.controlador.sensor_id [m3/m3]
%     "h"      pressure head at that probe [cm]; the probe must be declared
%              with Type = "h" (cfg.config_sensores)
%
%   feedback_mode decides where its value comes from each day:
%     "open_loop"         the plant model, which predicts R only
%     "sensor_estimator"  the sensing chain: the soft-sensor reconstruction for
%                         R, the probe reading itself for theta or h
%     "hydrus_state"      the reference plant: its root-zone reserve for R, its
%                         end-of-day profile at the probe depth for theta or h
%
%   Output spec: .name, .units, .source ("plant_model" | "sensor" |
%   "reference_plant"), .sensor_id ("" for R) and .depth_cm (NaN for R).
%
%   Refused, with identifier sim_riego:variable, before any day runs: an
%   unknown name; theta or h in open loop, since the plant model does not
%   predict them; theta or h with "pulse" or "forecast_rh", whose laws are
%   written on the reserve; a probe that is missing or measures another
%   quantity.
%
%   See also sim.run_controller, sim.run_sensing, cfg.config_controlador.

nombre = "R";
if isfield(Cs, 'controlador') && isfield(Cs.controlador, 'variable') && ...
        ~isempty(Cs.controlador.variable)
    nombre = string(Cs.controlador.variable);
end
switch nombre
    case "R";     unidades = "mm";
    case "theta"; unidades = "m3/m3";
    case "h";     unidades = "cm";
    otherwise
        error('sim_riego:variable', ...
            'Variable controlada "%s" no reconocida. Use "R", "theta" o "h".', nombre);
end

modo = "open_loop";
if isfield(Cs, 'feedback_mode'); modo = string(Cs.feedback_mode); end
switch modo
    case "open_loop";        fuente = "plant_model";
    case "sensor_estimator"; fuente = "sensor";
    case "hydrus_state";     fuente = "reference_plant";
    otherwise
        error('sim_riego:variable', 'feedback_mode "%s" no reconocido.', modo);
end

spec = struct('name', nombre, 'units', unidades, 'source', fuente, ...
              'sensor_id', "", 'depth_cm', NaN);
if nombre == "R"
    return;
end

tipo = lower(string(Cs.controlador.tipo));
if any(tipo == ["pulse", "forecast_rh"])
    error('sim_riego:variable', ...
        ['El controlador "%s" esta escrito sobre la reserva: exige ' ...
         'Cs.controlador.variable = "R" (vale "%s").'], tipo, nombre);
end
if modo == "open_loop"
    error('sim_riego:variable', ...
        ['Con feedback_mode = "open_loop" la variable controlada sale del plant ' ...
         'model, que no predice "%s" en una sonda. Use "sensor_estimator" (lectura ' ...
         'de la sonda) o "hydrus_state" (perfil de la planta de referencia).'], nombre);
end
if ~isfield(Cs.controlador, 'sensor_id') || strlength(string(Cs.controlador.sensor_id)) == 0
    error('sim_riego:variable', ...
        'La variable "%s" se lee en una sonda: declare Cs.controlador.sensor_id.', nombre);
end
sid = string(Cs.controlador.sensor_id);
j = [];
if isfield(Cs, 'sensors') && ~isempty(Cs.sensors)
    j = find(string({Cs.sensors.ID}) == sid, 1);
end
if isempty(j)
    error('sim_riego:variable', 'La sonda "%s" no esta declarada en Cs.sensors.', sid);
end
S = Cs.sensors(j);
mide = "theta";
if isfield(S, 'Type') && ~isempty(S.Type); mide = string(S.Type); end
if mide ~= nombre
    error('sim_riego:variable', ...
        'La sonda "%s" mide "%s", no "%s": declare su Type o elija otra.', sid, mide, nombre);
end
spec.sensor_id = sid;
spec.depth_cm  = S.Depth_cm;
end
