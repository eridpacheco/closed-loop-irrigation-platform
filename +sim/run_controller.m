function [day, results] = run_controller(k, Cs, Cf, day, state, results)
%RUN_CONTROLLER  Second stage of the daily cycle: the irrigation decision.
%
%   [day, results] = sim.run_controller(k, Cs, Cf, day, state, results)
%
%   Passes the controlled variable y and the day's thresholds to the controller
%   slot (control.compute_daily_irrigation_mm) and stores what comes back. Which
%   variable y is - the reserve R, or theta or h at a probe - is declared in
%   Cs.controlador.variable and travels in ctx.variable (control.variable_spec).
%   Where its value came from is decided by feedback_mode: for R, the
%   plant-model prediction R_pred under "open_loop", the soft-sensor
%   reconstruction R_est under "sensor_estimator", or the reference plant
%   R_HYDRUS under "hydrus_state"; for theta or h, the probe reading or the
%   reference-plant profile at the probe depth, at the close of the previous
%   day. The value received is archived in results.control.y.
%
%   With y, the controller receives in ctx the hourly series of the day that
%   has just closed, element j at the end of hour j:
%     ctx.y_h      24x1, the series of the same source that set y, so that
%                  ctx.y_h(24) == y whenever it is finite
%     ctx.horario  the series the feedback mode ADMITS, and only those:
%                    open_loop         R_pred
%                    sensor_estimator  R_pred, theta_s, R_obs
%                    hydrus_state      R_pred, theta_s, R_obs, R_hydrus
%   The filter is the platform's, not each controller's: a series the mode
%   does not admit is absent, so reading it is an error; NaN means admitted
%   but not available that day (day 1, a rejected reading). The series come
%   from state.y_h and state.horario, left by sim.run_sensing,
%   sim.run_plant and sim.run_reserve_model. ctx.y_h is archived in
%   results.control.y_h. The controllers shipped do not read either.
%
%   day.ctx, which sim.prepare_daily_forcing assembles for the forecast
%   controller, is forwarded when present, together with Cf.
%
%   When the controller returns a plan -- only "forecast_rh" does -- it is
%   kept in day.plan and, if `results` is given and was preallocated by
%   sim.init_results, written into row k of results.plan: otherwise the only
%   record of what the controller projected would be the workspace. The
%   `results` argument is optional, so callers that do not archive a plan
%   work unchanged.
%
%   Fields added to day:
%     riego_hourly    24x1 irrigation rate [mm/h]
%     Ie_mm           water actually distributed over the day [mm]
%     duracion_riego  hours with irrigation active
%     plan            the controller's plan, or [] when it issues none
%
%   See also control.compute_daily_irrigation_mm, sim.prepare_daily_forcing,
%   sim.init_results, sim.run_plant.

global fid_log
logf = @(varargin) fprintf(fid_log, varargin{:});

if nargin < 6; results = []; end

%% (D) Controlador de riego
if isfield(day, 'ctx'); ctx = day.ctx; else; ctx = struct('H', 0); end
[y, ctx.variable] = local_variable(Cs, state);
% Las series del dia que acaba de cerrar: la de la variable controlada y las que
% admite el modo de realimentacion. El filtro es de la plataforma, no de cada
% controlador: una serie que el modo no admite NO EXISTE en ctx.horario.
if isfield(state, 'y_h'); ctx.y_h = state.y_h(:); else; ctx.y_h = nan(24, 1); end
ctx.horario = local_series_admitidas(Cs, state);
[irrig, plan] = control.compute_daily_irrigation_mm(Cs, y, ...
    day.R_RAW_mm, day.R_fc_mm, k, ctx, Cf);
if ~isempty(results) && isfield(results, 'control')
    results.control.y(k) = y;
    if isfield(results.control, 'y_h')
        results.control.y_h(k,:) = ctx.y_h.';
    end
end
day.riego_hourly   = irrig.hourly;
day.Ie_mm          = irrig.total_mm;
day.duracion_riego = irrig.duration_h;
day.plan           = plan;

% El plan viaja a results: la evidencia de lo que el controlador proyecto no
% puede quedarse en la consola.
if ~isempty(plan) && ~isempty(results) && isfield(results, 'plan')
    H = numel(plan.mm);
    results.plan.H(k) = H;
    for c = {'mm', 'R_fin', 'R_inf', 'R0', 'D_p', 'dL', 'S', 'sigma', 'dL_neg'}
        results.plan.(c{1})(k, 1:H) = plan.(c{1});
    end
    results.plan.n_eval(k)       = plan.n_eval;
    results.plan.n_residuos(k)   = plan.n_residuos;
    results.plan.t_decision_s(k) = plan.t_decision_s;
end

if day.Ie_mm > 0
    logf('  -> RIEGO: %.2f mm (%d horas activas)\n', day.Ie_mm, day.duracion_riego);
else
    logf('  -> Sin riego\n');
end
if ~isempty(plan)
    logf(['  -> forecast_rh: R = %.2f | R_inf = %.2f | R0 = %.2f | D_p = %.2f | ' ...
          'dL = %.2f | S = %.2f | disparo %d | %d evaluaciones del modelo\n'], ...
         state.W_Res_prev, plan.R_inf(1), plan.R0(1), plan.D_p(1), plan.dL(1), ...
         plan.S(1), plan.sigma(1), plan.n_eval);
end

end


function [y, spec] = local_variable(Cs, state)
%LOCAL_VARIABLE  The controlled variable the slot receives today, and what it is.
%   R keeps its path: state.W_Res_prev, whose source feedback_mode has already
%   decided. Theta or h: the closing value of the previous day that
%   sim.run_sensing left in state.y_eod, NaN on day 1, before any day closes.
if isfield(state, 'var_spec'); spec = state.var_spec; else; spec = control.variable_spec(Cs); end
if spec.name == "R"
    y = state.W_Res_prev;
elseif isfield(state, 'y_eod')
    y = state.y_eod;
else
    y = NaN;
end
end


function H = local_series_admitidas(Cs, state)
%LOCAL_SERIES_ADMITIDAS  The hourly series the feedback mode lets the controller see.
%   Each mode adds information to the previous one:
%     "open_loop"         R_pred
%     "sensor_estimator"  R_pred, theta_s, R_obs
%     "hydrus_state"      R_pred, theta_s, R_obs, R_hydrus
%   A series the mode does not admit is ABSENT, not NaN: a controller reading it
%   fails at once instead of mistaking it for a series admitted but empty today
%   (a rejected reading, day 1). Each is 24x1, element j at the end of hour j
%   of the day that has just closed; NaN(24,1) before any day closes.
switch string(Cs.feedback_mode)
    case "open_loop";        campos = {'R_pred'};
    case "sensor_estimator"; campos = {'R_pred', 'theta_s', 'R_obs'};
    case "hydrus_state";     campos = {'R_pred', 'theta_s', 'R_obs', 'R_hydrus'};
    otherwise
        error('sim_riego:feedback_mode', ...
            'feedback_mode "%s" sin series horarias declaradas en sim.run_controller.', ...
            string(Cs.feedback_mode));
end
H = struct();
for c = campos
    if isfield(state, 'horario') && isfield(state.horario, c{1})
        H.(c{1}) = state.horario.(c{1})(:);
    else
        H.(c{1}) = nan(24, 1);
    end
end
end
