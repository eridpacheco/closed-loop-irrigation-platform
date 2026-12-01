function m = compute_metrics(Cs, results, run_dir, Ch, Cf)
%COMPUTE_METRICS  Evaluation metrics of the run, gathered in one place.
%
%   m = sim.compute_metrics(Cs, results)                   computes only
%   m = sim.compute_metrics(Cs, results, run_dir)          also writes metrics.txt
%   m = sim.compute_metrics(Cs, results, run_dir, Ch, Cf)  also the set-point count
%                                                          and the Feddes split
%
%   Gathers the metrics the evaluation layer promises, computed from results
%   and, for the .control family, from the HYDRUS outputs the run archived:
%   nothing is simulated, so they come out the same with the figures switched
%   off. The first two forms keep working: without Ch and Cf, dias_bajo_RAW
%   and the Feddes split are NaN (sim.control_metrics).
%
%   DAILY resolution. The reference reserve only exists per day in results
%   (results.hydrus.coupling.R_mm); the hourly series drawn by
%   plots.generate_all is rebuilt there from Nod_Inf.out, so its figures do not
%   match these exactly. The daily one is the resolution the problem has: the
%   controller decides once a day.
%
%   Families:
%     .fidelity   plant model against the reference plant, R_pred vs R_HYDRUS
%     .balance    closure of the HYDRUS water balance, numerical integrity
%     .water      water applied, received and lost
%     .crop       potential against realised transpiration and evaporation
%     .control    the quantities that judge a controller - days under stress and
%                 below the set-point, efficiency ratios, the error of the
%                 variable the controller consumed, the passive soft-sensor
%                 error, readings rejected, and the transpiration deficit split
%                 into the wet and dry sides of Feddes - from
%                 sim.control_metrics, the same code measure_control_effect.m
%                 archives per arm, so one row of control_effect.txt and the
%                 metrics.txt of that run never drift apart. The split re-reads
%                 the archived hourly profiles; Cs.metrics.reparto_feddes =
%                 false skips it.
%     .run        days completed and the run's configuration
%
%   Fidelity is only meaningful on a free-running trajectory. Under
%   "hydrus_state" or "sensor_estimator" the model state is overwritten every
%   day, so what is measured is the one-day-ahead prediction; metrics.txt says
%   so in place rather than leaving the number to be misread.
%
%   Not covered: the comparison BETWEEN runs, which utils.tabulate_runs puts
%   side by side from the archives of the runs (measure_control_effect.m
%   re-runs a set of arms and tabulates them the same way), and the quality
%   of the sensor reconstruction map, which is fao.estimator_scores through
%   calibrate_ and evaluate_sensor_estimator.
%
%   See also sim.finalize, sim.control_metrics, measure_control_effect,
%   fao.estimator_scores.

n_days = results.meta.n_days;

% Dias realmente completados: el balance solo se archiva si HYDRUS corrio.
ok = false(n_days, 1);
for k = 1:n_days
    ok(k) = ~isempty(results.hydrus.balance{k});
end

% Sin el campo, FAO-56: el defecto de cfg.config.
if isfield(Cs, 'plant_model'); plant_model = string(Cs.plant_model); else; plant_model = "fao56"; end

m = struct();
m.run = struct('n_days_planificados', n_days, 'n_days_completados', sum(ok), ...
               'feedback_mode', string(Cs.feedback_mode), ...
               'plant_model', plant_model, ...
               'controlador', string(Cs.controlador.tipo), ...
               'run_id', string(results.meta.run_id));

%% Fidelidad del modelo de reserva frente a la planta de referencia
ref  = results.hydrus.coupling.R_mm(ok);
pred = results.FAO56.R_daily(ok);
val  = isfinite(ref) & isfinite(pred);
res  = pred(val) - ref(val);

m.fidelity = struct('N', sum(val), 'RMSE_mm', NaN, 'MAE_mm', NaN, ...
                    'sesgo_mm', NaN, 'max_abs_mm', NaN, 'NSE', NaN);
if ~isempty(res)
    m.fidelity.RMSE_mm    = sqrt(mean(res.^2));
    m.fidelity.MAE_mm     = mean(abs(res));
    m.fidelity.sesgo_mm   = mean(res);
    m.fidelity.max_abs_mm = max(abs(res));
    var_ref = sum((ref(val) - mean(ref(val))).^2);
    if var_ref > 0
        m.fidelity.NSE = 1 - sum(res.^2) / var_ref;
    end
end

% La fidelidad solo mide el modelo cuando este corre libre. Con realimentacion,
% su estado se sobrescribe con la referencia a diario y la comparacion deja de
% ser una trayectoria libre: mide la prediccion a un dia, que es otra cosa.
m.fidelity.trayectoria_libre = (string(Cs.feedback_mode) == "open_loop");

%% Integridad numerica: cierre del balance de agua de HYDRUS
% WatBalT viene en las unidades de longitud de HYDRUS (cm) -> mm.
cierre_mm = nan(n_days, 1);
for k = 1:n_days
    if ok(k) && isfield(results.hydrus.balance{k}, 'WatBalT_end')
        cierre_mm(k) = results.hydrus.balance{k}.WatBalT_end * 10;
    end
end
entrada_mm = sum(results.forcing.Ie_mm(ok)) + sum(results.forcing.Prec_mm(ok));

m.balance = struct( ...
    'cierre_diario_max_abs_mm', max(abs(cierre_mm), [], 'omitnan'), ...
    'cierre_estacional_mm',     sum(cierre_mm, 'omitnan'), ...
    'cierre_estacional_abs_mm', sum(abs(cierre_mm), 'omitnan'), ...
    'entrada_total_mm',         entrada_mm, ...
    'cierre_relativo_pct',      NaN);
if entrada_mm > 0
    m.balance.cierre_relativo_pct = ...
        100 * m.balance.cierre_estacional_abs_mm / entrada_mm;
end

%% Integridad numerica: residuo del balance FAO-56 del modelo de planta
% Es otra cuenta, sobre otro modelo, que el cierre de HYDRUS de arriba: no se
% suman ni se comparan. results.FAO56.residuo_mm es el valor absoluto de la
% identidad completa de fao.Water_Reserve_FAO56, asi que no tiene signo. Sin el
% campo, el bloque queda con N = 0.
m.balance_fao = struct('N', 0, 'residuo_diario_max_mm', NaN, ...
                       'residuo_estacional_mm', NaN, 'dias_sobre_tolerancia', 0);
if isfield(results.FAO56, 'residuo_mm')
    res_fao = results.FAO56.residuo_mm(ok);
    res_fao = res_fao(isfinite(res_fao));
    if ~isempty(res_fao)
        m.balance_fao.N                     = numel(res_fao);
        m.balance_fao.residuo_diario_max_mm = max(res_fao);
        m.balance_fao.residuo_estacional_mm = sum(res_fao);
        % 0,01 mm: la tolerancia del aviso de fao.Water_Reserve_FAO56.
        m.balance_fao.dias_sobre_tolerancia = nnz(res_fao > 0.01);
    end
end

%% Agua
m.water = struct( ...
    'riego_mm',          sum(results.forcing.Ie_mm(ok)), ...
    'eventos_riego',     sum(results.forcing.Ie_mm(ok) > 0), ...
    'lluvia_mm',         sum(results.forcing.Prec_mm(ok)), ...
    'drenaje_zona_radicular_mm', sum(results.hydrus.coupling.DP_rz_mm(ok), 'omitnan'), ...
    'drenaje_fondo_mm',  sum(results.hydrus.coupling.DP_mm(ok), 'omitnan'), ...
    'escorrentia_mm',    sum(results.hydrus.coupling.RO_mm(ok), 'omitnan'));

%% Cultivo
T_pot = sum(results.forcing.T_pot_mm(ok));
T_act = sum(sum(results.hydrus.ET.T_act_h(ok, :), 'omitnan'));
m.crop = struct( ...
    'T_pot_mm',   T_pot, ...
    'T_act_mm',   T_act, ...
    'E_pot_mm',   sum(results.forcing.E_pot_mm(ok)), ...
    'E_act_mm',   sum(sum(results.hydrus.ET.E_act_h(ok, :), 'omitnan')), ...
    'deficit_T',  NaN);
if T_pot > 0
    m.crop.deficit_T = 1 - T_act / T_pot;
end

%% Control de plausibilidad de la sonda
% Un dia rechazado es un dia SIN realimentacion pese al feedback_mode declarado,
% asi que tiene que verse en metrics.txt y no solo en el .mat. 0 = aceptada,
% 1 = fuera del rango fisico, 2 = sonda pegada, 3 = salto horario, NaN = no
% evaluado.
m.sensor = struct('evaluados', 0, 'aceptados', 0, 'rechazados', 0, ...
                  'por_rango', 0, 'por_pegada', 0, 'por_salto', 0);
if isfield(results, 'FAO56') && isfield(results.FAO56, 'sensor_rechazo')
    r = results.FAO56.sensor_rechazo(ok);
    m.sensor.evaluados   = nnz(isfinite(r));
    m.sensor.aceptados   = nnz(r == 0);
    m.sensor.rechazados  = nnz(r > 0);
    m.sensor.por_rango   = nnz(r == 1);
    m.sensor.por_pegada  = nnz(r == 2);
    m.sensor.por_salto   = nnz(r == 3);
end

%% Lo que juzga a un controlador, con el mismo codigo que measure_control_effect.m
% Los dias completados son un prefijo 1..n: el bucle se detiene en el primer
% fallo de HYDRUS, asi que sum(ok) es el n que sim.control_metrics resume.
if nargin < 3; run_dir = ''; end
if nargin < 4; Ch = []; end
if nargin < 5; Cf = []; end
m.control = sim.control_metrics(Cs, results, sum(ok), Ch, Cf, run_dir);

%% Volcado a fichero
if ~isempty(run_dir)
    local_escribir(m, fullfile(run_dir, 'metrics.txt'), Cs, isempty(Ch) || isempty(Cf));
end

end


function local_escribir(m, ruta, Cs, sin_Ch_Cf)
%LOCAL_ESCRIBIR  Writes the metrics out as readable text.

fid = fopen(ruta, 'w');
if fid < 0; return; end
c = onCleanup(@() fclose(fid));

fprintf(fid, 'RUN METRICS %s\n', m.run.run_id);
fprintf(fid, '========================================================\n');
fprintf(fid, 'controller    : %s\n', m.run.controlador);
fprintf(fid, 'feedback_mode : %s\n', m.run.feedback_mode);
fprintf(fid, 'plant_model   : %s\n', m.run.plant_model);
fprintf(fid, 'days          : %d completed of %d\n\n', ...
    m.run.n_days_completados, m.run.n_days_planificados);

fprintf(fid, '-- Model prediction (end of day, R_pred vs R_HYDRUS) --\n');
fprintf(fid, '  N          : %d days\n',    m.fidelity.N);
fprintf(fid, '  RMSE       : %.3f mm\n',    m.fidelity.RMSE_mm);
fprintf(fid, '  MAE        : %.3f mm\n',    m.fidelity.MAE_mm);
fprintf(fid, '  Bias       : %+.3f mm\n',   m.fidelity.sesgo_mm);
fprintf(fid, '  Max|e|     : %.3f mm\n',    m.fidelity.max_abs_mm);
fprintf(fid, '  NSE        : %.4f\n',       m.fidelity.NSE);
if ~m.fidelity.trayectoria_libre
    fprintf(fid, '  WARNING: feedback_mode = "%s". The model state is overwritten every\n', m.run.feedback_mode);
    fprintf(fid, '           day -- with the reference under hydrus_state, with the observer\n');
    fprintf(fid, '           reconstruction under sensor_estimator -- so this is NOT a free-\n');
    fprintf(fid, '           running trajectory: it measures the one-day-ahead prediction.\n');
    fprintf(fid, '           For a free-running prediction, run open_loop.\n');
end

if isfield(m, 'sensor') && m.sensor.evaluados > 0
    fprintf(fid, '\n-- Probe plausibility control --\n');
    fprintf(fid, '  Readings evaluated       : %d\n', m.sensor.evaluados);
    fprintf(fid, '  Accepted                 : %d\n', m.sensor.aceptados);
    fprintf(fid, '  Rejected                 : %d (range %d, stuck %d, hourly jump %d)\n', ...
            m.sensor.rechazados, m.sensor.por_rango, m.sensor.por_pegada, m.sensor.por_salto);
    if m.sensor.rechazados > 0
        fprintf(fid, '  A rejected reading leaves that day WITHOUT feedback: the reserve is\n');
        fprintf(fid, '  propagated in open loop even under sensor_estimator.\n');
    end
end

fprintf(fid, '\n-- Numerical integrity (HYDRUS water-balance closure) --\n');
fprintf(fid, '  Daily closure, max|.|    : %.4f mm\n', m.balance.cierre_diario_max_abs_mm);
fprintf(fid, '  Seasonal closure         : %+.4f mm (signed)\n', m.balance.cierre_estacional_mm);
fprintf(fid, '  Seasonal closure, |.|    : %.4f mm\n', m.balance.cierre_estacional_abs_mm);
fprintf(fid, '  Total input              : %.2f mm (irrigation + rainfall)\n', m.balance.entrada_total_mm);
fprintf(fid, '  Relative closure         : %.4f %% of input\n', m.balance.cierre_relativo_pct);

fprintf(fid, '\n-- Numerical integrity (FAO-56 prediction-model balance residual) --\n');
if m.balance_fao.N > 0
    fprintf(fid, '  Days with a residual     : %d\n', m.balance_fao.N);
    fprintf(fid, '  Daily residual, max      : %.4f mm (absolute value)\n', m.balance_fao.residuo_diario_max_mm);
    fprintf(fid, '  Seasonal sum of |.|      : %.4f mm\n', m.balance_fao.residuo_estacional_mm);
    fprintf(fid, '  Days above 0.01 mm       : %d\n', m.balance_fao.dias_sobre_tolerancia);
else
    fprintf(fid, '  not available: results.FAO56.residuo_mm is absent or empty\n');
end
fprintf(fid, '  A different account on a different model from the HYDRUS closure above.\n');

fprintf(fid, '\n-- Water --\n');
fprintf(fid, '  Irrigation               : %.2f mm in %d events\n', m.water.riego_mm, m.water.eventos_riego);
fprintf(fid, '  Rainfall                 : %.2f mm\n', m.water.lluvia_mm);
fprintf(fid, '  Drainage below root zone : %.2f mm\n', m.water.drenaje_zona_radicular_mm);
fprintf(fid, '  Drainage at column base  : %.2f mm\n', m.water.drenaje_fondo_mm);
fprintf(fid, '  Surface runoff           : %.2f mm\n', m.water.escorrentia_mm);

fprintf(fid, '\n-- Crop --\n');
fprintf(fid, '  Potential transpiration  : %.2f mm\n', m.crop.T_pot_mm);
fprintf(fid, '  Actual transpiration     : %.2f mm\n', m.crop.T_act_mm);
fprintf(fid, '  Potential evaporation    : %.2f mm (Ke ET0, imposed on the soil surface of the reference plant)\n', m.crop.E_pot_mm);
fprintf(fid, '  Actual soil evaporation  : %.2f mm\n', m.crop.E_act_mm);
fprintf(fid, '  Transpiration deficit    : %.4f\n', m.crop.deficit_T);

% ctl, not c: c holds the onCleanup that closes the file.
ctl = m.control;
fprintf(fid, '\n-- Control (what judges a controller: the row of control_effect.txt, same code) --\n');
fprintf(fid, '  Days under stress        : %d (daily T_act/T_pot < 0.99)  [dias_estres]\n', ctl.dias_estres);
fprintf(fid, '  Days below R_RAW         : %s (reference reserve at the close of the day below the set-point)  [dias_bajo_RAW]\n', ...
        local_entero(ctl.dias_bajo_RAW));
fprintf(fid, '    Adherence to the model set-point, not crop damage: stress is the transpiration deficit.\n');
fprintf(fid, '  Drainage fraction        : %.4f (drainage below the root zone / input)  [frac_drenaje]\n', ctl.frac_drenaje);
fprintf(fid, '  Transpiration ratio      : %.4f (T_act / input; input = irrigation + rainfall)  [ratio_T]\n', ctl.ratio_T);
fprintf(fid, '  Irrigation per T_act     : %.4f mm per mm  [riego_por_T]\n', ctl.riego_por_T);
fprintf(fid, '  Controlled-variable error: RMSE %.3f mm, bias %+.3f mm  [RMSE_ctrl, bias_ctrl]\n', ctl.RMSE_ctrl, ctl.bias_ctrl);
fprintf(fid, '    The reserve the controller received on day k against the reference reserve at\n');
fprintf(fid, '    the close of day k-1, days 2 to n; NaN when the controlled variable is not R.\n');
fprintf(fid, '    WARNING: each feedback mode irrigates differently, so this error is measured on\n');
fprintf(fid, '    the run''s OWN trajectory. It is not a controlled comparison of reconstruction\n');
fprintf(fid, '    error; for that, evaluate the mappings passively on a single trajectory\n');
fprintf(fid, '    (evaluate_sensor_estimator.m).\n');
fprintf(fid, '  Observer error           : RMSE %.3f mm, bias %+.3f mm (passive, end of day)  [RMSE_rec, bias_rec]\n', ctl.RMSE_rec, ctl.bias_rec);
fprintf(fid, '    Computed the same way in every mode; only sensor_estimator feeds it back.\n');
fprintf(fid, '  Probe readings rejected  : %d  [n_rechazos]\n', ctl.n_rechazos);

fprintf(fid, '\n-- Transpiration deficit split (wet and dry sides of the Feddes curve) --\n');
if ctl.horas_feddes == 0
    if strlength(ctl.nota_feddes) > 0
        fprintf(fid, '  not computed: reading the archived outputs failed: %s\n', ctl.nota_feddes);
    elseif sin_Ch_Cf
        fprintf(fid, '  not computed: sim.compute_metrics was called without Ch and Cf\n');
    elseif isfield(Cs, 'metrics') && isfield(Cs.metrics, 'reparto_feddes') && ~Cs.metrics.reparto_feddes
        fprintf(fid, '  not computed: Cs.metrics.reparto_feddes is false\n');
    else
        fprintf(fid, '  not computed: no complete archived day in daily_outputs/ (%d day(s) left out)\n', ...
                numel(ctl.saltados_feddes));
    end
else
    [legible, motivo] = utils.deficit_split_readable(ctl);
    if legible
        fprintf(fid, '  Wet side, h above POpt   : %.4f (too much water)  [deficit_humedo]\n', ctl.deficit_humedo);
        fprintf(fid, '  Dry side, h below h3     : %.4f (too little water)  [deficit_seco]\n', ctl.deficit_seco);
    else
        fprintf(fid, '  Wet side, h above POpt   : NaN (not to be read)  [deficit_humedo]\n');
        fprintf(fid, '  Dry side, h below h3     : NaN (not to be read)  [deficit_seco]\n');
    end
    fprintf(fid, '  Closure vs T_Level.out   : %.3f over %d hours; days left out: %d  [cierre_feddes, saltados_feddes]\n', ...
            ctl.cierre_feddes, ctl.horas_feddes, numel(ctl.saltados_feddes));
    fprintf(fid, '  The two add up to the transpiration deficit above: reconstructed hour by hour from the\n');
    fprintf(fid, '  archived HYDRUS profiles (hydrus.split_uptake_deficit) and scaled to it.\n');
    if ~legible
        fprintf(fid, '  WARNING: the reconstruction %s. A split that does not close is not to\n', motivo);
        fprintf(fid, '  be read; the values stay in results_summary.mat (metrics.control.deficit_humedo = %.4f,\n', ctl.deficit_humedo);
        fprintf(fid, '  deficit_seco = %.4f).\n', ctl.deficit_seco);
    end
end

fprintf(fid, '\nNote: the model-prediction values above are end-of-day values;\n');
fprintf(fid, 'fao_reserve_R_evolution.png draws the residual hour by hour, without statistics.\n');
fprintf(fid, 'Comparison ACROSS runs: utils.tabulate_runs puts the Control section of archived\n');
fprintf(fid, 'runs side by side from their folders, nothing simulated (measure_control_effect.m\n');
fprintf(fid, 're-runs a set of arms and tabulates them the same way); the quality of the sensor\n');
fprintf(fid, 'mapping, by evaluate_sensor_estimator.m.\n');

end


function t = local_entero(v)
%LOCAL_ENTERO  An integer count as text, or NaN when it could not be computed.
if isfinite(v); t = sprintf('%d', v); else; t = 'NaN'; end
end
