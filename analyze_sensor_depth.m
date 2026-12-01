%% ANALYZE_SENSOR_DEPTH
%  Analyses the sweep produced by sweep_sensor_depth.m: for each sensor depth
%  and each variant of the calibration map, it fits on the CALIBRATION season
%  and evaluates on the EVALUATION season, out of sample.
%
%  It runs no simulation: it works on the pairs already collected, so trying a
%  new variant of the map costs seconds.
%
%  MAP VARIANTS (theta_bar estimated from the reading theta_s):
%    M1 affine       theta_bar = a*theta_s + b
%    M2 with Zr      theta_bar = a*theta_s + b + c*Zr
%    M3 interaction  theta_bar = (a + c*Zr)*theta_s + (b + d*Zr)
%    M4 piecewise    M1 fitted separately within thirds of Zr
%    M5 slope-Zr     theta_bar = (a + c*Zr)*theta_s + b
%    M0 identity     theta_bar = theta_s, the reference of not calibrating
%
%  M5 lets only the slope depend on rooting depth. Over a season Zr grows
%  almost linearly with time, so any term in Zr also absorbs the drift of the
%  season; M5 keeps one such term instead of M3's two.
%
%  The variable `sweep_file` in the workspace, if set, names the sweep to read
%  and the analysis is saved next to it as analyze_<name>.mat; otherwise
%  results/sweep_sensor_depth.mat and results/analyze_sensor_depth.mat.
%
%  CRITERION. The error is reported as a reserve [mm], the quantity the
%  controller consumes, and separately at END OF DAY, which governs the loop,
%  and HOURLY, which is the evolution. The reference reserve is built with the
%  SAME rooting depth as the estimated one, so that the error is attributable
%  to the map and not to Zr.
%
%  WARNING. The hourly samples are autocorrelated: the effective N is far below
%  the nominal N. The R2 values are descriptive; do not derive confidence
%  intervals from them.

root = fileparts(which('analyze_sensor_depth'));
if isempty(root); root = pwd; end
addpath(root);

if exist('sweep_file', 'var') && strlength(string(sweep_file)) > 0
    fichero = char(sweep_file);
    [dir_s, nom_s] = fileparts(fichero);
    guardar = fullfile(dir_s, ['analyze_' nom_s '.mat']);
else
    fichero = fullfile(root, 'results', 'sweep_sensor_depth.mat');
    guardar = fullfile(root, 'results', 'analyze_sensor_depth.mat');
end
assert(exist(fichero,'file')==2, 'sim_riego:barrido', ...
    'No existe %s. Ejecute antes sweep_sensor_depth.m.', fichero);
S = load(fichero);  sweep = S.sweep;

Tc = sweep.temporadas.t1;   % calibracion: ajusta los coeficientes
Tv = sweep.temporadas.t2;   % validacion : elige profundidad y variante
theta_wp = Tc.theta_wp;
z  = sweep.profundidades_cm;

% El TEST solo se usa al final, para reportar la combinacion ya elegida.
tiene_test = isfield(sweep.temporadas, 't3');
if tiene_test; Tt = sweep.temporadas.t3; end

fprintf('\nCalibracion: %s (%d dias, %d riegos)\n', Tc.siembra, Tc.n_done, Tc.n_riegos);
fprintf('Validacion : %s (%d dias, %d riegos)  <- decide profundidad y variante\n', ...
        Tv.siembra, Tv.n_done, Tv.n_riegos);
if tiene_test
    fprintf('Test       : %s (%d dias, %d riegos)  <- solo para el reporte final\n', ...
            Tt.siembra, Tt.n_done, Tt.n_riegos);
end

variantes = {'M0 identidad','M1 afin','M2 con Zr','M3 interaccion','M4 por tramos','M5 pendiente Zr'};

% Resultados: RMSE y sesgo en fin de dia y en horario
RMSE_eod = nan(numel(z), numel(variantes));
BIAS_eod = nan(numel(z), numel(variantes));
RMSE_h   = nan(numel(z), numel(variantes));

for iz = 1:numel(z)
    % --- pares de calibracion y evaluacion para esta profundidad ---
    [cs_e, cb_e, cz_e] = local_pares(Tc, iz, true);    % fin de dia, calibracion
    [cs_h, cb_h, cz_h] = local_pares(Tc, iz, false);   % horario,    calibracion
    [es_e, eb_e, ez_e] = local_pares(Tv, iz, true);    % fin de dia, validacion
    [es_h, eb_h, ez_h] = local_pares(Tv, iz, false);   % horario,    validacion

    for iv = 1:numel(variantes)
        % Se ajusta en el regimen en que se aplicara cada columna:
        % fin de dia con pares de fin de dia; horario con pares horarios.
        P_e = local_ajustar(iv, cs_e, cb_e, cz_e);
        P_h = local_ajustar(iv, cs_h, cb_h, cz_h);

        thh_e = local_aplicar(iv, P_e, es_e, ez_e);
        thh_h = local_aplicar(iv, P_h, es_h, ez_h);

        R_hat_e = 1000 * ez_e .* (thh_e - theta_wp);
        R_ref_e = 1000 * ez_e .* (eb_e  - theta_wp);
        R_hat_h = 1000 * ez_h .* (thh_h - theta_wp);
        R_ref_h = 1000 * ez_h .* (eb_h  - theta_wp);

        RMSE_eod(iz,iv) = sqrt(mean((R_hat_e - R_ref_e).^2, 'omitnan'));
        BIAS_eod(iz,iv) = mean(R_hat_e - R_ref_e, 'omitnan');
        RMSE_h(iz,iv)   = sqrt(mean((R_hat_h - R_ref_h).^2, 'omitnan'));
    end
end

%% --- Informe sobre VALIDACION (aqui se decide) ---
fprintf('\n=== VALIDACION — RMSE en reserva, FIN DE DIA [mm] ===\n');
local_tabla(z, variantes, RMSE_eod);
fprintf('\n=== VALIDACION — Sesgo en reserva, FIN DE DIA [mm] ===\n');
local_tabla(z, variantes, BIAS_eod);
fprintf('\n=== VALIDACION — RMSE en reserva, HORARIO [mm] ===\n');
local_tabla(z, variantes, RMSE_h);

[best_val, idx] = min(RMSE_eod(:));
[iz_b, iv_b] = ind2sub(size(RMSE_eod), idx);
fprintf('\nElegido sobre VALIDACION: %d cm + %s (RMSE %.3f mm)\n', ...
        z(iz_b), variantes{iv_b}, best_val);

%% --- Reporte final sobre TEST (no interviene en la eleccion) ---
if tiene_test
    fprintf('\n=== TEST (%s) — combinacion ya elegida, sin haber influido en ella ===\n', ...
            Tt.siembra);
    [ts_e, tb_e, tz_e] = local_pares(Tt, iz_b, true);
    [ts_h, tb_h, tz_h] = local_pares(Tt, iz_b, false);
    [cs_e2, cb_e2, cz_e2] = local_pares(Tc, iz_b, true);
    [cs_h2, cb_h2, cz_h2] = local_pares(Tc, iz_b, false);

    P_e = local_ajustar(iv_b, cs_e2, cb_e2, cz_e2);   % coeficientes de CALIBRACION
    P_h = local_ajustar(iv_b, cs_h2, cb_h2, cz_h2);
    th_e = local_aplicar(iv_b, P_e, ts_e, tz_e);
    th_h = local_aplicar(iv_b, P_h, ts_h, tz_h);

    R_hat_e = 1000*tz_e.*(th_e - theta_wp);  R_ref_e = 1000*tz_e.*(tb_e - theta_wp);
    R_hat_h = 1000*tz_h.*(th_h - theta_wp);  R_ref_h = 1000*tz_h.*(tb_h - theta_wp);

    % Referencia obligada: no calibrar, a la misma profundidad
    R_id_e = 1000*tz_e.*(ts_e - theta_wp);
    R_id_h = 1000*tz_h.*(ts_h - theta_wp);

    test.rmse_eod      = sqrt(mean((R_hat_e - R_ref_e).^2, 'omitnan'));
    test.bias_eod      = mean(R_hat_e - R_ref_e, 'omitnan');
    test.rmse_h        = sqrt(mean((R_hat_h - R_ref_h).^2, 'omitnan'));
    test.rmse_eod_id   = sqrt(mean((R_id_e - R_ref_e).^2, 'omitnan'));
    test.bias_eod_id   = mean(R_id_e - R_ref_e, 'omitnan');
    test.rmse_h_id     = sqrt(mean((R_id_h - R_ref_h).^2, 'omitnan'));

    fprintf('  %-26s %-12s %-12s %-12s\n', '', 'RMSE eod', 'sesgo eod', 'RMSE horario');
    fprintf('  %-26s %-12.3f %-12.3f %-12.3f\n', variantes{iv_b}, ...
            test.rmse_eod, test.bias_eod, test.rmse_h);
    fprintf('  %-26s %-12.3f %-12.3f %-12.3f\n', 'sin calibrar (referencia)', ...
            test.rmse_eod_id, test.bias_eod_id, test.rmse_h_id);
    if test.rmse_eod < test.rmse_eod_id
        fprintf('  -> la calibracion aporta en TEST (%.1f %% menos de RMSE)\n', ...
                100*(1 - test.rmse_eod/test.rmse_eod_id));
    else
        fprintf('  -> ATENCION: en TEST la calibracion NO bate a no calibrar\n');
    end
else
    test = struct();
end

analisis = struct('profundidades_cm', z, 'variantes', {variantes}, ...
                  'RMSE_eod', RMSE_eod, 'BIAS_eod', BIAS_eod, 'RMSE_h', RMSE_h, ...
                  'calibracion', Tc.siembra, 'validacion', Tv.siembra, ...
                  'elegido_z_cm', z(iz_b), 'elegido_variante', variantes{iv_b}, ...
                  'test', test);
save(guardar, 'analisis');
fprintf('\nResultados en %s\n', guardar);

%% ================= funciones locales =================

function [ths, thb, zr] = local_pares(T, iz, fin_de_dia)
if fin_de_dia
    ths = T.theta_s_h(:, 24, iz);
    thb = T.theta_bar_h(:, 24);
    zr  = T.Zr_h(:, 24);
else
    ths = reshape(T.theta_s_h(:,:,iz).', [], 1);
    thb = reshape(T.theta_bar_h.',        [], 1);
    zr  = reshape(T.Zr_h.',               [], 1);
end
ths = ths(:); thb = thb(:); zr = zr(:);
ok = isfinite(ths) & isfinite(thb) & isfinite(zr);
ths = ths(ok); thb = thb(ok); zr = zr(ok);
end

function P = local_ajustar(iv, ths, thb, zr)
switch iv
    case 1                                  % identidad
        P = [];
    case 2                                  % afin
        P = [ths, ones(size(ths))] \ thb;
    case 3                                  % con Zr
        P = [ths, ones(size(ths)), zr] \ thb;
    case 4                                  % interaccion
        P = [ths, ones(size(ths)), zr.*ths, zr] \ thb;
    case 5                                  % por tramos de Zr
        q = quantile(zr, [1/3 2/3]);
        P.q = q;
        grupos = {zr<=q(1), zr>q(1)&zr<=q(2), zr>q(2)};
        P.beta = nan(2,3);
        for g = 1:3
            m = grupos{g};
            if nnz(m) >= 2
                P.beta(:,g) = [ths(m), ones(nnz(m),1)] \ thb(m);
            end
        end
        % Tramos vacios (p. ej. Zr saturado) heredan el ajuste global
        glob = [ths, ones(size(ths))] \ thb;
        for g = 1:3
            if any(~isfinite(P.beta(:,g))); P.beta(:,g) = glob; end
        end
    case 6                                  % M5: solo la pendiente depende de Zr
        P = [ths, ones(size(ths)), zr.*ths] \ thb;
end
end

function thh = local_aplicar(iv, P, ths, zr)
switch iv
    case 1
        thh = ths;
    case 2
        thh = P(1)*ths + P(2);
    case 3
        thh = P(1)*ths + P(2) + P(3)*zr;
    case 4
        thh = P(1)*ths + P(2) + P(3)*(zr.*ths) + P(4)*zr;
    case 5
        thh = nan(size(ths));
        grupos = {zr<=P.q(1), zr>P.q(1)&zr<=P.q(2), zr>P.q(2)};
        for g = 1:3
            m = grupos{g};
            thh(m) = P.beta(1,g)*ths(m) + P.beta(2,g);
        end
    case 6
        thh = (P(1) + P(3)*zr).*ths + P(2);
end
end

function local_tabla(z, variantes, M)
fprintf('%-8s', 'z [cm]');
for iv = 1:numel(variantes); fprintf('%-16s', variantes{iv}); end
fprintf('\n%s\n', repmat('-', 1, 8 + 16*numel(variantes)));
for iz = 1:numel(z)
    fprintf('%-8d', z(iz));
    for iv = 1:size(M,2); fprintf('%-16.3f', M(iz,iv)); end
    fprintf('\n');
end
end
