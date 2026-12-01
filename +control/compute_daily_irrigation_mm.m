function [irrig, plan] = compute_daily_irrigation_mm(Cs, R_prev_mm, R_RAW_mm, R_fc_mm, day_idx, ctx, Cf)
%COMPUTE_DAILY_IRRIGATION_MM  Dispatches the controller and shapes the day's irrigation.
%
%   [irrig, plan] = control.compute_daily_irrigation_mm(Cs, R_prev_mm, ...
%                              R_RAW_mm, R_fc_mm, day_idx, ctx, Cf)
%
%   Single entry point of the controller slot. Cs.controlador.tipo selects the
%   plug-in - "pulse", "manual", "custom" or "forecast_rh" - and an
%   unrecognised name is an error: returning zero irrigation quietly would run
%   a whole season without a drop of water and without a warning.
%
%   Inputs:
%     Cs         simulation configuration
%     R_prev_mm  controlled variable y at the start of the day, in the units of
%                the variable declared in Cs.controlador.variable: the reserve
%                R [mm] for every controller shipped, or theta [m3/m3] or h [cm]
%                at a probe (ctx.variable says which; control.variable_spec).
%                NaN when no value exists yet: theta or h on day 1
%     R_RAW_mm   stress threshold, the readily available reserve [mm]
%     R_fc_mm    reserve at field capacity, the refill target [mm]
%     day_idx    day index within the season (1-based)
%     ctx        what a controller needs beyond those scalars, assembled by
%                sim.prepare_daily_forcing: for "forecast_rh", the forecast
%                window, the phenology of the window and the state it carries.
%                ONE struct, so that adding a controller that needs more does
%                not change the slot's signature. ctx.variable, set by
%                sim.run_controller, describes y (control.variable_spec);
%                ctx.y_h is y's series over the previous day and
%                ctx.horario the hourly series the feedback mode admits
%                (sim.run_controller). Optional
%     Cf         FAO-56 configuration, which the internal model of
%                "forecast_rh" needs. Optional
%   The two optional arguments are read by "forecast_rh" and passed to
%   "funcion"; the other controllers behave the same with or without them. No
%   controller shipped reads ctx.y_h or ctx.horario.
%
%   "funcion" plugs in a controller written outside this dispatcher, for
%   tests and prototypes: Cs.controlador.funcion, a function name or handle,
%   is called with this slot's arguments (y, R_RAW_mm, R_fc_mm, day_idx,
%   ctx, Cs, Cf) and returns a daily dose [mm], shaped by
%   control.distribute_drip, or a 24x1 hourly vector [mm/h].
%
%   Output irrig:
%     .hourly      24x1 vector of irrigation rate [mm/h]
%     .total_mm    water actually distributed over the day [mm]
%     .duration_h  hours with irrigation active
%   Output plan: the plan of "forecast_rh" (see
%   control.controller_forecast_rh); empty for the other controllers.
%
%   For "pulse" and "manual" the dose is shaped in time by the drip system
%   through control.distribute_drip: full hours at the nominal rate
%   caudal_gotero_lts / area_planta_m2 from Cs.riego.hora_inicio, then a
%   partial final hour. "forecast_rh" shapes its dose with the same function
%   and its hourly vector is applied as is, because it is the one its internal
%   model simulated. For "custom" the hourly vector comes straight from the
%   user's schedule.
%
%   .total_mm is the water REALLY distributed, not the dose asked for. A dose
%   needing more hours than the day has left is truncated by
%   control.distribute_drip, and reporting the requested dose would make the
%   accounted water differ from the applied water.
%
%   See also control.controller_pulse, control.controller_manual,
%   control.controller_custom, control.controller_forecast_rh,
%   control.distribute_drip, sim.run_controller.

if nargin < 6; ctx = struct('H', 0); end
if nargin < 7; Cf = struct(); end
plan = [];   % solo el controlador con prevision devuelve plan

switch lower(string(Cs.controlador.tipo))
    case "pulse"
        dose_mm = control.controller_pulse(R_prev_mm, R_RAW_mm, R_fc_mm, Cs);
        irrig = control.distribute_drip(dose_mm, Cs);

    case "manual"
        dose_mm = control.controller_manual(day_idx, Cs);
        irrig = control.distribute_drip(dose_mm, Cs);

    case "custom"
        hourly = control.controller_custom(day_idx, Cs);
        irrig.hourly     = hourly;
        irrig.total_mm   = sum(hourly);
        irrig.duration_h = sum(hourly > 0);

    case "forecast_rh"
        assert(isfield(ctx, 'forecast'), 'sim_riego:controlador', ...
            ['forecast_rh necesita day.ctx, que monta sim.prepare_daily_forcing. ' ...
             'Llame a sim.run_controller con el day de ese dia.']);
        plan  = control.controller_forecast_rh(R_prev_mm, ctx, Cs, Cf);
        irrig = plan.riego;

    case "funcion"
        % Controlador escrito fuera del despachador (pruebas, prototipos): una
        % funcion o un handle en Cs.controlador.funcion, con los mismos
        % argumentos que este slot. Devuelve una dosis diaria [mm], que se
        % reparte como en "pulse", o un vector horario 24x1 [mm/h].
        assert(isfield(Cs.controlador, 'funcion'), 'sim_riego:controlador', ...
            'Cs.controlador.tipo = "funcion" exige Cs.controlador.funcion.');
        salida = feval(Cs.controlador.funcion, R_prev_mm, R_RAW_mm, R_fc_mm, day_idx, ctx, Cs, Cf);
        % Lo que llega a ATMOSPH.IN tiene que ser agua: finita, no negativa, y
        % una dosis o 24 horas exactas.
        assert(isnumeric(salida) && isvector(salida) && any(numel(salida) == [1 24]) && ...
               all(isfinite(salida(:))) && all(salida(:) >= 0), 'sim_riego:controlador', ...
            ['Cs.controlador.funcion debe devolver una dosis [mm] o 24 tasas horarias [mm/h], ' ...
             'finitas y no negativas; devolvio %d valores.'], numel(salida));
        if isscalar(salida)
            irrig = control.distribute_drip(salida, Cs);
        else
            irrig.hourly     = salida(:);
            irrig.total_mm   = sum(salida);
            irrig.duration_h = sum(salida > 0);
        end

    otherwise
        error('sim_riego:controlador', ...
            ['Controlador "%s" no reconocido por el despachador. Opciones: ' ...
             'pulse, manual, custom, forecast_rh, funcion. Devolver riego cero en silencio ' ...
             'produciria una temporada entera sin regar sin ningun aviso.'], ...
            string(Cs.controlador.tipo));
end

end
