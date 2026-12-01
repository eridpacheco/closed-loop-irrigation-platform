%% T2 - Catalogo de Feddes: valores de las fuentes, reserva declarada, conexion
%
%  cfg.feddes_catalog transcribe dos tablas publicadas; esta prueba fija que:
%    1. Lechuga da EXACTAMENTE el juego de config_hydrus (-10 -25 -400 -600
%       -16000; 0,5 0,1).
%    2. Un cultivo sin entrada -pimiento- recibe ese mismo juego de RESERVA y
%       lo DICE (info.propio = false): no hay tabla publicada con pimiento.
%    3. Las 22 entradas asignadas, TODAS: los cultivos de Wesseling (1991)
%       devuelven su juego completo, y los de Taylor y Ashcroft (1972) su h3 con
%       h1, h2 y h4 de la reserva. Una sola tabla sin probar dejaria pasar un
%       error de transcripcion o de asignacion futuro.
%    4. cfg.config aplica el catalogo al cambiar de cultivo, lo registra en
%       Ch.feddes_catalogo y respeta "feddes", "fijo".
%
%  Cifras de las fuentes: Feddes y Raats (2004), Tabla 1; Kroes et al. (2009),
%  apendice 8, p. 247 (ver la cabecera de cfg.feddes_catalog).
%
%  Ejecutar desde la raiz:  addpath(pwd); run('test_root_uptake/t2_catalogo_feddes')
%  (run() cambia de carpeta, y sin addpath +cfg deja de resolverse.)

clear; clc;
global fid_log %#ok<GVMIS>
fid_log = 1;
v = @(F) [F.P0 F.POpt F.P2H F.P2L F.P3 F.r2H F.r2L];

% --- 1. lechuga = el juego de config_hydrus ------------------------------------
[F, info] = cfg.feddes_catalog("lechuga");
assert(isequal(v(F), [-10 -25 -400 -600 -16000 0.5 0.1]) && info.propio, ...
    'Lechuga no devuelve el juego de siempre: %s', mat2str(v(F)));

% --- 2. pimiento: reserva, declarada --------------------------------------------
[F, info] = cfg.feddes_catalog("pimiento");
assert(isequal(v(F), [-10 -25 -400 -600 -16000 0.5 0.1]) && ~info.propio, ...
    'Pimiento debe recibir la reserva con propio = false.');
[~, info] = cfg.feddes_catalog("cultivo_que_no_existe");
assert(~info.propio, 'Un nombre desconocido debe caer en la reserva declarada.');

% --- 3. valores de las tablas ----------------------------------------------------
casos = { ...
  'papa',              [-10 -25  -320  -600 -16000], true   % Wesseling, Potatoes
  'maiz_grano',        [-15 -30  -325  -600 -15000], true   % Wesseling, Corn
  'trigo_invierno',    [  0  -1  -500  -900 -16000], true   % Wesseling, Wheat
  'trigo_primavera',   [  0  -1  -500  -900 -16000], true   % Wesseling, Wheat
  'lechuga',           [-10 -25  -400  -600 -16000], true   % T&A, Lettuce
  'repollo',           [-10 -25  -600  -700 -16000], true   % T&A, Cabbage
  'zanahoria',         [-10 -25  -550  -650 -16000], true   % T&A, Carrots
  'coliflor',          [-10 -25  -600  -700 -16000], true   % T&A, Cauliflower
  'apio',              [-10 -25  -200  -300 -16000], true   % T&A, Celery
  'cebolla_seca',      [-10 -25  -550  -650 -16000], true   % T&A, Onions bulbing time
  'cebolla_verde',     [-10 -25  -450  -550 -16000], true   % T&A, Onions early growth
  'tomate',            [-10 -25  -800 -1500 -16000], true   % T&A, Tomatoes
  'tomate_empalizada', [-10 -25  -800 -1500 -16000], true   % T&A, Tomatoes
  'melon',             [-10 -25  -350  -450 -16000], true   % T&A, Cantaloupe
  'fresa',             [-10 -25  -200  -300 -16000], true   % T&A, Strawberries
  'maiz_dulce',        [-10 -25  -500 -1000 -16000], true   % T&A, Sweet corn
  'cebada',            [-10 -25  -400  -500 -16000], true   % T&A, Small grains vegetative
  'frijol_verde',      [-10 -25  -750 -2000 -16000], true   % T&A, Beans (snap and lima)
  'guisante_fresco',   [-10 -25  -300  -500 -16000], true   % T&A, Canning peas
  'banana_1',          [-10 -25  -300 -1500 -16000], true   % T&A, Bananas
  'banana_2',          [-10 -25  -300 -1500 -16000], true   % T&A, Bananas
  'cana_azucar',       [-10 -25  -150  -500 -16000], true   % T&A, Sugar cane tensiometer
  'vid_mesa',          [-10 -25  -400  -600 -16000], false  % sin entrada: reserva
  'pimiento_empalizada', [-10 -25 -400 -600 -16000], false  % sin entrada: reserva
  };
assert(nnz([casos{:,3}]) == 22, 'Tienen que probarse las 22 entradas asignadas.');
for i = 1:size(casos, 1)
    [F, info] = cfg.feddes_catalog(casos{i,1});
    assert(isequal(v(F), [casos{i,2} 0.5 0.1]) && info.propio == casos{i,3}, ...
        '%s: %s, propio = %d', casos{i,1}, mat2str(v(F)), info.propio);
end
fprintf('(1-3) catalogo: lechuga igual que siempre, pimiento en reserva declarada, %d entradas comprobadas\n', ...
        size(casos,1));

% --- 4. conexion con cfg.config -------------------------------------------------
[~, Ch, ~] = cfg.config("sevilla_bioalverde", "tomate", "01-04-2022", "pulse");
assert(Ch.selector_in.G.Feddes.P2H == -800 && Ch.feddes_catalogo.propio, ...
    'cfg.config no aplico la entrada de tomate.');
[~, Ch, ~] = cfg.config("sevilla_bioalverde", "pimiento", "01-04-2022", "pulse");
assert(Ch.selector_in.G.Feddes.P2H == -400 && ~Ch.feddes_catalogo.propio, ...
    'cfg.config no registro la reserva de pimiento.');
[~, Ch, ~] = cfg.config("sevilla_bioalverde", "tomate", "01-04-2022", "pulse", ...
                        "feddes", "fijo");
assert(Ch.selector_in.G.Feddes.P2H == -400 && Ch.feddes_catalogo.entrada == "fijo", ...
    '"feddes", "fijo" deberia conservar el juego de config_hydrus.');
fprintf('(4) cfg.config aplica el catalogo, registra la reserva y respeta "feddes", "fijo"\n');

fprintf('\nT2 OK.\n');
