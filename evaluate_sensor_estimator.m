%% EVALUATE_SENSOR_ESTIMATOR
%  Evaluates the already calibrated coefficients over an evaluation season,
%  normally different from the calibration one.
%
%  Runs the season in open loop - the reconstruction is computed but not fed
%  back, so the plant trajectory is the same for every set of coefficients -
%  and applies the coefficients stored in +cfg/sensor_estimator_coeffs.m for
%  the case (M1: a, b; M5: zr5), fitted on end-of-day pairs, and the
%  uncalibrated reading (a = 1, b = 0). Each is measured at the end of the day,
%  which is what the loop consumes, and, as information, on the hourly pairs,
%  where the observer applies the same coefficients hour by hour. Unlike the
%  figures the calibration prints, which are IN-SAMPLE, these are OUT OF SAMPLE
%  whenever the season differs from the calibration one.
%
%  The results are saved automatically into the run folder, as
%  evaluation_sensor_estimator.txt and .mat.
%
%  NOTE: this script does NOT clear the workspace, since it can be run through
%  run() from a test.

root = fileparts(which('evaluate_sensor_estimator'));
if isempty(root); root = pwd; end
addpath(root);

%% --- Caso de evaluacion (editar aqui) ---
% La temporada canonica: el mes 4 de la biblioteca se calibra en 01-04-2023,
% asi que evaluar aqui es fuera de muestra.
evalc_case.ubicacion   = "sevilla_bioalverde";
evalc_case.cultivo     = "lechuga";
evalc_case.siembra     = "01-04-2022";
evalc_case.controlador = "pulse";

%% --- Coeficientes calibrados ---
coeffs_file = fullfile(root, '+cfg', 'sensor_estimator_coeffs.m');
assert(exist(coeffs_file,'file')==2, 'sim_riego:evaluacion', ...
    'No existe %s. Ejecute primero calibrate_sensor_estimator.m.', coeffs_file);

% El fichero de coeficientes se REGENERA por la calibracion, pero MATLAB
% mantiene en memoria la version ya compilada: sin refrescar, una evaluacion
% lanzada tras una calibracion en la misma sesion usaria los coeficientes
% ANTIGUOS sin avisar.
clear functions;  %#ok<CLFUNC>
rehash;
% La biblioteca guarda un juego por regimen: se pide el del caso que se evalua.
mes_eval = month(datetime(evalc_case.siembra, 'InputFormat', 'dd-MM-yyyy'));
[a_d, b_d, meta] = cfg.pick_estimator_coeffs(evalc_case.cultivo, mes_eval);

fprintf('\nCoeficientes en evaluacion (calibrados en: %s)\n', string(meta.season));
fprintf('  M1: a=%.5f b=%.5f\n', a_d, b_d);

es_fuera_de_muestra = ~(string(meta.crop) == evalc_case.cultivo && ...
                        string(meta.planting_date) == evalc_case.siembra);
if ~es_fuera_de_muestra
    warning('sim_riego:evaluacion', ...
        ['La temporada de evaluacion coincide con la de calibracion: los numeros ' ...
         'son IN-SAMPLE y miden el ajuste, no la capacidad de transferencia.']);
end

%% --- Corrida de la temporada de evaluacion ---
P = sim.collect_estimator_pairs(evalc_case.ubicacion, evalc_case.cultivo, ...
                                evalc_case.siembra, evalc_case.controlador);

ev = @(a_, b_, ths, thb, Zr, msk) fao.estimator_scores(a_, b_, ths, thb, Zr, msk, P.Cf.theta_wp);

s_dd = ev(a_d, b_d, P.theta_s_d, P.theta_bar_d, P.Zr_d, P.valid_d);
s_dh = ev(a_d, b_d, P.theta_s_h, P.theta_bar_h, P.Zr_h, P.valid_h);

% Referencia: identidad (a=1, b=0), es decir suponer que el sensor representa
% exactamente la media de la zona radicular. Cuantifica lo que aporta calibrar.
s_id_d = ev(1.0, 0.0, P.theta_s_d, P.theta_bar_d, P.Zr_d, P.valid_d);
s_id_h = ev(1.0, 0.0, P.theta_s_h, P.theta_bar_h, P.Zr_h, P.valid_h);

% Segundo plug-in del slot: M5, solo la pendiente depende de Zr (d = 0 en la funcion).
tiene_zr5 = isfield(meta, 'zr5');
if tiene_zr5
    w_d = local_scores_zr(setfield(meta.zr5, 'd', 0), P.theta_s_d, P.theta_bar_d, P.Zr_d, P.valid_d, P.Cf.theta_wp); %#ok<SFLD>
    w_h = local_scores_zr(setfield(meta.zr5, 'd', 0), P.theta_s_h, P.theta_bar_h, P.Zr_h, P.valid_h, P.Cf.theta_wp); %#ok<SFLD>
end

%% --- Informe ---
if es_fuera_de_muestra; tipo = 'FUERA DE MUESTRA'; else; tipo = 'IN-SAMPLE'; end
fprintf('\n=== Evaluacion sensor_estimator (%s, siembra %s) — %s ===\n', ...
        evalc_case.cultivo, evalc_case.siembra, tipo);
fprintf('  dias evaluados: %d   pares horarios: %d\n', P.n_done, nnz(P.valid_h));
fprintf('\n  RMSE en reserva [mm]:\n');
fprintf('    %-24s %-14s %-14s\n', '', 'en FIN DE DIA', 'en HORARIO');
fprintf('    %-24s %-14.3f %-14.3f\n', 'affine (M1)',  s_dd.RMSE_R, s_dh.RMSE_R);
fprintf('    %-24s %-14.3f %-14.3f\n', 'sin calibrar (a=1,b=0)', s_id_d.RMSE_R, s_id_h.RMSE_R);
if tiene_zr5
    fprintf('    %-24s %-14.3f %-14.3f\n', 'affine_zr_slope (M5)', w_d.RMSE_R, w_h.RMSE_R);
end
fprintf('\n  Sesgo en reserva [mm]:\n');
fprintf('    %-24s %-14.3f %-14.3f\n', 'affine (M1)',  s_dd.bias_R, s_dh.bias_R);
fprintf('    %-24s %-14.3f %-14.3f\n', 'sin calibrar (a=1,b=0)', s_id_d.bias_R, s_id_h.bias_R);
if tiene_zr5
    fprintf('    %-24s %-14.3f %-14.3f\n', 'affine_zr_slope (M5)', w_d.bias_R, w_h.bias_R);
end
fprintf('\n  El LAZO consume la columna "en FIN DE DIA"; la horaria es informacion.\n');

%% --- Guardado automatico en la carpeta de la corrida ---
txt_path = fullfile(P.run_dir, 'evaluation_sensor_estimator.txt');
fid = fopen(txt_path, 'w');
if fid < 0
    warning('sim_riego:evaluacion', 'No se pudo escribir %s', txt_path);
else
    fprintf(fid, ['sensor_estimator evaluation (%s)\n' ...
        'evaluation: location=%s crop=%s planting_date=%s controller=%s\n' ...
        'calibration: %s\n' ...
        'days=%d hourly_pairs=%d\n\n' ...
        'coeffs M1: a=%.6f b=%.6f (fitted on end-of-day pairs)\n\n' ...
        'RMSE_R_mm            end-of-day    hourly (information)\n' ...
        '  affine (M1)        %-13.4f %-13.4f\n' ...
        '  uncalibrated       %-13.4f %-13.4f\n\n' ...
        'bias_R_mm            end-of-day    hourly (information)\n' ...
        '  affine (M1)        %-13.4f %-13.4f\n' ...
        '  uncalibrated       %-13.4f %-13.4f\n'], ...
        tipo, evalc_case.ubicacion, evalc_case.cultivo, evalc_case.siembra, ...
        evalc_case.controlador, string(meta.season), P.n_done, nnz(P.valid_h), ...
        a_d, b_d, ...
        s_dd.RMSE_R, s_dh.RMSE_R, s_id_d.RMSE_R, s_id_h.RMSE_R, ...
        s_dd.bias_R, s_dh.bias_R, s_id_d.bias_R, s_id_h.bias_R);
    fclose(fid);
    fprintf('  -> informe en %s\n', txt_path);
end

mat_path = fullfile(P.run_dir, 'evaluation_sensor_estimator.mat');
evaluation = struct('case', evalc_case, 'calibration_meta', meta, ...
                    'coeffs', struct('a', a_d, 'b', b_d), ...
                    'scores', struct('affine_on_eod', s_dd, 'affine_on_hourly', s_dh, ...
                                     'uncalibrated_on_eod', s_id_d, ...
                                     'uncalibrated_on_hourly', s_id_h), ...
                    'pairs', struct('theta_s_d', P.theta_s_d, 'theta_bar_d', P.theta_bar_d, ...
                                    'Zr_d', P.Zr_d, 'theta_s_h', P.theta_s_h, ...
                                    'theta_bar_h', P.theta_bar_h, 'Zr_h', P.Zr_h), ...
                    'out_of_sample', es_fuera_de_muestra, 'n_days', P.n_done);
if tiene_zr5
    evaluation.scores.zr5_on_eod    = w_d;
    evaluation.scores.zr5_on_hourly = w_h;
    evaluation.coeffs.zr5           = meta.zr5;
end
save(mat_path, 'evaluation');
fprintf('  -> datos en %s\n', mat_path);

%% --- Metricas del modelo dependiente de Zr ---
function s = local_scores_zr(p, theta_s, theta_bar, Zr_m, msk, theta_wp)
theta_hat = (p.a + p.c*Zr_m) .* theta_s + (p.b + p.d*Zr_m);
R_hat = 1000 * Zr_m .* (theta_hat - theta_wp);
R_ref = 1000 * Zr_m .* (theta_bar - theta_wp);
res   = theta_bar(msk) - theta_hat(msk);
SStot = sum((theta_bar(msk) - mean(theta_bar(msk))).^2);
s.R2         = 1 - sum(res.^2)/SStot;
s.RMSE_theta = sqrt(mean(res.^2));
s.RMSE_R     = sqrt(mean((R_hat(msk) - R_ref(msk)).^2));
s.bias_R     = mean(R_hat(msk) - R_ref(msk));
end
