function S = control_metrics(Cs, results, n, Ch, Cf, run_dir)
%CONTROL_METRICS  The quantities that judge a controller, from one run's archive.
%
%   S = sim.control_metrics(Cs, results, n, Ch, Cf)
%   S = sim.control_metrics(Cs, results, n, Ch, Cf, run_dir)
%
%   Summarises the first n days of a run - the days it completed - in the
%   magnitudes that judge an irrigation controller: water applied and lost,
%   crop stress measured on the reference plant, efficiency ratios, the error
%   of the variable the controller consumed when it decided, the passive
%   reconstruction error of the soft sensor, the probe readings rejected and,
%   with run_dir, the transpiration deficit split into the wet and the dry
%   side of the Feddes curve. Everything comes from `results`, the run's
%   configuration (Cs, Ch, Cf) and the HYDRUS outputs the run archived:
%   nothing is simulated.
%
%   It is the single implementation behind three readers. sim.compute_metrics
%   writes it into every run's metrics.txt and results_summary.mat
%   (summary.metrics.control); utils.tabulate_runs puts archived runs side by
%   side from that struct, or from this function on older archives;
%   measure_control_effect.m archives it per arm in control_effect.mat, which
%   utils.report_control_effect tabulates. A row of either table and the
%   metrics.txt of the same run therefore come from the same code.
%
%   Ch and Cf may be empty: then R_RAW cannot be rebuilt, dias_bajo_RAW is NaN
%   and the Feddes split is not computed. Without run_dir, or with
%   Cs.metrics.reparto_feddes = false, the split is not computed either: its
%   fields are NaN and horas_feddes is 0. So are they when run_dir holds no
%   complete day among days 1..n, or when reading the archived outputs fails:
%   the error goes to nota_feddes and to a warning, and the run still closes
%   (sim.finalize writes README.txt and releases the log after the metrics).
%   The split re-reads the 25 hourly profiles of every archived day among
%   1..n. An archive without FAO56.R_sensor_est, FAO56.residuo_mm,
%   FAO56.sensor_rechazo or the control block gives NaN for what depends on
%   them.
%
%   Fields (seasonal sums over days 1..n unless stated):
%     n_dias                       days summarised
%     riego_mm, lluvia_mm          irrigation and rainfall [mm]; entrada_mm their sum
%     n_eventos                    days with irrigation
%     T_act_mm, E_act_mm           actual transpiration and soil evaporation of the
%                                  reference plant [mm]; T_pot_mm, E_pot_mm, the potential
%                                  ones the forcing imposed on it [mm]
%     DP_rz_mm, DP_mm, RO_mm       drainage below the root zone, flux through the
%                                  column base, surface runoff [mm]
%     deficit_T                    1 - T_act_mm / T_pot_mm [-]
%     dias_estres                  days whose daily T_act / T_pot is below 0.99
%     dias_bajo_RAW                days whose end-of-day reference reserve lies
%                                  below the set-point R_RAW (adherence to the
%                                  model set-point, not crop damage)
%     frac_drenaje                 DP_rz_mm / entrada_mm [-]
%     ratio_T                      T_act_mm / entrada_mm [-]
%     riego_por_T                  riego_mm / T_act_mm [mm per mm]
%     RMSE_ctrl, bias_ctrl         error [mm] of the reserve the controller received
%                                  on day k against the reference reserve at the close
%                                  of day k-1, days 2..n. NaN when the controlled
%                                  variable is not R (theta or h at a probe)
%     n_rechazos                   probe readings rejected by the plausibility control
%     RMSE_rec, bias_rec           passive end-of-day reconstruction error [mm] of the
%                                  soft sensor, computed the same way in every mode
%     series                       the daily series behind them: Ie_mm, Prec_mm,
%                                  R_ref, R_ctrl, R_RAW, R_hat, T_act_d, DP_mm,
%                                  DP_rz_mm, residuo_mm
%     deficit_humedo, deficit_seco deficit_T split on the wet side of Feddes (h above
%                                  POpt) and on the dry side (h below h3), scaled to
%                                  deficit_T with the reconstructed proportion
%     cierre_feddes                reconstructed over actual deficit of that split
%     saltados_feddes              days the split could not process
%     horas_feddes                 hours behind the split; 0 when not computed
%     nota_feddes                  why the split was not computed when reading the
%                                  archived outputs failed; "" otherwise
%
%   Two of the series are not archived as such and are taken back from what
%   is. R_ctrl is results.control.y, the value the controller received
%   (sim.run_controller), when the controlled variable is R. R_RAW is rebuilt
%   with the expressions and the rule of sim.prepare_daily_forcing, which
%   builds the set-point of day k from day k-1 only: the archived p of the
%   previous day (forcing.p_real; Cf.p_base on day 1), the rooting depth of
%   the day (forcing.Zr_cm), the FAO soil (Cf.theta_fc, Cf.theta_wp) and,
%   under raw_mode "theta_P2H", the potential transpiration of the previous
%   day (forcing.T_pot_mm; r2H, which gives P2H, on day 1) through
%   fao.feddes_stress_theta. test_sim/t6_control_metrics.m checks both
%   branches against the loop on a three-day run.
%
%   RMSE_ctrl is measured along the run's OWN trajectory: each feedback mode
%   irrigates differently, so it does not compare reconstructions across
%   modes. For that, evaluate the mappings passively on a single trajectory
%   (evaluate_sensor_estimator.m). The split is read only when
%   utils.deficit_split_readable says so: closure within 10 % of 1 and no day
%   left out.
%
%   See also sim.compute_metrics, measure_control_effect,
%   utils.report_control_effect, utils.deficit_split_readable,
%   hydrus.split_uptake_deficit.

if nargin < 4; Ch = []; end
if nargin < 5; Cf = []; end
if nargin < 6; run_dir = ''; end

idx = 1:n;
S.n_dias = n;

% --- Agua que entra ---
S.riego_mm   = sum(results.forcing.Ie_mm(idx));
S.lluvia_mm  = sum(results.forcing.Prec_mm(idx));
S.n_eventos  = nnz(results.forcing.Ie_mm(idx) > 0);
S.entrada_mm = S.riego_mm + S.lluvia_mm;

% --- Agua que sale ---
T_act_d = sum(results.hydrus.ET.T_act_h(idx,:), 2);
E_act_d = sum(results.hydrus.ET.E_act_h(idx,:), 2);
S.T_act_mm = sum(T_act_d);
S.E_act_mm = sum(E_act_d);
S.T_pot_mm = sum(results.forcing.T_pot_mm(idx));
S.E_pot_mm = sum(results.forcing.E_pot_mm(idx));
% Drenaje bajo la ZONA RADICULAR: es el que un controlador puede evitar. El del
% fondo de la columna (DP_mm) mezcla el efecto del controlador con el vaciado
% del perfil profundo y responde con retardo, cuando responde.
S.DP_rz_mm = sum(results.hydrus.coupling.DP_rz_mm(idx), 'omitnan');
S.DP_mm    = sum(results.hydrus.coupling.DP_mm(idx), 'omitnan');
S.RO_mm    = sum(results.hydrus.coupling.RO_mm(idx), 'omitnan');

% --- Estres: deficit relativo de transpiracion medido en la PLANTA ---
% Es el criterio fisico, independiente del umbral de cualquier modelo: cuanta
% de la transpiracion potencial se ha perdido, por falta o por exceso de agua
% (lados seco y humedo de Feddes; su reparto, en deficit_seco y deficit_humedo).
S.deficit_T = 1 - S.T_act_mm / S.T_pot_mm;
ratio_d = T_act_d ./ max(results.forcing.T_pot_mm(idx), eps);
S.dias_estres = nnz(ratio_d < 0.99);

% --- Estres segun el criterio FAO aplicado al estado de referencia ---
% R_RAW no se archiva como tal: se reconstruye con las expresiones de
% sim.prepare_daily_forcing (la consigna del dia k, con lo archivado del dia
% k-1) a partir de lo que si queda archivado. Si falta
% algo, el recuento es NaN y no cero: un umbral que no se pudo rehacer no es
% un umbral que nunca se cruzo.
R_ref = results.hydrus.coupling.R_mm(idx);
R_RAW = local_R_RAW(Cs, results, idx, Ch, Cf);
if all(isfinite(R_RAW))
    S.dias_bajo_RAW = nnz(R_ref < R_RAW);
else
    S.dias_bajo_RAW = NaN;
end

% --- Eficiencia ---
S.frac_drenaje  = S.DP_rz_mm / S.entrada_mm;      % agua perdida bajo las raices
S.ratio_T       = S.T_act_mm / S.entrada_mm;      % agua que llega a transpirar
S.riego_por_T   = S.riego_mm / S.T_act_mm;        % mm regados por mm transpirado

% --- Error de la variable que consume el controlador ---
% R_ctrl(k) es el estado con el que se decide el dia k, es decir el valor con
% que se cerro el dia k-1; se compara con la referencia de ese mismo instante.
% results.control.y es ese valor cuando la variable controlada es R; con theta
% o h el controlador recibe otra magnitud y el error en reserva no existe.
R_ctrl = local_R_ctrl(results, idx);
if n >= 2 && all(isfinite(R_ctrl(2:n)))
    e = R_ctrl(2:n) - R_ref(1:n-1);
    S.RMSE_ctrl = sqrt(mean(e.^2));
    S.bias_ctrl = mean(e);
else
    S.RMSE_ctrl = NaN;  S.bias_ctrl = NaN;
end

% --- Lecturas de sonda rechazadas por implausibles (0 = aceptada) ---
% Un dia rechazado es un dia sin realimentacion pese al feedback_mode declarado.
if isfield(results.FAO56, 'sensor_rechazo')
    S.n_rechazos = nnz(results.FAO56.sensor_rechazo(idx) > 0);
else
    S.n_rechazos = 0;
end

% --- Error de reconstruccion del sensor (pasivo en todos los modos) ---
R_hat = local_serie(results.FAO56, 'R_sensor_est', idx);
m = isfinite(R_hat) & isfinite(R_ref);
if any(m)
    S.RMSE_rec = sqrt(mean((R_hat(m) - R_ref(m)).^2));
    S.bias_rec = mean(R_hat(m) - R_ref(m));
else
    S.RMSE_rec = NaN;  S.bias_rec = NaN;
end

S.series = struct('Ie_mm', results.forcing.Ie_mm(idx), ...
                  'Prec_mm', results.forcing.Prec_mm(idx), ...
                  'R_ref', R_ref, 'R_ctrl', R_ctrl, 'R_RAW', R_RAW, ...
                  'R_hat', R_hat, 'T_act_d', T_act_d, ...
                  'DP_mm', results.hydrus.coupling.DP_mm(idx), ...
                  'DP_rz_mm', results.hydrus.coupling.DP_rz_mm(idx), ...
                  'residuo_mm', local_serie(results.FAO56, 'residuo_mm', idx));
% residuo_mm: residuo diario del balance FAO-56 del modelo de planta. Un brazo
% de measure_control_effect.m no escribe results_complete.mat, asi que sin
% esto su residuo solo quedaria en su execution.log.

% --- Reparto del deficit por EXCESO y por FALTA de agua ---
% Juntarlos en una sola cifra mezcla encharcar con dejar sin agua.
% hydrus.split_uptake_deficit lo reconstruye hora a hora de los perfiles
% archivados; el reparto se escala a deficit_T con la proporcion reconstruida,
% y el cierre de esa reconstruccion queda anotado junto a los dias que no pudo
% procesar. Sumas sin omitir NaN: un valor que falte deja el reparto en NaN, a
% la vista, en vez de convertirlo en cero.
S.deficit_humedo  = NaN;
S.deficit_seco    = NaN;
S.cierre_feddes   = NaN;
S.saltados_feddes = [];
S.horas_feddes    = 0;
S.nota_feddes     = "";
if local_reparto_activo(Cs) && ~isempty(run_dir) && ~isempty(Ch) && ~isempty(Cf)
    % Un fallo al leer las salidas archivadas no debe impedir que la corrida
    % se cierre (README.txt y el log se escriben despues de las metricas).
    try
        [Hs, ~, mS] = hydrus.split_uptake_deficit(char(run_dir), Ch.selector_in.G.Feddes, Cf);
        % Solo las horas de los dias resumidos: la carpeta puede guardar mas.
        en = Hs.dia <= n;
        S.saltados_feddes = mS.saltados(mS.saltados <= n);
        S.horas_feddes    = nnz(en);
        if any(en)
            rec = sum(Hs.rec(en));
            if ~isfinite(rec)
                S.deficit_humedo = NaN;
                S.deficit_seco   = NaN;
            elseif rec > 0
                S.deficit_humedo = S.deficit_T * sum(Hs.hum(en)) / rec;
                S.deficit_seco   = S.deficit_T * sum(Hs.sec(en)) / rec;
            else
                S.deficit_humedo = 0;
                S.deficit_seco   = 0;
            end
            S.cierre_feddes = rec / max(sum(Hs.real(en)), eps);
        end
    catch err
        S.nota_feddes = string(err.message);
        warning('sim_riego:metrics', ...
                'Reparto humedo/seco del deficit no calculado (%s): %s', run_dir, err.message);
    end
end

end


function R_ctrl = local_R_ctrl(results, idx)
%LOCAL_R_CTRL  The reserve the controller received each day, from the archive.
%   results.control.y holds what the slot received (sim.run_controller); it is
%   the reserve only when the controlled variable is R. An archive without the
%   block, or a controller on theta or h, gives NaN.
R_ctrl = nan(numel(idx), 1);
if isfield(results, 'control') && isfield(results.control, 'y') && ...
        isfield(results.control, 'variable') && isfield(results.control.variable, 'name') && ...
        string(results.control.variable.name) == "R"
    R_ctrl = results.control.y(idx);
    R_ctrl = R_ctrl(:);
end
end


function R_RAW = local_R_RAW(Cs, results, idx, Ch, Cf)
%LOCAL_R_RAW  The set-point R_RAW of each day, rebuilt as sim.prepare_daily_forcing
%   builds it: the same expressions in the same order, from the archived p of
%   the PREVIOUS day (p_base on day 1) or, under "theta_P2H", its potential
%   transpiration (r2H, which gives P2H, on day 1), the rooting depth of the
%   day and the FAO soil, so that the values are the ones the controller
%   compared its variable with. NaN when Cf is missing.
R_RAW = nan(numel(idx), 1);
if isempty(Cf) || ~isfield(results.forcing, 'p_real') || ~isfield(results.forcing, 'Zr_cm')
    return;
end
Zr_m   = results.forcing.Zr_cm(idx) / 100;
TAW_mm = 1000*(Cf.theta_fc - Cf.theta_wp) * Zr_m;
if isfield(Cs, 'controlador') && isfield(Cs.controlador, 'raw_mode') && ...
        string(Cs.controlador.raw_mode) == "theta_P2H"
    if isempty(Ch); return; end
    T_pot = results.forcing.T_pot_mm;
    for i = 1:numel(idx)
        if idx(i) == 1
            Tp_cm_d = Ch.selector_in.G.Feddes.r2H;
        else
            Tp_cm_d = T_pot(idx(i) - 1) / 10;
        end
        theta_P2 = fao.feddes_stress_theta(Tp_cm_d, Ch, Cf);
        R_RAW(i) = 1000*(theta_P2 - Cf.theta_wp) * Zr_m(i);
    end
else
    % p_ant(d) es la p del dia d-1, y p_base el dia 1: la de la consigna.
    p_ant = [Cf.p_base; results.forcing.p_real(:)];
    p = p_ant(idx);
    R_RAW = (1 - p(:)) .* TAW_mm(:);
end
end


function v = local_serie(F, campo, idx)
%LOCAL_SERIE  A daily series of results.FAO56, or NaN when the archive predates it.
if isfield(F, campo)
    v = F.(campo)(idx);
    v = v(:);
else
    v = nan(numel(idx), 1);
end
end


function activo = local_reparto_activo(Cs)
%LOCAL_REPARTO_ACTIVO  Cs.metrics.reparto_feddes; a Cs without it counts as on.
activo = true;
if isfield(Cs, 'metrics') && isfield(Cs.metrics, 'reparto_feddes')
    activo = logical(Cs.metrics.reparto_feddes);
end
end
