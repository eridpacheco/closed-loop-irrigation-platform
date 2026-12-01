% t2_forecast_load.m - loading the forecasts: structure, content and coverage
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
csv = fullfile(root, 'data', 'clima', 'sevilla_bioalverde', 'tigge_ensemble_2022.csv');
assert(exist(csv,'file')==2, 't2: no existe %s', csv);

% --- caso normal: temporada dentro del archivo
fechas = (datetime(2022,4,1) : datetime(2022,6,14))';
F = clima.load_forecast_tigge(csv, fechas, 0);

assert(numel(F.fecha) == numel(fechas), 't2a: faltan emisiones (%d de %d)', ...
    numel(F.fecha), numel(fechas));
assert(F.H_max >= 3, 't2b: horizonte insuficiente (%d dias)', F.H_max);
assert(all(size(F.P_mm) == [numel(fechas) F.H_max]), 't2c: dimensiones de P_mm');
assert(all(F.P_mm(:) >= 0 | isnan(F.P_mm(:))), 't2d: lluvia prevista negativa');
assert(all(F.ET0_mm(:) > 0), 't2e: ET0 prevista no positiva');
% ET0 de primavera en Sevilla: por encima de 2 mm/dia y por debajo de 12
et0_med = mean(F.ET0_mm(:,1));
assert(et0_med > 2 && et0_med < 12, 't2f: ET0 media implausible (%.2f)', et0_med);

% Viento y humedad minima previstos: los usa el ajuste climatico de Kcb del
% controlador con prevision. Misma forma que la lluvia, sin vacios en los tres
% primeros tramos y en rango fisico.
assert(isequal(size(F.u2), size(F.P_mm)) && isequal(size(F.RHmin), size(F.P_mm)), ...
    't2k: u2/RHmin no tienen la forma de P_mm');
assert(all(isfinite(F.u2(:,1:3)), 'all') && all(isfinite(F.RHmin(:,1:3)), 'all'), ...
    't2l: u2/RHmin con vacios en los tres primeros tramos');
assert(all(F.u2(:,1:3) > 0 & F.u2(:,1:3) < 30, 'all'), 't2m: u2 fuera de rango');
assert(all(F.RHmin(:,1:3) > 0 & F.RHmin(:,1:3) <= 100, 'all'), 't2n: RHmin fuera de rango');

% Las extremas deben salir de los campos mx2t6/mn2t6, no de las instantaneas:
% si el fichero companero desaparece, el sesgo de muestreo entra en silencio.
assert(F.fuente_extremas == "tigge_6h", ...
    't2j: extremas tomadas de %s, se esperaba tigge_6h', F.fuente_extremas);

% --- cobertura insuficiente: debe abortar ANTES de simular. El archivo cubre
%     2022-2024 y el cargador lee un fichero por anio natural, asi que el caso
%     fuera del archivo es un anio sin fichero.
lanzo = false;
try
    clima.load_forecast_tigge(csv, (datetime(2025,4,1):datetime(2025,4,10))', 0);
catch ME
    lanzo = true;
    assert(contains(ME.identifier,'sim_riego'), 't2g: identificador inesperado %s', ME.identifier);
end
assert(lanzo, 't2h: no aborto con una temporada fuera del archivo');

% --- la cadena TIGGE completa: a plazo corto la prevision debe parecerse a lo
%     observado. Se busca SESGO sistematico, no error aleatorio.
hist_csv = fullfile(root, 'data', 'clima', 'sevilla_bioalverde', ...
                    'historico_horario_20220101_20241231.csv');
Th = readtable(hist_csv, 'NumHeaderLines', 5, 'VariableNamingRule','preserve');
th = datetime(Th.time, 'InputFormat','yyyy-MM-dd''T''HH:mm');
dia_h = dateshift(th,'start','day');

P_obs = nan(numel(fechas),1);
for i = 1:numel(fechas)
    m = (dia_h == fechas(i));
    P_obs(i) = sum(Th.precipitation(m));
end

% El tramo 1 es el propio dia de la emision, de 00 a 24 UTC (cabecera de
% clima.load_forecast_tigge): se compara contra la ET0 observada del dia entero.
et0_obs = nan(numel(fechas),1);
for i = 1:numel(fechas)
    m = (dia_h == fechas(i));
    et0_obs(i) = sum(Th.et0_fao_evapotranspiration(m));
end

sesgo_et0 = mean(F.ET0_mm(:,1) - et0_obs);
assert(abs(sesgo_et0) < 1.5, ...
    't2i: sesgo de ET0 a plazo corto demasiado grande (%.2f mm/dia)', sesgo_et0);

fprintf('T2 PASS (%d emisiones, horizonte %d dias, ET0 media dia+1 %.2f mm)\n', ...
    numel(F.fecha), F.H_max, et0_med);
fprintf('    ET0 tramo 1 vs observado del dia: sesgo %+.2f mm/dia\n', sesgo_et0);
fprintf('    lluvia prevista %.1f mm vs observada %.1f mm en la temporada\n', ...
    sum(F.P_mm(:,1),'omitnan'), sum(P_obs));
fprintf('    tramo 1: u2 %.2f-%.2f m/s, RHmin %.1f-%.1f %%\n', ...
    min(F.u2(:,1)), max(F.u2(:,1)), min(F.RHmin(:,1)), max(F.RHmin(:,1)));
