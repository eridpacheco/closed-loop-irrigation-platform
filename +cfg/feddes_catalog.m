function [F, info] = feddes_catalog(crop_name)
% FEDDES_CATALOG  Feddes root water uptake parameters for a crop, from published tables.
%   [F, info] = cfg.feddes_catalog(crop_name)
%
%   Returns the Feddes (1978) stress response parameters for the named crop,
%   taken from the two tables the HYDRUS-1D interface bases its database on
%   (help page "Root Water Uptake Parameters"): Wesseling (1991) and Taylor and
%   Ashcroft (1972). Values are transcribed from the published tables, cited
%   below, and nothing is interpolated between crops.
%
%   Input:
%     crop_name - a crop name of cfg.config_crop (e.g. "lechuga", "papa").
%
%   Output:
%     F    - struct P0, POpt, P2H, P2L, P3 [cm] and r2H, r2L [cm/d], the
%            fields of Ch.selector_in.G.Feddes.
%     info - struct:
%              .entrada   catalogue entry used, e.g. "Lettuce (Taylor and Ashcroft 1972)"
%              .fuente    citation of the values
%              .propio    true if the crop has its OWN entry; false if it has
%                         none and the RESERVE set was returned (see below)
%              .relleno   which parameters the source does not give and were
%                         filled from the reserve set
%
%   The two tables differ in what they give:
%     Wesseling (1991), as reproduced by Feddes and Raats (2004, Table 1), gives
%       the full set h1, h2, h3 high, h3 low, h4 for potatoes, sugar beet,
%       wheat, pasture and corn (corn h4 after Veenhof and McBride, 1994).
%     Taylor and Ashcroft (1972, Table 14.3), as reproduced in the SWAP 3.2
%       manual (Kroes et al., 2009, Appendix 8), gives ONLY h3 high and h3 low:
%       the pressure heads "at which water should be applied for maximum
%       yields". h1, h2 and h4 are then filled from the reserve set, which is
%       Wesseling's potatoes / sugar beet (-10, -25, -16000 cm). The WET side
%       (P0, POpt) is therefore generic for every Taylor and Ashcroft crop.
%
%   Crops without an entry -- pepper among them: neither table has it -- get
%   the RESERVE set, the Lettuce entry, with info.propio = false. The caller
%   must say so (cfg.config warns and records it); it is a borrowed set, not a
%   pepper one.
%
%   Mapping decisions, declared: a simulator crop maps to an entry only when the
%   correspondence is one to one. Entries given by stage map to one stage:
%   "cebolla_verde" -> Onions early growth, "cebolla_seca" -> Onions bulbing
%   time, "cebada" -> Small grains vegetative period, "cana_azucar" -> Sugar
%   cane tensiometer (the other row is for gypsum blocks, a sensor, not a
%   crop). Grapes (two seasonal stages), citrus (lemons and oranges differ) and
%   the seed-crop rows are left unmapped rather than guessed.
%
%   r2H = 0.5 and r2L = 0.1 cm/d for every crop: the HYDRUS-1D values ("currently
%   set at", manual 4.17, Table 12.7).
%
%   P3 also sets the FAO-56 wilting point in cfg.config, so changing crop moves
%   the FAO TAW wherever P3 differs from -16000 cm (pasture, corn).
%
%   References (none of them has a DOI):
%     Wesseling, J.G. (1991). Meerjarige simulatie van grondwaterstroming voor
%       verschillende bodemprofielen, grondwatertrappen en gewassen met het
%       model SWATRE. Rapport 152, DLO-Staring Centrum, Wageningen. 63 pp.
%       ISSN 0924-3070. https://edepot.wur.nl/304226
%       -> the source of the five full sets; it is the "Wesseling 1991" cited
%       by Feddes and Raats (2004, Table 1) and in the reference list of the
%       HYDRUS-1D help. The help's database page cites instead Wesseling, J.G.,
%       Elbers, J.A., Kabat, P. and van den Broek, B.J. (1991), SWATRE:
%       instructions for input, Internal Note, Winand Staring Centre, whose
%       table has NOT been seen.
%     Taylor, S.A. and Ashcroft, G.L. (1972). Physical Edaphology: The Physics
%       of Irrigated and Nonirrigated Soils. W.H. Freeman, San Francisco.
%       xiii + 533 pp. ISBN 0-7167-0818-3 (978-0-7167-0818-6). The h3 table is
%       Table 14.3, p. 434-435 (page as cited by the HYDRUS-1D help).
%     Feddes, R.A. and Raats, P.A.C. (2004). Parameterizing the soil-water-plant
%       root system. In: Feddes, R.A., de Rooij, G.H. and van Dam, J.C. (eds.),
%       Unsaturated-zone Modeling: Progress, Challenges and Applications.
%       Wageningen UR Frontis Series 6, Kluwer, Dordrecht, 95-141.
%       ISBN 978-1-4020-2918-9. https://edepot.wur.nl/35358 -- Table 1,
%       transcribed here.
%     Kroes, J.G., van Dam, J.C., Groenendijk, P., Hendriks, R.F.A. and
%       Jacobs, C.M.J. (2009). SWAP version 3.2. Theory description and user
%       manual. Alterra Report 1649(02), update 02, August 2009, Wageningen.
%       ISSN 1566-7197. https://edepot.wur.nl/176385 -- Appendix 8, p. 247,
%       read as an image and transcribed here (the report cites itself as 2008).
%
%   See also cfg.config, cfg.config_hydrus, cfg.soil_catalog, cfg.config_crop.

%% Wesseling (1991): juego completo            h1    h2    h3h   h3l    h4
W = struct( ...
  'Potatoes',   [-10  -25  -320  -600  -16000], ...
  'Sugar_beet', [-10  -25  -320  -600  -16000], ...
  'Wheat',      [  0   -1  -500  -900  -16000], ...
  'Pasture',    [-10  -25  -200  -800   -8000], ...
  'Corn',       [-15  -30  -325  -600  -15000]);   % h4 tras Veenhof y McBride (1994)

%% Taylor y Ashcroft (1972): solo h3h y h3l      h3h     h3l
T = struct( ...
  'Alfalfa',                  [-1500 -1500], ...
  'Beans_snap_and_lima',      [ -750 -2000], ...
  'Cabbage',                  [ -600  -700], ...
  'Canning_peas',             [ -300  -500], ...
  'Celery',                   [ -200  -300], ...
  'Grass',                    [ -300 -1000], ...
  'Lettuce',                  [ -400  -600], ...
  'Tobacco',                  [ -300  -800], ...
  'Sugar_cane_tensiometer',   [ -150  -500], ...
  'Sugar_cane_blocks',        [-1000 -2000], ...
  'Sweet_corn',               [ -500 -1000], ...
  'Turfgrass',                [ -240  -360], ...
  'Onions_early_growth',      [ -450  -550], ...
  'Onions_bulbing_time',      [ -550  -650], ...
  'Sugar_beets',              [ -400  -600], ...
  'Potatoes',                 [ -300  -500], ...
  'Carrots',                  [ -550  -650], ...
  'Broccoli_early',           [ -450  -550], ...
  'Broccoli_after_budding',   [ -600  -700], ...
  'Cauliflower',              [ -600  -700], ...
  'Lemons',                   [ -400  -400], ...
  'Oranges',                  [ -200 -1000], ...
  'Deciduous_fruit',          [ -500  -800], ...
  'Avocadoes',                [ -500  -500], ...
  'Grapes_early_season',      [ -400  -500], ...
  'Grapes_during_maturity',   [-1000 -1000], ...
  'Strawberries',             [ -200  -300], ...
  'Cantaloupe',               [ -350  -450], ...
  'Tomatoes',                 [ -800 -1500], ...
  'Bananas',                  [ -300 -1500], ...
  'Corn_vegetative_period',   [ -500  -500], ...
  'Corn_during_ripening',     [-8000 -12000], ...
  'Small_grains_vegetative',  [ -400  -500], ...
  'Small_grains_ripening',    [-8000 -12000]);

%% Cultivo del simulador -> entrada. Solo correspondencias uno a uno.
%  {cultivo, tabla, entrada}
mapa = {
  'lechuga',          'T', 'Lettuce'
  'repollo',          'T', 'Cabbage'
  'zanahoria',        'T', 'Carrots'
  'coliflor',         'T', 'Cauliflower'
  'apio',             'T', 'Celery'
  'cebolla_seca',     'T', 'Onions_bulbing_time'
  'cebolla_verde',    'T', 'Onions_early_growth'
  'tomate',           'T', 'Tomatoes'
  'tomate_empalizada','T', 'Tomatoes'
  'melon',            'T', 'Cantaloupe'
  'fresa',            'T', 'Strawberries'
  'maiz_dulce',       'T', 'Sweet_corn'
  'cebada',           'T', 'Small_grains_vegetative'
  'frijol_verde',     'T', 'Beans_snap_and_lima'
  'guisante_fresco',  'T', 'Canning_peas'
  'banana_1',         'T', 'Bananas'
  'banana_2',         'T', 'Bananas'
  'cana_azucar',      'T', 'Sugar_cane_tensiometer'
  'papa',             'W', 'Potatoes'
  'maiz_grano',       'W', 'Corn'
  'trigo_invierno',   'W', 'Wheat'
  'trigo_primavera',  'W', 'Wheat'
  };

% Juego de RESERVA: la entrada Lettuce, con h1, h2 y h4 de la patata de
% Wesseling.
reserva = [W.Potatoes(1:2), T.Lettuce, W.Potatoes(5)];

nombre = lower(strtrim(string(crop_name)));
k = find(strcmp(mapa(:,1), nombre), 1);

if isempty(k)
    v = reserva;
    info = struct('entrada', "Lettuce (Taylor and Ashcroft 1972), RESERVA", ...
        'fuente', "Taylor y Ashcroft (1972) via Kroes et al. (2009) App. 8; h1, h2, h4 de Wesseling (1991)", ...
        'propio', false, 'relleno', "P0, POpt, P3");
elseif mapa{k,2} == 'W'
    v = W.(mapa{k,3});
    info = struct('entrada', string(strrep(mapa{k,3}, '_', ' ')) + " (Wesseling 1991)", ...
        'fuente', "Wesseling (1991) via Feddes y Raats (2004), Tabla 1", ...
        'propio', true, 'relleno', "");
else
    v = [reserva(1:2), T.(mapa{k,3}), reserva(5)];
    info = struct('entrada', string(strrep(mapa{k,3}, '_', ' ')) + " (Taylor and Ashcroft 1972)", ...
        'fuente', "Taylor y Ashcroft (1972) via Kroes et al. (2009) App. 8; h1, h2, h4 de Wesseling (1991)", ...
        'propio', true, 'relleno', "P0, POpt, P3");
end

F = struct('P0', v(1), 'POpt', v(2), 'P2H', v(3), 'P2L', v(4), 'P3', v(5), ...
           'r2H', 0.5, 'r2L', 0.1);
end
