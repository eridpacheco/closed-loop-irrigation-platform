%% CALIBRATE_SENSOR_ESTIMATOR
%  Offline fit of the representativeness map theta_bar = a*theta_s + b against
%  the reference plant's mean root-zone water content, over ONE calibration
%  season, disjoint from the evaluation season. Writes the fitted coefficients
%  to +cfg/sensor_estimator_coeffs.m.
%
%  The coefficients are fitted on pairs of end-of-day theta_s and end-of-day
%  theta_bar, with the daily rooting depth: the loop consumes them, and the
%  controller decides once a day on the end-of-day reserve. Between closes the
%  observer applies the same coefficients hour by hour (results.horario.R_obs);
%  their error on the hourly pairs of the season is printed as information.
%  The hourly pairs (24 per day) are autocorrelated, so their effective sample
%  size is far below their number.
%
%  NOTE: this script does NOT clear the workspace, so that it can also be
%  run through run() from another script, which evaluates in the caller's
%  workspace.

root = fileparts(which('calibrate_sensor_estimator'));
if isempty(root); root = pwd; end
addpath(root);

%% --- Caso de calibracion (editar aqui para calibrar otro cultivo/temporada) ---
% DEBE ser una temporada distinta de aquella en la que se evaluara el
% estimador: calibrar y evaluar sobre los mismos datos mide el ajuste, no la
% capacidad de transferencia.
% Siembra de abril: es la ventana admisible para lechuga (Cuadro 11 de FAO-56)
% con mayor demanda de riego — P/ET0 ~ 0.2 frente a >1 en siembra otonal — y la
% mas parecida entre anos, de modo que calibrar en 2023 y evaluar en 2022 mida
% representatividad y no un cambio de regimen climatico. 2022 es la temporada
% canonica, en la que el estimador se evalua, asi que no puede ser la de
% calibracion.
% `cal` se respeta si ya existe en el workspace, para poder calibrar varias
% temporadas seguidas sin editar el fichero. El caso efectivo se imprime abajo.
if ~exist('cal', 'var')
    cal.ubicacion   = "sevilla_bioalverde";
    cal.cultivo     = "lechuga";
    cal.siembra     = "01-04-2023";
    cal.controlador = "pulse";
end

% Corrida de la temporada de calibracion y recoleccion de los pares
% (sensor, referencia) de fin de dia y horarios. La misma funcion la usa
% evaluate_sensor_estimator.m, de modo que calibracion y evaluacion miden
% exactamente lo mismo.
P = sim.collect_estimator_pairs(cal.ubicacion, cal.cultivo, cal.siembra, cal.controlador);

Cs = P.Cs;  Cf = P.Cf;  run_dir = P.run_dir;  n_done = P.n_done;
% Una temporada interrumpida (HYDRUS fallo o no completo un dia) no entra en la
% biblioteca: sus coeficientes saldrian de una parte de la temporada y
% sustituirian en silencio los del mes. Se comprueba antes de fusionar nada.
assert(n_done == P.n_days, 'sim_riego:calibracion', ...
    ['La temporada de calibracion se interrumpio en el dia %d de %d; no se ' ...
     'fusiona en la biblioteca. Corrida: %s'], n_done + 1, P.n_days, run_dir);
cal.sensor_id    = P.caso.sensor_id;
cal.sensor_depth = P.caso.sensor_depth;
cal.sensor_range = P.caso.sensor_range;

theta_s_d = P.theta_s_d;  theta_bar_d = P.theta_bar_d;  Zr_d = P.Zr_d;
theta_s_h = P.theta_s_h;  theta_bar_h = P.theta_bar_h;  Zr_h = P.Zr_h;
valid_d   = P.valid_d;    valid_h     = P.valid_h;
N_d = nnz(valid_d);
N_h = nnz(valid_h);
assert(N_d >= 2, 'sim_riego:calibracion', 'Pares diarios insuficientes (N=%d).', N_d);

%% --- Ajustes OLS sin pesos (w=1) en espacio de humedad ---
% MODELO "affine" (M1):     theta_bar = a*theta_s + b
p_d = polyfit(theta_s_d(valid_d), theta_bar_d(valid_d), 1);
a_d = p_d(1); b_d = p_d(2);
assert(all(isfinite([a_d b_d])), 'sim_riego:calibracion', ...
    'Ajuste degenerado: coeficientes no finitos.');

% MODELO "affine_zr_slope" (M5): theta_bar = (a + c*Zr)*theta_s + b
% Solo la pendiente depende de Zr. En una temporada Zr crece casi linealmente
% con el tiempo, asi que el termino en Zr absorbe tambien la deriva de la
% temporada. Sigue siendo lineal en los parametros -> misma solucion de minimos
% cuadrados, con regresores [theta_s, 1, Zr*theta_s].
X_d  = [theta_s_d(valid_d), ones(N_d,1), Zr_d(valid_d).*theta_s_d(valid_d)];
r_d  = X_d \ theta_bar_d(valid_d);
assert(all(isfinite(r_d(:))), 'sim_riego:calibracion', ...
    'Ajuste degenerado del modelo M5.');
zr5_d = struct('a', r_d(1), 'b', r_d(2), 'c', r_d(3));

%% --- Error del ajuste, en fin de dia y, como informacion, en horario ---
% La reserva de referencia se construye con el MISMO Zr que la estimada, de
% modo que el error en R sea atribuible solo al mapa afin.
ev = @(a_, b_, ths, thb, Zr, msk) fao.estimator_scores(a_, b_, ths, thb, Zr, msk, Cf.theta_wp);

s_dd = ev(a_d, b_d, theta_s_d, theta_bar_d, Zr_d, valid_d);  % en fin de dia
s_dh = ev(a_d, b_d, theta_s_h, theta_bar_h, Zr_h, valid_h);  % en horario

% M5. La referencia de reserva se construye con el mismo Zr que la estimada
% (igual criterio que fao.estimator_scores).
w_dd = local_scores_zr(setfield(zr5_d, 'd', 0), theta_s_d, theta_bar_d, Zr_d, valid_d, Cf.theta_wp); %#ok<SFLD>

fprintf('\n=== Calibracion sensor_estimator (%s, siembra %s) ===\n', cal.cultivo, cal.siembra);
fprintf('  M1 (affine): a=%.5f b=%.5f  N=%d  R2=%.4f  RMSE_R=%.3f mm\n', ...
        a_d, b_d, N_d, s_dd.R2, s_dd.RMSE_R);
fprintf('  M5 (affine_zr_slope): a=%+.5f b=%+.5f c=%+.5f | RMSE_R=%.3f mm | R2=%.4f\n', ...
        zr5_d.a, zr5_d.b, zr5_d.c, w_dd.RMSE_R, w_dd.R2);
fprintf('  M1 en los %d pares horarios (informacion; horas autocorreladas): RMSE_R=%.3f mm\n', ...
        N_h, s_dh.RMSE_R);

a = a_d;  b = b_d;
N = N_d;  R2 = s_dd.R2;  RMSE_theta = s_dd.RMSE_theta;  RMSE_R = s_dd.RMSE_R;

% --- Escribir +cfg/sensor_estimator_coeffs.m ---
% El fichero guarda una BIBLIOTECA de calibraciones, no una sola: calibrar otra
% temporada NO borra las anteriores. Hace falta porque los coeficientes no son
% transferibles entre regimenes de riego y el caso de estudio usa mas de uno.
% La clave es cultivo + mes de siembra (el ano es la muestra, no el regimen).
% Los metadatos se derivan de las variables reales del caso, nunca de literales:
% son la identidad de la calibracion y `cfg.config` los contrasta contra el caso
% en curso antes de aplicar los coeficientes.
stamp       = char(datetime('now', 'Format', 'yyyy-MM-dd'));
season_str  = sprintf('%s %s', cal.cultivo, cal.siembra);
coeffs_path = fullfile(Cs.paths.root_dir, '+cfg', 'sensor_estimator_coeffs.m');

nuevo = struct();
nuevo.season          = season_str;
nuevo.generated       = stamp;
nuevo.location        = string(cal.ubicacion);
nuevo.crop            = string(cal.cultivo);
nuevo.planting_date   = string(cal.siembra);
nuevo.planting_month  = month(datetime(cal.siembra, 'InputFormat', 'dd-MM-yyyy'));
nuevo.sensor_id       = string(cal.sensor_id);
nuevo.sensor_depth_cm = cal.sensor_depth;
nuevo.sensor_range_cm = cal.sensor_range;
nuevo.a               = a_d;
nuevo.b               = b_d;
nuevo.N               = N_d;
nuevo.R2              = s_dd.R2;
nuevo.RMSE_theta      = s_dd.RMSE_theta;
nuevo.RMSE_R_mm       = s_dd.RMSE_R;
nuevo.daily  = struct('a', a_d, 'b', b_d, 'N', N_d, 'R2', s_dd.R2, ...
                      'RMSE_theta', s_dd.RMSE_theta, 'RMSE_R_mm', s_dd.RMSE_R);
% Modelo "affine_zr_slope" (M5): theta_bar = (a + c*Zr)*theta_s + b.
nuevo.zr5        = zr5_d;
nuevo.zr5.N      = N_d;   nuevo.zr5.R2 = w_dd.R2;   nuevo.zr5.RMSE_R_mm = w_dd.RMSE_R;

% Biblioteca existente. Un fichero que no devuelva una biblioteca (cell array)
% se sustituye por una que solo contiene esta calibracion.
S = {};
if exist(coeffs_path, 'file') == 2
    % Refrescar ANTES de leer, no solo despues de escribir: MATLAB conserva la
    % version compilada del fichero, y el repositorio vive en OneDrive, que
    % puede haberlo actualizado (o un git checkout) con la sesion ya abierta.
    % Fusionar sobre una copia cacheada perderia en silencio los juegos que
    % otra sesion haya anadido.
    clear functions;  %#ok<CLFUNC>
    rehash;
    S_old = cfg.sensor_estimator_coeffs();
    if iscell(S_old)
        S = S_old;
    else
        warning('sim_riego:calibracion', ...
            ['El fichero de coeficientes estaba en el formato antiguo (un solo ' ...
             'juego). Se sustituye por la biblioteca con esta calibracion; las ' ...
             'demas temporadas hay que volver a calibrarlas.']);
    end
end

pos = 0;
for i = 1:numel(S)
    if string(S{i}.crop) == nuevo.crop && S{i}.planting_month == nuevo.planting_month
        pos = i;
        break;
    end
end
if pos == 0
    S{end+1} = nuevo;
    accion = 'anadido';
else
    S{pos} = nuevo;
    accion = 'sustituido';
end
fprintf('\n  Biblioteca de coeficientes: juego %s (%s, mes %d). Total: %d.\n', ...
        accion, nuevo.crop, nuevo.planting_month, numel(S));

% Escritura atomica: se escribe a un temporal y solo se sustituye el fichero
% bueno si todo el proceso ha terminado. Evita dejar coeficientes truncados
% (o ninguno) si algo falla a mitad.
tmp_path = [coeffs_path '.tmp'];
fid = fopen(tmp_path, 'w');
if fid < 0
    error('sim_riego:calibracion', 'No se pudo escribir %s', tmp_path);
end
fprintf(fid, 'function S = sensor_estimator_coeffs()\n');
fprintf(fid, '%%SENSOR_ESTIMATOR_COEFFS Biblioteca de coeficientes (AUTO-GENERADO).\n');
fprintf(fid, '%%  Generado por calibrate_sensor_estimator.m el %s. NO editar a mano.\n', stamp);
fprintf(fid, '%%  Cada elemento de S es una calibracion completa, identificada por cultivo\n');
fprintf(fid, '%%  y mes de siembra. La seleccion la hace cfg.pick_estimator_coeffs: los\n');
fprintf(fid, '%%  coeficientes NO son transferibles entre regimenes de riego.\n');
fprintf(fid, '%%  a, b (M1) y zr5 (M5) se ajustan a pares de fin de dia: el controlador\n');
fprintf(fid, '%%  decide una vez al dia sobre la reserva de fin de dia.\n');
fprintf(fid, 'S = {};\n');
for i = 1:numel(S)
    fprintf(fid, '\n%% --- %s (mes %d) ---\n', S{i}.season, S{i}.planting_month);
    fprintf(fid, 's = struct();\n');
    local_dump(fid, 's', S{i});
    fprintf(fid, 'S{end+1} = s;\n');
end
fprintf(fid, '\nend\n');
fclose(fid);

movefile(tmp_path, coeffs_path, 'f');

% Refrescar el cache de funciones: sin esto, cualquier cfg.config posterior en
% la misma sesion seguiria devolviendo los coeficientes ANTIGUOS.
clear functions;  %#ok<CLFUNC>
rehash;
fprintf('  -> escrito %s\n', coeffs_path);

% --- Nota de diagnostico replicable (queda archivada con la corrida) ---
diag_path = fullfile(run_dir, 'calibration_sensor_estimator.txt');
fid2 = fopen(diag_path, 'w');
if fid2 < 0
    warning('sim_riego:calibracion', 'No se pudo escribir el diagnostico en %s', diag_path);
else
    fprintf(fid2, ['sensor_estimator calibration\n' ...
        'generated=%s\nlocation=%s\ncrop=%s\nplanting_date=%s\n' ...
        'sensor=%s (depth=%.2f cm, range=%.2f cm)\n\n' ...
        '[M1, end of day] a=%.6f b=%.6f N=%d R2=%.6f RMSE_theta=%.6f RMSE_R_mm=%.6f\n' ...
        '[M5, end of day] a=%.6f b=%.6f c=%.6f N=%d R2=%.6f RMSE_R_mm=%.6f\n' ...
        '[M1 on the %d hourly pairs, information] RMSE_R_mm=%.6f\n' ...
        '(the hourly pairs are autocorrelated: their effective number is far below %d)\n'], ...
        stamp, cal.ubicacion, cal.cultivo, cal.siembra, ...
        cal.sensor_id, cal.sensor_depth, cal.sensor_range, ...
        a_d, b_d, N_d, s_dd.R2, s_dd.RMSE_theta, s_dd.RMSE_R, ...
        zr5_d.a, zr5_d.b, zr5_d.c, N_d, w_dd.R2, w_dd.RMSE_R, ...
        N_h, s_dh.RMSE_R, N_h);
    fclose(fid2);
    fprintf('  -> diagnostico en %s\n', diag_path);
end

%% --- Volcado de un juego de coeficientes a codigo MATLAB ---
function local_dump(fid, prefijo, v)
%LOCAL_DUMP Escribe asignaciones "prefijo.campo = literal;" para un struct.
%   Recorre los structs anidados en profundidad. MATLAB crea los niveles
%   intermedios al asignar, asi que no hace falta declararlos.
if isstruct(v)
    campos = fieldnames(v);
    for i = 1:numel(campos)
        local_dump(fid, [prefijo '.' campos{i}], v.(campos{i}));
    end
elseif isstring(v)
    fprintf(fid, '%s = "%s";\n', prefijo, v);
elseif ischar(v)
    fprintf(fid, '%s = ''%s'';\n', prefijo, v);
elseif ~isscalar(v)
    fprintf(fid, '%s = %s;\n', prefijo, mat2str(v, 8));
elseif v == fix(v) && abs(v) < 1e9
    fprintf(fid, '%s = %d;\n', prefijo, v);
else
    fprintf(fid, '%s = %.8g;\n', prefijo, v);
end
end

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
