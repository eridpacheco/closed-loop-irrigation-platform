%% ANALYZE_ROOT_UPTAKE
%  Where does the reference plant actually take up water, and why is it stressed?
%
%  Diagnostic over the HYDRUS profiles archived in results/<run_id>/daily_outputs/.
%  It answers questions that the seasonal metrics cannot:
%
%    1. Does the uptake band follow the configured rooting depth Zr? On the
%       listed days, and summarised over EVERY archived day in
%       root_uptake_banda.txt next to the run.
%    2. On a stressed day, where is the water and where are the roots?
%    3. Does the Feddes reduction alpha, weighted by root density, account for
%       the transpiration actually lost?
%    4. (with ru.estacional = true) Over the WHOLE season, hour by hour: which
%       side of the Feddes curve the transpiration deficit comes from -- WET,
%       h above POpt, or DRY, h below the limiting head h3 -- from which layer,
%       at what relative root-zone reserve and at what demand. It is the
%       question behind "the plant is stressed while the reserve is high".
%
%  Questions 3 and 4 use what the SOLVER sees: the root distribution from the
%  Beta column of PROFILE.DAT (not ROOTDIST.IN, which is not a HYDRUS-1D input)
%  and the limiting head h3 interpolated between P2H and P2L with the potential
%  transpiration rate of that hour, as the HYDRUS-1D 4.17 manual prescribes
%  (Table 12.7, record 5a).
%
%  Question 1 is the check that the solver sees the configured root
%  distribution: with HYDRUS's own root growth model off, HYDRUS-1D reads it
%  from the Beta column of PROFILE.DAT. When Beta is zero on every node of
%  every day, questions 2 to 4 cannot be computed and the script says so.
%
%  Nothing is re-simulated: it reads what the run archived.
%
%  Usage, editing the case below or setting `ru` in the workspace first:
%
%      ru = struct('run_dir', 'results/<run_id>', ...
%                  'dias', [1 20 40 60 75]);
%      analyze_root_uptake
%
%  Question 4 reads the 25 profiles of every archived day (about a minute per
%  season) and writes its report and data next to the run, in
%  root_uptake_estacional.txt and .mat:
%
%      ru.estacional = true;
%
%  Two optional fields refine it. ru.series, the daily series of the arm as
%  measure_control_effect archives them (control_effect.metricas{i}.series),
%  splits the deficit by day type -- irrigated, rained, both, neither -- which
%  separates what an irrigation controller can act on from what it cannot.
%  ru.detalle_dias prints those days hour by hour.
%
%  How question 4 attributes the deficit, and its biases. Uptake is
%  noncompensated (OmegaC = 1): the potential rate Tp is spread with the
%  normalized b(z) (manual Eq. 2.14-2.15) and each node keeps alpha(h). Over
%  one hour, alpha is averaged between the profile at its start and at its end;
%  alpha is not linear in h, so this has no sign, and the season total is
%  checked against the actual uptake in T_Level.out (the "closure"): a
%  decomposition that does not close is reported but must not be read. The
%  closure alone does NOT validate the wet/dry split, so every hour is also
%  checked node by node against the sink term HYDRUS printed, alpha(h) b Tp:
%  it is what confirms the split. At the print of hour 2 HYDRUS has been seen
%  to report the sink at the rate of the NEXT atmospheric record (the ratio
%  equals Tp(i+1)/Tp(i)); hours that match the next rate are counted apart and
%  kept out of the error.
%  Days without complete outputs are skipped and listed, not silently dropped.
%  The hour-by-hour computation lives in hydrus.split_uptake_deficit, so that
%  any other driver reports the same split. Node
%  control volumes are not HYDRUS's finite-element integration: small, no sign,
%  covered by the same closure. The relative reserve uses the FAO theta_fc and
%  theta_wp of the run over the depth where Beta > 0. It explains the MODEL
%  plant's deficit, not a real crop's.
%
%  Reading the result: a band that stops at the same depth on every day, while
%  Zr grows, means the solver is not seeing the root distribution. The band
%  should reach roughly -Zr.

root = fileparts(which('analyze_root_uptake'));
if isempty(root); root = pwd; end
if ~exist('ru','var')
    % Sin caso en el workspace: la corrida mas reciente de results/ (carpetas
    % <yyyymmdd_HHMMSS>), con los dias de una temporada de 75.
    d = dir(fullfile(root, 'results', '2*'));
    d = d([d.isdir] & ~cellfun(@isempty, regexp({d.name}, '^\d{8}_\d{6}$', 'once')));
    assert(~isempty(d), 'No hay corridas en %s. Defina ru.run_dir.', fullfile(root, 'results'));
    [~, o] = sort({d.name});
    ru = struct('run_dir', fullfile('results', d(o(end)).name), ...
                'dias', [1 10 20 30 40 50 60 70 75]);
end
run_dir = ru.run_dir;
if ~isfolder(run_dir); run_dir = fullfile(root, ru.run_dir); end
assert(isfolder(run_dir), 'No existe la carpeta de corrida: %s', ru.run_dir);

%% --- Configuracion del caso, para Zr(t) y los parametros de Feddes ---
% Se reconstruye de la configuracion archivada de la propia corrida, para que el
% diagnostico no dependa de lo que este hoy en +cfg.
cfg_file = fullfile(run_dir, 'config_used', 'config.mat');
assert(isfile(cfg_file), ['Falta %s. Sin la configuracion archivada no se ' ...
    'puede saber que Zr ni que Feddes uso la corrida.'], cfg_file);
S = load(cfg_file);
Ch = local_pick(S, 'Ch');  Cf = local_pick(S, 'Cf');
F  = Ch.selector_in.G.Feddes;
P2 = F.P2H;

fprintf('\n=== Extraccion radicular | %s ===\n', run_dir);
fprintf('Feddes: P0=%g POpt=%g P2H=%g P2L=%g P3=%g [cm]\n\n', ...
        F.P0, F.POpt, F.P2H, F.P2L, F.P3);

%% --- (1) La banda de extraccion, dia a dia ---
fprintf('%5s %10s %14s %14s %12s\n', 'dia','raiz hasta','sink hasta','P95 profund','extr mm/d');
fprintf('%s\n', repmat('-',1,60));
for d = ru.dias(:)'
    dd = fullfile(run_dir, 'daily_outputs', sprintf('day_%03d', d));
    f  = fullfile(dd, 'Nod_Inf.out');
    if ~isfile(f); continue; end
    [z, dz, nod] = local_malla(f);
    Zr_cm = local_zr_de_rootdist(dd);
    [~, it] = max(sum(abs(nod.sink), 1));         % instante de maxima extraccion
    sk   = abs(nod.sink(:, it));
    capa = sk .* dz * 10;                          % mm/dia por capa
    idx  = find(sk > 1e-12);
    if isempty(idx)
        fprintf('%5d %10.1f    (sin extraccion en ningun instante)\n', d, Zr_cm);
        continue;
    end
    c    = cumsum(capa) / max(sum(capa), eps);
    i95  = find(c >= 0.95, 1, 'first');
    fprintf('%5d %10.1f %14.1f %14.1f %12.4f\n', ...
            d, Zr_cm, z(idx(end)), z(i95), sum(capa));
end

%% --- (1b) La banda sobre TODOS los dias archivados, al fichero ---
% Cada dia: el ultimo nodo con raiz segun ROOTDIST.IN (un paso de malla por
% encima de Zr, porque la distribucion se anula en Zr), el nodo mas profundo y el mas somero
% con sumidero no nulo en CUALQUIERA de los perfiles impresos, y si la columna
% Beta de PROFILE.DAT es nula en todos los nodos.
out1 = fullfile(run_dir, 'root_uptake_banda.txt');
if isfile(out1); delete(out1); end
dias_all = dir(fullfile(run_dir, 'daily_outputs', 'day_*'));
B = nan(numel(dias_all), 5);          % dia, Zr, z mas somero, z mas profundo, Beta nula
for i = 1:numel(dias_all)
    dd = fullfile(run_dir, 'daily_outputs', dias_all(i).name);
    f  = fullfile(dd, 'Nod_Inf.out');
    if ~isfile(f); continue; end
    [z, ~, nod] = local_malla(f);
    con = any(abs(nod.sink) > 1e-12, 2);
    bz  = hydrus.read_profile_beta(dd, z);
    B(i,:) = [sscanf(dias_all(i).name, 'day_%d'), local_zr_de_rootdist(dd), ...
              local_extremo(z, con, 'first'), local_extremo(z, con, 'last'), ~any(bz > 0)];
end
B = B(~isnan(B(:,1)), :);
diary(out1);
fprintf('\n=== (1b) Banda de extraccion, todos los dias | %s ===\n', run_dir);
fprintf('%5s %10s %14s %14s %10s\n', 'dia', 'raiz hasta', 'sink desde', 'sink hasta', 'Beta nula');
fprintf('%5d %10.1f %14.1f %14.1f %10d\n', B');
prof = abs(B(:,4));
fprintf('\nDias: %d. Beta nula en todos los nodos: %d dias.\n', size(B,1), nnz(B(:,5)));
fprintf('Nodo mas profundo con sumidero: de %.1f a %.1f cm.\n', -min(prof), -max(prof));
fprintf('Nodo mas somero con sumidero: de %.1f a %.1f cm.\n', max(B(:,3)), min(B(:,3)));
fprintf('Ultimo nodo con raiz (un paso de malla por encima de Zr): de %.1f a %.1f cm.\n', min(B(:,2)), max(B(:,2)));
fprintf('Dias con la raiz MENOS profunda que el sumidero (extrae por debajo de las raices): %d\n', nnz(B(:,2) < prof));
fprintf('Dias con la raiz MAS profunda que el sumidero (la franja inferior no extrae): %d\n', nnz(B(:,2) > prof));
fprintf('Dias con la raiz a la misma profundidad que el sumidero: %d\n', nnz(B(:,2) == prof));
fprintf(['La comparacion es entre la profundidad donde ROOTDIST.IN deja de tener\n' ...
         'densidad positiva y el ultimo nodo con sumidero; ambas estan en la malla,\n' ...
         'con la resolucion de la malla en esa profundidad.\n']);
diary off;
beta_nula = all(B(:,5) == 1);

%% --- (2) y (3) Descomposicion del dia mas estresado de la lista ---
% El "mas estresado" se toma como el de menor extraccion total, que es lo que se
% puede saber sin volver a calcular T_pot.
mejor = NaN; peor_extr = Inf;
for d = ru.dias(:)'
    f = fullfile(run_dir,'daily_outputs',sprintf('day_%03d',d),'Nod_Inf.out');
    if ~isfile(f); continue; end
    [~, dz, nod] = local_malla(f);
    [~, it] = max(sum(abs(nod.sink),1));
    e = sum(abs(nod.sink(:,it)) .* dz) * 10;
    if e < peor_extr; peor_extr = e; mejor = d; end
end

if beta_nula
    fprintf(['\n(2) y (3) no se calculan: la columna Beta de PROFILE.DAT es nula en\n' ...
             'todos los nodos de todos los dias, asi que el solver no ve la distribucion\n' ...
             'radicular configurada y no hay b(z) con que ponderar.\n']);
elseif ~isnan(mejor)
    d  = mejor;
    dd = fullfile(run_dir,'daily_outputs',sprintf('day_%03d',d));
    [z, dz, nod] = local_malla(fullfile(dd,'Nod_Inf.out'));
    [~, it] = max(sum(abs(nod.sink),1));
    h = nod.head(:,it); th = nod.theta(:,it);
    capa = abs(nod.sink(:,it)) .* dz * 10;

    % Las raices que ve el SOLVER (columna Beta de PROFILE.DAT) y el h3 de la
    % demanda de esa hora, no P2H fijo. Ver la cabecera.
    b  = hydrus.read_profile_beta(dd, z);
    Tp = hydrus.read_atmosph_rates(dd);
    Tp_it = Tp(max(1, round(nod.t(it)*24)));
    [~, P2] = hydrus.feddes_alpha(0, F, Tp_it);

    fprintf('\n=== Dia %d, el de menor extraccion de la lista (%.4f mm/d) ===\n', d, peor_extr);
    fprintf('%16s %10s %9s %9s %12s %11s\n', 'capa [cm]','h medio','theta','raices%','extrac mm/d','% total');
    bordes = [0 -5 -10 -15 -20 -30 -40 -60 -80 -200];
    for i = 1:numel(bordes)-1
        m = z <= bordes(i) & z > bordes(i+1);
        if ~any(m); continue; end
        fprintf('%7.0f a %-6.0f %10.1f %9.4f %9.1f %12.4f %11.1f\n', ...
            bordes(i), bordes(i+1), ...
            sum(h(m).*dz(m))/sum(dz(m)), sum(th(m).*dz(m))/sum(dz(m)), ...
            100*sum(b(m).*dz(m))/max(sum(b.*dz),eps), ...
            sum(capa(m)), 100*sum(capa(m))/max(sum(capa),eps));
    end

    a = hydrus.feddes_alpha(h, F, Tp_it);
    w = b .* dz;  w = w / max(sum(w), eps);
    fprintf('\nFraccion de RAICES por regimen de Feddes:\n');
    fprintf('  anoxia (h > %g)      : %.3f\n', F.P0, sum(w(h > F.P0)));
    fprintf('  transicion humeda    : %.3f\n', sum(w(h<=F.P0 & h>F.POpt)));
    fprintf('  optimo               : %.3f\n', sum(w(h<=F.POpt & h>P2)));
    fprintf('  seca (h <= %g)       : %.3f\n', P2, sum(w(h <= P2)));
    fprintf('\nalpha pesada por raices = %.3f\n', sum(w .* a));
    fprintf(['Si alpha pesada es MUY superior a T_act/T_pot de ese dia, la\n' ...
             'reduccion no la explica Feddes y hay que mirar la fontaneria:\n' ...
             'que la columna Beta de PROFILE.DAT lleve la distribucion.\n']);
end


%% --- (4) Descomposicion estacional del deficit, hora a hora ---
% El calculo vive en hydrus.split_uptake_deficit, para que cualquier otro driver
% que informe de este reparto de la misma cifra; aqui solo se agrega y se informa.
if isfield(ru, 'estacional') && ru.estacional && beta_nula
    fprintf('\n(4) no se calcula: Beta nula en todos los dias (ver (2) y (3)).\n');
elseif isfield(ru, 'estacional') && ru.estacional
    out4 = fullfile(run_dir, 'root_uptake_estacional.txt');
    if isfile(out4); delete(out4); end
    diary(out4);
    [H, D, mS] = hydrus.split_uptake_deficit(run_dir, F, Cf);
    capas    = mS.capas;   ncap = numel(capas) - 1;
    nom_cap  = {'0-10','10-20','20-40','>40'};
    lim_R    = [-Inf, 1 - Cf.p_base, 0.9, Inf];   % R/TAW al abrir la hora
    nom_R    = {sprintf('< %.2f (bajo umbral nominal)', 1-Cf.p_base), ...
                sprintf('%.2f-0.90', 1-Cf.p_base), '>= 0.90'};
    err_nodo = mS.err_nodo;   n_frontera = mS.n_frontera;   saltados = mS.saltados;
    ih = numel(H.pot);

    detalle = [];
    if isfield(ru, 'detalle_dias'); detalle = ru.detalle_dias; end
    for d = unique(H.dia(ismember(H.dia, detalle)))'
        fprintf('\n--- (4) Dia %d, hora a hora (hora del simulador, registro i = hora i-1 a i) ---\n', d);
        fprintf('%4s %7s %9s %7s %8s %8s %9s %16s\n', 'hora', 'Tp mm', 'entrada mm', 'Ta mm', ...
                'humedo', 'seco', 'h 0-10 cm', 'nodos h>POpt [cm]');
        for q = find(H.dia == d)'
            if isnan(H.hum_z(q,1)); rango = '-'; else; rango = sprintf('%.0f a %.0f', H.hum_z(q,1), H.hum_z(q,2)); end
            fprintf('%4d %7.3f %9.2f %7.3f %8.3f %8.3f %9.1f %16s\n', H.hora(q), H.pot(q), H.Pin_mm(q), ...
                    H.Ta(q), H.hum(q), H.sec(q), H.h_sup(q), rango);
        end
    end

    ac = struct();
    ac.pot = sum(H.pot);   ac.real = sum(H.real);   ac.rec = sum(H.rec);
    ac.hum = sum(H.hum);   ac.sec  = sum(H.sec);
    ac.cap_h = sum(H.cap_h, 1);   ac.cap_s = sum(H.cap_s, 1);
    for k = 1:3
        m = H.Rrel >= lim_R(k) & H.Rrel < lim_R(k+1);
        ac.R_real(k) = sum(H.real(m));   ac.R_n(k) = nnz(m);
        ac.R_hum(k)  = sum(H.hum(m));    ac.R_sec(k) = sum(H.sec(m));
    end
    alta = H.Tp >= F.r2H;
    ac.alta_real = sum(H.real(alta));   ac.alta_n = nnz(alta);
    for i = 1:24
        m = H.hora == i;
        ac.hora_h(i) = sum(H.hum(m));   ac.hora_real(i) = sum(H.real(m));
    end
    hor = [H.real, H.rec];
    por_dia = nan(numel(D.dia), 8);   % dia, Tp, Ta, def real, def rec, humedo, seco, R/TAW 0 h
    for j = 1:numel(D.dia)
        m = H.dia == D.dia(j);
        por_dia(j,:) = [D.dia(j), sum(H.pot(m)), sum(H.Ta(m)), sum(H.pot(m)) - sum(H.Ta(m)), ...
                        sum(H.rec(m)), sum(H.hum(m)), sum(H.sec(m)), D.Rrel0(j)];
    end

    fprintf('\n=== (4) Deficit de transpiracion de la temporada, hora a hora | %s ===\n', run_dir);
    fprintf('%d dias, %d horas. Raices de PROFILE.DAT; h3 segun Tp de cada hora (P2H %g, P2L %g).\n', ...
            size(por_dia,1), ih, F.P2H, F.P2L);
    fprintf('Tp %.1f mm | Ta (T_Level) %.1f mm | deficit REAL %.1f mm (%.2f %%)\n', ...
            ac.pot, ac.pot - ac.real, ac.real, 100*ac.real/ac.pot);
    fprintf('Deficit RECONSTRUIDO con Feddes %.1f mm | cierre rec/real = %.3f | r horario = %.3f\n', ...
            ac.rec, ac.rec/ac.real, local_r(hor(:,1), hor(:,2)));
    if abs(ac.rec/ac.real - 1) > 0.10
        fprintf('  AVISO: el cierre se aparta mas de un 10 %%; la descomposicion no debe leerse.\n');
    end
    es = sort(err_nodo);
    fprintf(['Nodo a nodo contra el sink de HYDRUS, %d horas con Tp > r2L: error relativo ' ...
             'mediana %.4f, p95 %.4f, max %.4f\n'], numel(es), median(es), ...
            es(max(1, ceil(0.95*numel(es)))), es(end));
    fprintf(['  mas %d hora(s) cuyo sink impreso lleva la tasa del registro siguiente ' ...
             '(muestreo en el cambio de registro; no entran en el error)\n'], n_frontera);
    if ~isempty(saltados)
        fprintf('  AVISO: %d dia(s) sin salidas completas, no contados: %s\n', ...
                numel(saltados), mat2str(saltados));
    end
    fprintf('\nLado de la curva de Feddes (del deficit reconstruido):\n');
    fprintf('  HUMEDO (h > POpt = %g cm) : %7.1f mm  %5.1f %%\n', F.POpt, ac.hum, 100*ac.hum/ac.rec);
    fprintf('  SECO   (h < h3)           : %7.1f mm  %5.1f %%\n', ac.sec, 100*ac.sec/ac.rec);
    fprintf('\nPor capa [cm]            humedo mm    seco mm   %% del reconstruido\n');
    for c = 1:ncap
        fprintf('  %-8s            %10.2f %10.2f   %6.1f\n', nom_cap{c}, ac.cap_h(c), ac.cap_s(c), ...
                100*(ac.cap_h(c) + ac.cap_s(c))/ac.rec);
    end
    fprintf('\nPor reserva relativa R/TAW al abrir la hora (zona con Beta > 0):\n');
    fprintf('  %-30s %6s %10s %10s %10s %8s\n', 'banda', 'horas', 'real mm', 'humedo mm', 'seco mm', '% real');
    for k = 1:3
        fprintf('  %-30s %6d %10.2f %10.2f %10.2f %8.1f\n', nom_R{k}, ac.R_n(k), ac.R_real(k), ...
                ac.R_hum(k), ac.R_sec(k), 100*ac.R_real(k)/ac.real);
    end
    fprintf('\nHoras con Tp >= r2H (%g cm/d, h3 = P2H): %d de %d, con el %.1f %% del deficit real.\n', ...
            F.r2H, ac.alta_n, ih, 100*ac.alta_real/ac.real);
    [~, o] = sort(por_dia(:,4), 'descend');
    fprintf('\nLos 10 dias de mas deficit real:\n');
    fprintf('  %4s %7s %7s %8s %8s %8s %8s %7s\n', 'dia','Tp mm','Ta mm','def real','def rec','humedo','seco','R/TAW 0h');
    for q = o(1:min(10,numel(o)))'
        fprintf('  %4d %7.2f %7.2f %8.2f %8.2f %8.2f %8.2f %7.2f\n', por_dia(q,:));
    end
    fprintf('\nDeficit por HORA DEL DIA (suma de la temporada), real y lado humedo [mm]:\n');
    for g = 0:2
        q = g*8 + (1:8);
        fprintf('  hora %s\n', sprintf('%7d', q));
        fprintf('  real %s\n', sprintf('%7.2f', ac.hora_real(q)));
        fprintf('  hum  %s\n', sprintf('%7.2f', ac.hora_h(q)));
    end
    if isfield(ru, 'series')
        Ie = ru.series.Ie_mm(:);   Pr = ru.series.Prec_mm(:);
        dd_ = por_dia(:,1);
        rie = Ie(dd_) > 0;   llu = Pr(dd_) > 0;
        tipos = {rie & llu, rie & ~llu, ~rie & llu, ~rie & ~llu};
        nom_t = {'riego y lluvia', 'solo riego', 'solo lluvia', 'ni riego ni lluvia'};
        fprintf('\nPor TIPO DE DIA (riego y lluvia de la serie diaria del brazo):\n');
        fprintf('  %-20s %5s %10s %10s %10s %8s\n', 'tipo', 'dias', 'real mm', 'humedo mm', 'seco mm', '% real');
        for t = 1:4
            m = tipos{t};
            fprintf('  %-20s %5d %10.2f %10.2f %10.2f %8.1f\n', nom_t{t}, nnz(m), sum(por_dia(m,4)), ...
                    sum(por_dia(m,6)), sum(por_dia(m,7)), 100*sum(por_dia(m,4))/ac.real);
        end
        fprintf(['  (la lluvia de un dia puede caer despues de la perdida, y el efecto de un\n' ...
                 '   riego o una lluvia puede durar varios dias: es una clasificacion, no una causa)\n']);
    end
    diary off;
    save(fullfile(run_dir, 'root_uptake_estacional.mat'), 'ac', 'por_dia', 'hor', 'err_nodo', 'n_frontera', 'saltados', ...
         'capas', 'lim_R', 'F');
    fprintf('\nInforme y datos en %s\n', run_dir);
end

%% ================== funciones locales ==================
function [z, dz, nod] = local_malla(f)
%LOCAL_MALLA Nodos, espesor de control de cada nodo y perfiles del dia.
nod = hydrus.read_Nod_Inf(f);
z   = nod.z(:);  n = numel(z);
dz  = zeros(n,1);
dz(1)       = (z(1) - z(2))/2;
dz(end)     = (z(end-1) - z(end))/2;
dz(2:end-1) = (z(1:end-2) - z(3:end))/2;
dz = abs(dz);
end

function Zr_cm = local_zr_de_rootdist(dd)
%LOCAL_ZR_DE_ROOTDIST Profundidad radicular del dia, leida del fichero que la
%   corrida archivo: es donde b(z) deja de ser positiva.
R = readmatrix(fullfile(dd,'ROOTDIST.IN'),'FileType','text','NumHeaderLines',2);
p = R(R(:,2) > 0, 1);
if isempty(p); Zr_cm = NaN; else; Zr_cm = abs(min(p)); end
end

function v = local_extremo(z, mascara, cual)
%LOCAL_EXTREMO Profundidad del primer o ultimo nodo de la mascara; NaN si no hay.
i = find(mascara, 1, cual);
if isempty(i); v = NaN; else; v = z(i); end
end

function r = local_r(x, y)
%LOCAL_R Coeficiente de correlacion de Pearson sin la Statistics Toolbox.
c = corrcoef(x, y);
r = c(1, 2);
end

function v = local_pick(S, nombre)
%LOCAL_PICK Saca una estructura de la configuracion archivada, este guardada
%   suelta o dentro de un contenedor.
if isfield(S, nombre); v = S.(nombre); return; end
f = fieldnames(S);
for i = 1:numel(f)
    if isstruct(S.(f{i})) && isfield(S.(f{i}), nombre)
        v = S.(f{i}).(nombre); return;
    end
end
error('No encuentro %s en la configuracion archivada.', nombre);
end
