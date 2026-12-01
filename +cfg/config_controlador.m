function Cs = config_controlador(Cs, controlador)
%CONFIG_CONTROLADOR  Controller parameters and irrigation-system hardware.
%
%   Cs = cfg.config_controlador(Cs, controlador)
%
%   Fills Cs.controlador with the parameters of the requested controller and
%   Cs.riego with the physical irrigation system, which is shared by all of
%   them. Called from cfg.config; an unrecognised name raises an error.
%
%   Controllers:
%     "pulse"     threshold controller. Irrigates when the reserve falls below
%                 R_RAW and refills a fraction reposicion_factor of the
%                 depletion. raw_mode selects how R_RAW is derived:
%                 "fao56_p" from the FAO-56 depletion fraction p, or
%                 "theta_P2H" from the Feddes P2 head interpolated between P2H
%                 and P2L according to potential transpiration. Both take the
%                 evapotranspiration of the PREVIOUS day, the last one known
%                 when the controller decides at the start of the day: p of
%                 day k-1 (p_base on day 1) or its potential transpiration
%                 (P2H on day 1). See sim.prepare_daily_forcing.
%
%                 R_RAW here is the controller's SET-POINT, not the plant model's
%                 stress onset: fao.Water_Reserve_FAO56 keeps its own
%                 R_RAW = (1 - p) TAW for Ks whatever raw_mode says, because
%                 that is FAO-56's Eq. 84 and not a knob. Which set-point is
%                 coherent depends on where the controlled variable comes from:
%                 "theta_P2H" matches feedback_mode = "hydrus_state", whose
%                 state is HYDRUS's reserve and whose stress IS Feddes;
%                 "fao56_p" matches "open_loop" and "sensor_estimator", whose
%                 state is the FAO reserve. See fao.feddes_stress_theta for the
%                 limitation that matters: Feddes acts pointwise on h(z) and
%                 this threshold is applied to the root-zone MEAN.
%     "manual"    fixed schedule: cantidad_litros every frecuencia_dias.
%     "custom"    the user prescribes the irrigation depth per day or per hour;
%                 there is no decision logic, the schedule is applied as given.
%     "forecast_rh" threshold controller with a forecast set-point, a trigger
%                 one day ahead and a rainfall credit computed with the plant
%                 model itself over horizonte_dias days of forecast (3 by
%                 default; the archive reaches 240 h of lead time). Same
%                 reposicion_factor as "pulse". disparo = "apertura" and
%                 credito_lluvia = "ninguno" reduce it to the law of "pulse"
%                 with the forecast set-point, which is how its plumbing is
%                 verified; fuente_prevision = "oraculo" serves
%                 the observed weather as forecast. See
%                 control.controller_forecast_rh and
%                 docs/forecast_rh_controller.md.
%
%   Cs.controlador.variable ("R" | "theta" | "h") and sensor_id name the
%   controlled variable; "R" by default. See control.variable_spec.
%
%   Cs.riego describes the hardware: nominal emitter flow rate, area per plant,
%   start hour, application type ("goteo" or "aspersion") and whether water is
%   applied below the canopy, which decides how Ke responds to canopy cover.
%   The start hour is asserted to be an integer in 0 to 23: an out-of-range
%   value would silently index past the 24 h vector and the season would run
%   without a single irrigation and without a warning.
%
%   See also cfg.config, control.compute_daily_irrigation_mm,
%   control.controller_pulse, control.controller_forecast_rh.
if strcmp(lower(string(controlador)), "pulse")
    Cs.controlador.reposicion_factor = 1;                 % Factor de reposicion sobre Dr cuando se activa riego
    Cs.controlador.tipo    = "pulse";                       % Tipo de controlador: pulsos por umbral de reserva

    % Modo de calculo de R_RAW para decidir cuando regar:
    %   "fao56_p"  -> R_RAW = (1 - p) . TAW   (basado en coef. de agotamiento p, FAO-56)
    %   "theta_P2H"-> R_RAW = 1000.(theta(P2) - theta_WP).Zr  (P2 interpolado entre P2H y P2L segun Tp, Feddes+VG)
    % p y Tp son las del dia ANTERIOR (dia 1: p_base y P2H): la ET del dia que se
    % decide no se conoce al decidir (sim.prepare_daily_forcing).
    Cs.controlador.raw_mode = "fao56_p";                    % Opcion recomendada: "fao56_p"
elseif strcmp(controlador, "manual")
    % En modo manual se define la frecuencia y cantidad fija de riego.
    Cs.controlador.manual.frecuencia_dias = 2;              % Regar cada X dias
    Cs.controlador.manual.cantidad_litros = 4.0;            % Volumen aplicado por evento [L]
    Cs.controlador.tipo    = "manual";                      % Tipo de controlador: manual
elseif strcmp(controlador, "custom")
    % En modo custom el usuario prescribe la lamina de riego para cada dia
    % (o cada hora) como vectores/matrices. No hay logica de decision:
    % el controlador simplemente aplica lo indicado.
    Cs.controlador.tipo = "custom";

    % Resolucion temporal del riego.
    %   "daily"  -> vector n_days x 1 [mm/dia] + hora_inicio y duracion_h
    %   "hourly" -> matriz n_days x 24 [mm/h] (un valor por hora)
    Cs.controlador.custom.resolution = "daily";

    % Lamina de riego prescrita [mm/dia si daily, mm/h si hourly]
    % Ejemplo para 3 dias (ajustar segun escenario):
    Cs.controlador.custom.riego_mm = [0; 2; 0];

    % Hora de inicio del riego (solo "daily"; NaN si no hay riego ese dia)
    Cs.controlador.custom.hora_inicio = [NaN; 8; NaN];

    % Duracion del evento de riego en horas (solo "daily"; NaN si no hay riego)
    Cs.controlador.custom.duracion_h = [NaN; 5; NaN];

elseif strcmp(lower(string(controlador)), "forecast_rh")
    % Umbral con disparo anticipado un dia, consigna con la ETc prevista y
    % credito de lluvia calculado con el propio modelo de planta.
    % Ver control.controller_forecast_rh y docs/forecast_rh_controller.md.
    Cs.controlador.tipo = "forecast_rh";

    % Mismo factor y mismo defecto que "pulse": comparar controladores con
    % factores distintos mezclaria el efecto del factor con el de la prevision.
    Cs.controlador.reposicion_factor = 1;

    % Dias de la ventana. El archivo de previsiones llega a 240 h de plazo, asi
    % que mas de 10 no tiene datos detras (sim.load_and_prepare_climate lo
    % comprueba). Los datos de prevision, en docs/forecast_rh_controller.md,
    % Seccion 9.
    Cs.controlador.horizonte_dias = 3;

    Cs.controlador.disparo          = "cierre";   % "cierre" | "apertura" (solo verificacion)
    Cs.controlador.credito_lluvia   = "modelo";   % "modelo" | "ninguno"
    Cs.controlador.fuente_prevision = "tigge";    % "tigge" | "oraculo" (brazo experimental)
    Cs.controlador.miembro          = 0;          % Miembro del ensemble (0 = control)

    % La consigna la calcula el controlador con p de FAO-56; no admite la de
    % Feddes (sim.prepare_daily_forcing lo exige).
    Cs.controlador.raw_mode = "fao56_p";

    % Ruta del CSV de previsiones. Si queda vacia, config.m la resuelve a partir
    % de la ubicacion y del anio de siembra.
    Cs.controlador.fichero_prevision = "";

else
    error('sim_riego:config_controlador', ...
          'Controlador "%s" no reconocido. Use "pulse", "manual", "custom" o "forecast_rh".', ...
          string(controlador));
end

%% Variable controlada
% Que regula el controlador: "R", la reserva de la zona radicular (la de todos
% los controladores entregados), o "theta" / "h" en la sonda sensor_id de
% Cs.sensors. control.variable_spec la valida al arrancar la corrida junto con
% feedback_mode, que decide de donde sale su valor cada dia.
Cs.controlador.variable  = "R";
Cs.controlador.sensor_id = "";

%% Configuracion de sistema de riego
% Elecciones del escenario, sin fuente publicada (user_guide.md, Sec. 4.5):
%   caudal_gotero_lts  caudal nominal de las cintas de goteo usadas en las fincas
%                      del grupo de investigacion
%   area_planta_m2     area que sirve cada gotero, con un gotero por planta:
%                      goteros cada 0.5 m en la linea (las cintas de esas fincas)
%                      y 1.0 m entre lineas, supuesto. Al solver solo le llega
%                      el cociente caudal/area (4 mm/h), en toda la superficie
%   hora_inicio        eleccion operativa: las fincas riegan con programadores a
%                      una hora fija. Hora del forzamiento, UTC
Cs.riego.caudal_gotero_lts = 2.0;    % Caudal del gotero [L/h]
Cs.riego.area_planta_m2 = 0.5;       % Area por planta (marco de plantacion) [m2]
Cs.riego.hora_inicio = 8;             % Hora de inicio de riego [0-23], UTC

% Tipo de sistema de aplicacion de agua:
%   'goteo'     -> riego localizado; solo moja fraccion del suelo
%   'aspersion' -> cubre la mayor parte de la superficie (fw ~ 1)
Cs.riego.tipo = 'goteo';              % Tipo de riego ('goteo' | 'aspersion')

% Indica si el agua se aplica bajo el dosel (goteo o microaspersion bajo la copa):
%   true  -> el suelo mojado queda a la sombra del cultivo y recibe menos energia:
%            fao.calc_potential_etc reduce fw por [1 - (2/3) fc], el procedimiento
%            general de FAO-56 para goteo (aplicado en su Ejemplo 34), y con fw
%            puede bajar la evaporacion potencial (no cuando Ke queda acotado
%            por Kcmax - Kcb)
%   false -> fw no se corrige por la sombra
% true por defecto: el riego es goteo (Cs.riego.tipo) y los emisores quedan bajo
% la planta, que es el caso para el que FAO-56 propone la reduccion.
Cs.riego.bajo_follaje = true;         % Riego por debajo del follaje (true | false)
if Cs.riego.bajo_follaje && ~strcmp(Cs.riego.tipo, 'goteo')
    warning('sim_riego:config_controlador', ...
        ['bajo_follaje = true con riego ''%s'': la reduccion de fw por sombreado ' ...
         'es el procedimiento de FAO-56 para goteo bajo el dosel.'], Cs.riego.tipo);
end

% Validacion de la hora de inicio. Un valor fuera de 0-23 no da error por si
% solo: el indice se sale del vector de 24 horas, el reparto horario no llega a
% escribir nada y la temporada correria entera sin regar y sin un solo aviso.
assert(isnumeric(Cs.riego.hora_inicio) && isscalar(Cs.riego.hora_inicio) && ...
       mod(Cs.riego.hora_inicio, 1) == 0 && ...
       Cs.riego.hora_inicio >= 0 && Cs.riego.hora_inicio <= 23, ...
    'sim_riego:config_controlador', ...
    ['Cs.riego.hora_inicio debe ser un entero entre 0 y 23; vale "%s". ' ...
     'Tambien acota el riego diario: el goteo solo entrega lo que cabe en las ' ...
     'horas que quedan de dia.'], ...
    string(Cs.riego.hora_inicio));

end
