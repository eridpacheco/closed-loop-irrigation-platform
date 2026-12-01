function results = init_results(Cs, Ch, cl, n_days, run_id, crop_curves)
%INIT_RESULTS  Pre-allocates the results structure of the run.
%
%   results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves)
%
%   Creates every field the daily loop fills, so that the arrays never grow
%   inside it.
%
%   .meta       run identity: run_id, start and end dates, n_days,
%               feedback_mode, plant_model
%   .forcing    climate, phenology and irrigation, daily and hourly
%   .FAO56      plant-model outputs, plus the soft-sensor reconstruction
%   .hydrus     reference-plant outputs: profiles, actual ET, boundary fluxes,
%               water balance and sensor readings
%   .control    what the controller received each day: y, and y_h, the
%               series that came with it in ctx.y_h (n_days x 24)
%   .horario    the day's hourly series in every feedback mode (n_days x 24,
%               end of each hour): R_pred, R_hydrus, R_obs, theta_s; NaN where
%               not available
%   .plan       only with a forecast controller (control.usa_prevision): the
%               window the controller projected each day, n_days rows by
%               horizonte_dias columns, which sim.run_controller fills
%
%   Two choices of fill value matter. The reconstruction series
%   (R_sensor_est) starts as NaN and stays NaN on days with no
%   usable reading. The boundary fluxes (DP_rz_mm, DP_mm, RO_mm) also start as
%   NaN, not zero: a day that never ran did not drain zero, it was not
%   measured, and adding it as zero would falsify the totals.
%
%   See also sim.init_state, sim.run_plant, sim.compute_metrics.

global fid_log
logf = @(varargin) fprintf(fid_log, varargin{:});
logf('\n[7] Inicializando estructura de resultados...\n');

results = struct();

%% --- Meta ---
results.meta.run_id     = run_id;
results.meta.start_date = cl.daily.Time(1);
results.meta.end_date   = cl.daily.Time(end);
results.meta.n_days     = n_days;
results.meta.version    = "1.0.0";
results.meta.feedback_mode = Cs.feedback_mode;
if isfield(Cs, 'plant_model'); results.meta.plant_model = string(Cs.plant_model);
else; results.meta.plant_model = "fao56"; end   % sin el campo, el defecto de cfg.config
% Fichero de clima usado: identifica el forzamiento en el archivo de la corrida.
% Con forcing_mode="custom" o test_mode no hay fichero y queda vacio.
if isfield(cl, 'source_file')
    results.meta.climate_file = string(cl.source_file);
else
    results.meta.climate_file = "";
end

%% --- Forcing (forzamiento climático + fenología + riego) ---
results.forcing.dates         = cl.daily.Time(1:n_days);
results.forcing.ET0_mm        = zeros(n_days, 1);
results.forcing.ET0_hourly    = zeros(n_days, 24);
results.forcing.Prec_mm       = zeros(n_days, 1);
results.forcing.Prec_hourly   = zeros(n_days, 24);
results.forcing.Ie_mm         = zeros(n_days, 1);
results.forcing.Ie_hourly     = zeros(n_days, 24);
results.forcing.T_pot_mm      = zeros(n_days, 1);
results.forcing.E_pot_mm      = zeros(n_days, 1);
results.forcing.T_pot_hourly  = zeros(n_days, 24);
results.forcing.E_pot_hourly  = zeros(n_days, 24);
results.forcing.Kcb           = crop_curves.Kcb_day(1:n_days);
results.forcing.Kcmax         = crop_curves.Kcmax_day(1:n_days);
results.forcing.Zr_cm         = crop_curves.Zr_day_cm(1:n_days);
results.forcing.Zr_m_hourly   = zeros(n_days, 24);
results.forcing.fc            = crop_curves.fc_vec(1:n_days);
results.forcing.p_real        = zeros(n_days, 1);
results.forcing.p_real_hourly = zeros(n_days, 24);

%% --- FAO56 (salidas del estimador FAO-56) ---
results.FAO56.R_mm           = zeros(n_days, 24);
results.FAO56.Rsl_mm         = zeros(n_days, 24);
results.FAO56.Rmax_mm        = zeros(n_days, 24);
results.FAO56.T_actual_h     = zeros(n_days, 24);
results.FAO56.E_actual_h     = zeros(n_days, 24);
results.FAO56.ETc_h          = zeros(n_days, 24);
results.FAO56.DP_h           = zeros(n_days, 24);
results.FAO56.R_daily        = zeros(n_days, 1);
% Reserva reconstruida desde el sensor virtual (fin de dia). Se calcula SIEMPRE
% que haya sensor del estimador, tambien en modos que no la realimentan: sirve
% como diagnostico del error de reconstruccion bajo la misma trayectoria.
results.FAO56.R_sensor_est   = nan(n_days, 1);
% Control de plausibilidad de la sonda: por que se rechazo la lectura de cada
% dia, si se rechazo. 0 = aceptada; 1 = fuera del rango fisico; 2 = sonda
% pegada; 3 = salto horario imposible; NaN = no se evaluo (sin perfil, sin
% sensor del estimador, o control desactivado). No es un aviso: el aviso sale
% una vez por corrida y esto queda en el .mat, que es donde la evidencia existe.
results.FAO56.sensor_rechazo = nan(n_days, 1);
results.FAO56.Rsl_daily      = zeros(n_days, 1);
% Residuo diario del balance FAO-56 del modelo de planta [mm], valor absoluto de
% la identidad completa. NaN de partida: un dia que no llego a correr no cerro
% con residuo cero, no se midio.
results.FAO56.residuo_mm     = nan(n_days, 1);
results.FAO56.Dr_prev        = zeros(n_days, 1);
results.FAO56.De_prev        = zeros(n_days, 1);

%% --- Controlador (lo que recibio el slot) ---
% Lo que el controlador RECIBIO cada dia como variable controlada, en sus
% unidades, y cual era: sin esto, un controlador sobre theta o h no dejaria en
% el archivo de la corrida el valor sobre el que decidio.
results.control.y        = nan(n_days, 1);
% La serie del dia anterior que acompano a y (ctx.y_h), al final de cada hora.
results.control.y_h      = nan(n_days, 24);
results.control.variable = control.variable_spec(Cs);

%% --- Series horarias del dia, en todos los modos ---
% Al final de cada hora; la fila k es el dia k. Lo que de ellas llega al
% controlador del dia k+1 lo decide feedback_mode (sim.run_controller).
results.horario.R_pred   = nan(n_days, 24);  % prediccion libre del modelo de planta [mm]
results.horario.R_hydrus = nan(n_days, 24);  % reserva de la planta de referencia [mm]
results.horario.R_obs    = nan(n_days, 24);  % observador, mapa de fin de dia hora a hora [mm]
results.horario.theta_s  = nan(n_days, 24);  % lecturas aceptadas de la sonda del observador [m3/m3]

%% --- HYDRUS (salidas del modelo HYDRUS-1D) ---
results.hydrus.profiles      = struct([]);
results.hydrus.ET.E_act_h    = zeros(n_days, 24);
results.hydrus.ET.T_act_h    = zeros(n_days, 24);
results.hydrus.ET.ETc_act_h  = zeros(n_days, 24);
results.hydrus.coupling.Dr_mm      = zeros(n_days, 1);
results.hydrus.coupling.De_mm      = zeros(n_days, 1);
results.hydrus.coupling.R_mm       = zeros(n_days, 1);
results.hydrus.coupling.theta_mean = zeros(n_days, 1);
% Salidas de agua por los contornos del dominio, positivas hacia fuera. Se
% preasignan a NaN, no a cero: un dia que no llego a ejecutarse no drenó cero,
% simplemente no se midio, y sumarlo como cero falsea los totales.
%
%   DP_rz_mm  flujo por la BASE DE LA ZONA RADICULAR — la perdida por
%             percolacion que un controlador puede evitar.
%   DP_mm     flujo por el FONDO de la columna (2 m).
%   RO_mm     escorrentia superficial.
%
% Para juzgar controladores hay que usar DP_rz_mm. El flujo por el fondo mezcla
% el efecto del controlador con el vaciado del perfil profundo y responde con
% semanas de retardo, cuando responde.
results.hydrus.coupling.DP_rz_mm   = nan(n_days, 1);
results.hydrus.coupling.DP_mm      = nan(n_days, 1);
results.hydrus.coupling.RO_mm      = nan(n_days, 1);
results.hydrus.balance       = cell(n_days, 1);
results.hydrus.sensors        = cell(n_days, 1);

%% --- Plan del controlador con prevision ---
% Una fila por dia de decision y una columna por dia de la ventana (ver
% control.controller_forecast_rh para cada campo). NaN de partida, como los
% flujos: un dia sin decision, o una ventana acortada al final de la temporada,
% no es un plan de cero milimetros.
if control.usa_prevision(Cs)
    Hm = Cs.controlador.horizonte_dias;
    vacio_H = nan(n_days, Hm);
    vacio_1 = nan(n_days, 1);
    results.plan = struct('H', vacio_1, 'mm', vacio_H, 'R_fin', vacio_H, ...
        'R_inf', vacio_H, 'R0', vacio_H, 'D_p', vacio_H, 'dL', vacio_H, ...
        'S', vacio_H, 'sigma', vacio_H, 'dL_neg', vacio_H, ...
        'n_eval', vacio_1, 'n_residuos', vacio_1, 't_decision_s', vacio_1);
end

end
