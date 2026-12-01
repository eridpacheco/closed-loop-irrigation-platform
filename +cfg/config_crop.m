function [Cs, Cf] = config_crop(Cs, Cf, name, planting_month)
% CONFIG_CROP  Assigns the FAO-56 crop parameters to Cf.crop.
%
% USAGE:
%   [Cs, Cf] = cfg.config_crop(Cs, Cf, name, planting_month)
%
% INPUTS:
%   Cs             - simulation case structure
%   Cf             - FAO-56 structure
%   name           - crop name (string), e.g. 'lechuga', 'tomate'; matched
%                    case-insensitively after trimming
%   planting_month - planting month (integer 1 to 12), used to pick the stage
%                    lengths of the sowing season
%
% AVAILABLE CROPS (51):
%   Vegetables:    lechuga, repollo, zanahoria, coliflor, apio, ajo,
%                  espinaca, rabano, berenjena, alcachofa
%   Solanaceae:    tomate, tomate_empalizada, pimiento, pimiento_empalizada
%   Cucurbits:     melon, sandia, pepino, calabacin
%   Onions:        cebolla_seca, cebolla_verde, cebolla_semilla
%   Legumes:       frijol_verde, frijol_seco, garbanzo, haba_fresca,
%                  haba_seca, guisante_fresco, guisante_seco, soja, mani
%   Fruit:         fresa, citricos_70, citricos_50, citricos_20, olivo,
%                  vid_mesa, vid_vino
%   Field crops:   maiz_grano, maiz_dulce, trigo_invierno, trigo_primavera,
%                  cebada, girasol, papa, algodón
%   Tropical:      mandioca_1, mandioca_2, batata, banana_1, banana_2,
%                  cana_azucar
%
%   The name of cotton carries its Spanish accent in the case label
%   ('algodón'), and sugar cane does not ('cana_azucar').
%
% SOURCES (FAO-56, Allen et al. 1998; page numbers are those of the Spanish
% edition, FAO Riego y Drenaje 56, which is the copy held in refs/):
%   Kc     - Table 12 (pp. 110-113)
%   Kcb    - Table 17 (pp. 137-140)
%   Stages - Table 11 (pp. 104-108)
%   Zr, p  - Table 22 (pp. 163-165)
%
% Zr_max is the LOWER end of the Table 22 range for every crop: its footnote 1
% says the smaller values may be used for irrigation scheduling and the larger
% ones for simulating water stress or rainfed conditions. Zr_min is not from
% Table 22; for several crops it equals Zr_max (spring wheat, barley, peas,
% soybean, groundnut, grapes), so their root zone does not grow.
%
% An unknown crop name raises an error listing the valid ones.

switch lower(strtrim(name))

% =========================================================================
%  HORTALIZAS PEQUEÑAS
% =========================================================================

    case 'lechuga'
        % ---- Coeficientes (Cuadro 12 y 17, FAO-56) ---------------------
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.90;
        Cf.crop.Kcb_end = 0.90;   % Cuadro 17: 0.90/0.90 → usa Kcb_med como fin (hoja fresca)

        % ---- Altura del cultivo (Cuadro 12) ----------------------------
        Cf.crop.h_max_m = 0.30;   % [m]
        Cf.crop.h_min_m = 0.05;   % [m]

        % ---- Etapas fenológicas (Cuadro 11, FAO-56) --------------------
        switch planting_month
            case 4
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',15,'late_days',10);
            case {11,12,1}
                Cf.crop.stage = struct('initial_days',30,'development_days',40,'mid_days',25,'late_days',10);
            case 2
                Cf.crop.stage = struct('initial_days',35,'development_days',50,'mid_days',45,'late_days',10);
            otherwise
                error('sim_riego:config_crop','Lechuga: mes %d no soportado. Usar: 1,2,4,11,12.',planting_month);
        end

        % ---- Raíces y agotamiento (Cuadro 22) --------------------------
        % Zr_min: FAO-56 Anexo 8 (p. 275), 0.15-0.20 m para muchos cultivos anuales.
        % Zr_max: extremo inferior del Cuadro 22, como en todo el catalogo (ver la
        % cabecera).
        Cf.crop.Zr_min_m = 0.15;   % [m]
        Cf.crop.Zr_max_m = 0.30;   % [m] Cuadro 22, Lechuga: 0.3-0.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.30;      % Cuadro 22, p. 163

        % ---- Parámetros FAO-56 dual Kc ---------------------------------

    % ------------------------------------------------------------------
    case 'repollo'
        % Cuadro 12: Kc_ini grupo=0.7, Kc_med=1.05, Kc_fin=0.95
        % Cuadro 17: Kcb_ini=0.15, Kcb_med=0.95, Kcb_fin=0.85
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.95;
        Cf.crop.Kcb_end = 0.85;
        Cf.crop.h_max_m   = 0.40;
        Cf.crop.h_min_m   = 0.05;

        % Cuadro 11 — Sept., California (árida/mediterránea)
        switch planting_month
            case {9,10}
                Cf.crop.stage = struct('initial_days',40,'development_days',60,'mid_days',50,'late_days',15);
            case {4,5}
                Cf.crop.stage = struct('initial_days',25,'development_days',30,'mid_days',25,'late_days',10);
            otherwise
                error('sim_riego:config_crop','Repollo: mes %d no soportado. Usar: 4,5,9,10.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.40;
        Cf.crop.Zr_max_m = 0.50;   % [m] Cuadro 22, Repollo: 0.5-0.8 m; extremo inferior (nota 1)
        Cf.p_base     = 0.45;

    % ------------------------------------------------------------------
    case 'zanahoria'
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.95;
        Cf.crop.Kcb_end = 0.85;
        Cf.crop.h_max_m   = 0.30;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case {10,1}  % Clima árido
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',50,'late_days',20);
            case {2,3}   % Mediterráneo
                Cf.crop.stage = struct('initial_days',30,'development_days',40,'mid_days',60,'late_days',20);
            otherwise
                error('sim_riego:config_crop','Zanahoria: mes %d no soportado. Usar: 1,2,3,10.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.40;
        Cf.crop.Zr_max_m = 0.50;   % [m] Cuadro 22, Zanahorias: 0.5-1.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.35;

    % ------------------------------------------------------------------
    case 'coliflor'
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.95;
        Cf.crop.Kcb_end = 0.85;
        Cf.crop.h_max_m   = 0.40;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case {9,10}  % Sept., Calif. Desierto / Mediterráneo
                Cf.crop.stage = struct('initial_days',35,'development_days',50,'mid_days',40,'late_days',15);
            otherwise
                error('sim_riego:config_crop','Coliflor: mes %d no soportado. Usar: 9,10.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.35;
        Cf.crop.Zr_max_m = 0.40;   % [m] Cuadro 22, Coliflor: 0.4-0.7 m; extremo inferior (nota 1)
        Cf.p_base     = 0.45;

    % ------------------------------------------------------------------
    case 'apio'
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.95;
        Cf.crop.Kcb_end = 0.90;
        Cf.crop.h_max_m   = 0.60;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case {10,1}   % Semiarido
                Cf.crop.stage = struct('initial_days',25,'development_days',40,'mid_days',95,'late_days',20);
            case 4         % Mediterráneo
                Cf.crop.stage = struct('initial_days',25,'development_days',40,'mid_days',45,'late_days',15);
            otherwise
                error('sim_riego:config_crop','Apio: mes %d no soportado. Usar: 1,4,10.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.25;
        Cf.crop.Zr_max_m = 0.30;   % [m] Cuadro 22, Apio: 0.3-0.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.20;

    % ------------------------------------------------------------------
    case 'ajo'
        % Cuadro 12: Kc_med=1.00, Kc_fin=0.70 | Cuadro 17: Kcb_med=0.90, Kcb_fin=0.60
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.90;
        Cf.crop.Kcb_end = 0.60;
        Cf.crop.h_max_m   = 0.30;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case {10,11}   % Otoño, Mediterráneo/árido
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',40,'late_days',20);
            case {1,2}
                Cf.crop.stage = struct('initial_days',20,'development_days',25,'mid_days',30,'late_days',10);
            otherwise
                error('sim_riego:config_crop','Ajo: mes %d no soportado. Usar: 1,2,10,11.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.25;
        Cf.crop.Zr_max_m = 0.30;   % [m] Cuadro 22, Ajo: 0.3-0.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.30;

    % ------------------------------------------------------------------
    case 'espinaca'
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.90;
        Cf.crop.Kcb_end = 0.85;
        Cf.crop.h_max_m   = 0.30;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case {4,9,10}   % Mediterráneo, primavera u otoño
                Cf.crop.stage = struct('initial_days',20,'development_days',20,'mid_days',15,'late_days',5);
            case 11          % Región árida
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',40,'late_days',10);
            otherwise
                error('sim_riego:config_crop','Espinaca: mes %d no soportado. Usar: 4,9,10,11.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.25;
        Cf.crop.Zr_max_m = 0.30;   % [m] Cuadro 22, Espinaca: 0.3-0.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.20;

    % ------------------------------------------------------------------
    case 'rabano'
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.85;
        Cf.crop.Kcb_end = 0.75;
        Cf.crop.h_max_m   = 0.30;
        Cf.crop.h_min_m   = 0.03;

        switch planting_month
            case {3,4}   % Mediterráneo / Europa
                Cf.crop.stage = struct('initial_days',5,'development_days',10,'mid_days',15,'late_days',5);
            case {12,1,2}   % Invierno, región árida
                Cf.crop.stage = struct('initial_days',10,'development_days',10,'mid_days',15,'late_days',5);
            otherwise
                error('sim_riego:config_crop','Rábano: mes %d no soportado. Usar: 1,2,3,4,12.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.20;
        Cf.crop.Zr_max_m = 0.30;   % [m] Cuadro 22, Rabano: 0.3-0.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.30;

    % ------------------------------------------------------------------
    case 'berenjena'
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.00;
        Cf.crop.Kcb_end = 0.80;
        Cf.crop.h_max_m   = 0.80;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {10,11}   % Región árida / cálida
                Cf.crop.stage = struct('initial_days',30,'development_days',40,'mid_days',40,'late_days',20);
            case {5,6}     % Mediterráneo
                Cf.crop.stage = struct('initial_days',30,'development_days',45,'mid_days',40,'late_days',25);
            otherwise
                error('sim_riego:config_crop','Berenjena: mes %d no soportado. Usar: 5,6,10,11.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.60;
        Cf.crop.Zr_max_m = 0.70;   % [m] Cuadro 22, Berenjena: 0.7-1.2 m; extremo inferior (nota 1)
        Cf.p_base     = 0.45;

% =========================================================================
%  CEBOLLAS  (tres variedades, Cuadro 11 y 12 FAO-56)
% =========================================================================

    case 'cebolla_seca'
        % Cuadro 12: Kc_med=1.05, Kc_fin=0.75
        % Cuadro 17: Kcb_med=0.95, Kcb_fin=0.65
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.95;
        Cf.crop.Kcb_end = 0.65;
        Cf.crop.h_max_m   = 0.40;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case 4   % Mediterráneo
                Cf.crop.stage = struct('initial_days',15,'development_days',25,'mid_days',70,'late_days',40);
            case {10,1}  % Región árida / Calif.
                Cf.crop.stage = struct('initial_days',20,'development_days',35,'mid_days',110,'late_days',45);
            otherwise
                error('sim_riego:config_crop','Cebolla seca: mes %d no soportado. Usar: 1,4,10.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.25;
        Cf.crop.Zr_max_m = 0.30;   % [m] Cuadro 22, Cebolla seca: 0.3-0.6 m; extremo inferior (nota 1)
        Cf.p_base     = 0.30;

    % ------------------------------------------------------------------
    case 'cebolla_verde'
        % Cuadro 12: Kc_med=1.00, Kc_fin=1.00
        % Cuadro 17: Kcb_med=0.90, Kcb_fin=0.90
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.90;
        Cf.crop.Kcb_end = 0.90;
        Cf.crop.h_max_m   = 0.30;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case {4,5}   % Mediterráneo/primavera
                Cf.crop.stage = struct('initial_days',25,'development_days',30,'mid_days',10,'late_days',5);
            case 10      % Región árida
                Cf.crop.stage = struct('initial_days',20,'development_days',45,'mid_days',20,'late_days',10);
            case 3       % Calif., EU
                Cf.crop.stage = struct('initial_days',30,'development_days',55,'mid_days',55,'late_days',40);
            otherwise
                error('sim_riego:config_crop','Cebolla verde: mes %d no soportado. Usar: 3,4,5,10.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.25;
        Cf.crop.Zr_max_m = 0.30;   % [m] Cuadro 22, Cebolla verde: 0.3-0.6 m; extremo inferior (nota 1)
        Cf.p_base     = 0.30;

    % ------------------------------------------------------------------
    case 'cebolla_semilla'
        % Cuadro 12: Kc_med=1.05, Kc_fin=0.80
        % Cuadro 17: Kcb_med=1.05, Kcb_fin=0.70
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.05;
        Cf.crop.Kcb_end = 0.70;
        Cf.crop.h_max_m   = 0.50;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case 9   % Sept., Calif. Desierto
                Cf.crop.stage = struct('initial_days',20,'development_days',45,'mid_days',165,'late_days',45);
            otherwise
                error('sim_riego:config_crop','Cebolla semilla: mes %d no soportado. Usar: 9.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.25;
        Cf.crop.Zr_max_m = 0.30;   % [m] Cuadro 22, Cebolla semilla: 0.3-0.6 m; extremo inferior (nota 1)
        Cf.p_base     = 0.35;

% =========================================================================
%  SOLANÁCEAS — TOMATE
% =========================================================================

    case 'tomate'
        % Cuadro 12: Kc_med=1.15, Kc_fin=0.70-0.90 → se usa 0.80 (valor medio)
        % Cuadro 17: Kcb_med=1.10, Kcb_fin=0.60-0.80 → se usa 0.70 (valor medio)
        % Nota FAO-56 pag 110: si cosecha fresca usar fin alto; si se deja secar usar bajo
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.70;   % Cosecha fresca; para secado usar 0.60
        Cf.crop.h_max_m   = 0.60;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case 1   % Región árida (Enero)
                Cf.crop.stage = struct('initial_days',30,'development_days',40,'mid_days',40,'late_days',25);
            case {4,5}   % Calif. / España primavera-verano
                Cf.crop.stage = struct('initial_days',30,'development_days',40,'mid_days',45,'late_days',30);
            case {10,11} % Región árida, otoño
                Cf.crop.stage = struct('initial_days',35,'development_days',45,'mid_days',70,'late_days',30);
            otherwise
                error('sim_riego:config_crop','Tomate: mes %d no soportado. Usar: 1,4,5,10,11.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.50;
        Cf.crop.Zr_max_m = 0.70;   % [m] Cuadro 22, Tomate: 0.7-1.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.40;

    % ------------------------------------------------------------------
    case 'tomate_empalizada'
        % Cuadro 12 nota 2: con empalizada (1.5-2m) usar Kc_med=1.20
        % Cuadro 17 nota 2: Kcb_med=1.15 con empalizada
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.15;
        Cf.crop.Kcb_end = 0.70;
        Cf.crop.h_max_m   = 1.80;   % empalizada
        Cf.crop.h_min_m   = 0.15;

        switch planting_month
            case {4,5}
                Cf.crop.stage = struct('initial_days',30,'development_days',40,'mid_days',45,'late_days',30);
            case {10,11}
                Cf.crop.stage = struct('initial_days',35,'development_days',45,'mid_days',70,'late_days',30);
            otherwise
                error('sim_riego:config_crop','Tomate empalizada: mes %d no soportado. Usar: 4,5,10,11.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.50;
        Cf.crop.Zr_max_m = 0.70;   % [m] Cuadro 22, Tomate: 0.7-1.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.40;

% =========================================================================
%  SOLANÁCEAS — PIMIENTO
% =========================================================================

    case 'pimiento'
        % Cuadro 12: Kc_med=1.05, Kc_fin=0.90
        % Cuadro 17: Kcb_med=1.00, Kcb_fin=0.80
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.00;
        Cf.crop.Kcb_end = 0.80;
        Cf.crop.h_max_m   = 0.70;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {4,5,6}   % Europa y Mediterráneo (Abril-Junio)
                Cf.crop.stage = struct('initial_days',25,'development_days',35,'mid_days',40,'late_days',20);
            case 10        % Región árida (larga temporada)
                Cf.crop.stage = struct('initial_days',30,'development_days',40,'mid_days',110,'late_days',30);
            otherwise
                error('sim_riego:config_crop','Pimiento: mes %d no soportado. Usar: 4,5,6,10.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.40;
        Cf.crop.Zr_max_m = 0.50;   % [m] Cuadro 22, Pimiento Dulce: 0.5-1.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.30;

    % ------------------------------------------------------------------
    case 'pimiento_empalizada'
        % Cuadro 12 nota 2: con empalizada usar Kc=1.15
        % Cuadro 17 nota 2: Kcb=1.10 con empalizada
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.80;
        Cf.crop.h_max_m   = 1.60;
        Cf.crop.h_min_m   = 0.15;

        switch planting_month
            case {4,5,6}
                Cf.crop.stage = struct('initial_days',25,'development_days',35,'mid_days',40,'late_days',20);
            case 10
                Cf.crop.stage = struct('initial_days',30,'development_days',40,'mid_days',110,'late_days',30);
            otherwise
                error('sim_riego:config_crop','Pimiento empalizada: mes %d no soportado. Usar: 4,5,6,10.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.40;
        Cf.crop.Zr_max_m = 0.50;   % [m] Cuadro 22, Pimiento Dulce: 0.5-1.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.30;

% =========================================================================
%  CUCURBITÁCEAS
% =========================================================================

    case 'melon'
        % Cuadro 12: Kc_ini=0.5, Kc_med=0.85, Kc_fin=0.60
        % Cuadro 17: Kcb_ini=0.15, Kcb_med=0.75, Kcb_fin=0.50
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.75;
        Cf.crop.Kcb_end = 0.50;
        Cf.crop.h_max_m   = 0.30;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case 1   % Calif., EU
                Cf.crop.stage = struct('initial_days',30,'development_days',45,'mid_days',35,'late_days',10);
            case {5,6}  % Mediterráneo (Mayo)
                Cf.crop.stage = struct('initial_days',25,'development_days',35,'mid_days',40,'late_days',20);
            case {3,4}  % Calif., EU (Marzo)
                Cf.crop.stage = struct('initial_days',30,'development_days',30,'mid_days',50,'late_days',30);
            case {12,2} % Región árida
                Cf.crop.stage = struct('initial_days',30,'development_days',45,'mid_days',65,'late_days',20);
            otherwise
                error('sim_riego:config_crop','Melón: mes %d no soportado. Usar: 1,2,3,4,5,6,12.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.70;
        Cf.crop.Zr_max_m = 0.90;   % [m] Cuadro 22, Melon: 0.9-1.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.45;

    % ------------------------------------------------------------------
    case 'sandia'
        % Cuadro 12: Kc_ini=0.4, Kc_med=1.00, Kc_fin=0.75
        % Cuadro 17: Kcb_ini=0.15, Kcb_med=0.95, Kcb_fin=0.70
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.95;
        Cf.crop.Kcb_end = 0.70;
        Cf.crop.h_max_m   = 0.40;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case 4   % Italia / Mediterráneo
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',30,'late_days',30);
            case {5,8} % Cercano Este / verano
                Cf.crop.stage = struct('initial_days',10,'development_days',20,'mid_days',20,'late_days',30);
            case 3 % trópico seco
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',30,'late_days',30);
            otherwise
                error('sim_riego:config_crop','Sandía: mes %d no soportado. Usar: 3,4,5,8.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.60;
        Cf.crop.Zr_max_m = 0.80;   % [m] Cuadro 22, Sandia: 0.8-1.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.40;

    % ------------------------------------------------------------------
    case 'pepino'
        % Cosecha fresca — Cuadro 12: Kc_med=1.00, Kc_fin=0.75
        % Cuadro 17: Kcb_med=0.95, Kcb_fin=0.70
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.95;
        Cf.crop.Kcb_end = 0.70;
        Cf.crop.h_max_m   = 0.30;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case {6,7,8}   % Junio/Ago, Región árida
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',40,'late_days',15);
            case {11,2}    % Nov/Feb, Región árida
                Cf.crop.stage = struct('initial_days',25,'development_days',35,'mid_days',50,'late_days',20);
            otherwise
                error('sim_riego:config_crop','Pepino: mes %d no soportado. Usar: 2,6,7,8,11.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.60;
        Cf.crop.Zr_max_m = 0.70;   % [m] Cuadro 22, Pepino: 0.7-1.2 m; extremo inferior (nota 1)
        Cf.p_base     = 0.50;

    % ------------------------------------------------------------------
    case 'calabacin'
        % Zucchini — Cuadro 12: Kc_med=0.95, Kc_fin=0.75
        % Cuadro 17: Kcb_med=0.90, Kcb_fin=0.70
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.90;
        Cf.crop.Kcb_end = 0.70;
        Cf.crop.h_max_m   = 0.30;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case {4,12}   % Mediterráneo / Región árida
                Cf.crop.stage = struct('initial_days',25,'development_days',35,'mid_days',25,'late_days',15);
            case {5,6}    % Mediterráneo / Europa
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',25,'late_days',15);
            otherwise
                error('sim_riego:config_crop','Calabacín: mes %d no soportado. Usar: 4,5,6,12.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.50;
        Cf.crop.Zr_max_m = 0.60;   % [m] Cuadro 22, Calabacin: 0.6-1.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.50;

% =========================================================================
%  CÍTRICOS  (tres densidades de cubierta, Cuadro 12 y 17)
% =========================================================================

    case 'citricos_70'
        % 70% cobertura vegetativa, sin cubierta activa del suelo
        % Cuadro 12: Kc_ini=0.70, Kc_med=0.65, Kc_fin=0.70
        % Cuadro 17: Kcb_ini=0.65, Kcb_med=0.60, Kcb_fin=0.65
        % Cuadro 11: 60-90-120-95 días (Mediterráneo)
        %
        % NOTA CÍTRICOS: el FAO-56 diferencia tres situaciones según la
        % cobertura del dosel (70%, 50%, 20%), con Kcb significativamente
        % distintos. Para huertos jóvenes o en expansión, conviene usar
        % citricos_20 e ir subiendo a citricos_50 y citricos_70 conforme
        % el dosel se desarrolle.
        Cf.crop.Kcb_initial = 0.65;
        Cf.crop.Kcb_mid = 0.60;
        Cf.crop.Kcb_end = 0.65;
        Cf.crop.h_max_m   = 4.00;
        Cf.crop.h_min_m   = 3.00;

        % Cítricos: ciclo anual, siembra = inicio del año vegetativo
        % Cuadro 11: L_ini=60, L_des=90, L_med=120, L_fin=95
        Cf.crop.stage = struct('initial_days',60,'development_days',90,'mid_days',120,'late_days',95);

        Cf.crop.Zr_min_m = 1.00;
        Cf.crop.Zr_max_m = 1.20;   % [m] Cuadro 22, Citricos 70 %: 1.2-1.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.50;

    % ------------------------------------------------------------------
    case 'citricos_50'
        % 50% cobertura vegetativa — Cuadro 12: Kc 0.65/0.60/0.65
        % Cuadro 17: Kcb 0.60/0.55/0.60
        Cf.crop.Kcb_initial = 0.60;
        Cf.crop.Kcb_mid = 0.55;
        Cf.crop.Kcb_end = 0.60;
        Cf.crop.h_max_m   = 3.00;
        Cf.crop.h_min_m   = 2.00;
        Cf.crop.stage   = struct('initial_days',60,'development_days',90,'mid_days',120,'late_days',95);

        Cf.crop.Zr_min_m = 0.90;
        Cf.crop.Zr_max_m = 1.10;   % [m] Cuadro 22, Citricos 50 %: 1.1-1.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.50;

    % ------------------------------------------------------------------
    case 'citricos_20'
        % 20% cobertura vegetativa — Cuadro 12: Kc 0.50/0.45/0.55
        % Cuadro 17: Kcb 0.45/0.40/0.50
        Cf.crop.Kcb_initial = 0.45;
        Cf.crop.Kcb_mid = 0.40;
        Cf.crop.Kcb_end = 0.50;
        Cf.crop.h_max_m   = 2.00;
        Cf.crop.h_min_m   = 1.50;
        Cf.crop.stage   = struct('initial_days',60,'development_days',90,'mid_days',120,'late_days',95);

        Cf.crop.Zr_min_m = 0.70;
        Cf.crop.Zr_max_m = 0.80;   % [m] Cuadro 22, Citricos 20 %: 0.8-1.1 m; extremo inferior (nota 1)
        Cf.p_base     = 0.50;

% =========================================================================
%  FRESA
% =========================================================================

    case 'fresa'
        % Cuadro 12: Kc_ini=0.40, Kc_med=0.85, Kc_fin=0.75
        % Cuadro 17: Kcb_ini=0.30, Kcb_med=0.80, Kcb_fin=0.70
        % Cuadro 22: Zr=0.2-0.3 m, p=0.20
        Cf.crop.Kcb_initial = 0.30;
        Cf.crop.Kcb_mid = 0.80;
        Cf.crop.Kcb_end = 0.70;
        Cf.crop.h_max_m   = 0.20;
        Cf.crop.h_min_m   = 0.05;

        % No hay Cuadro 11 específico para fresa → se usan duraciones
        % similares a hortalizas pequeñas de otoño-invierno (Mediterráneo)
        switch planting_month
            case {10,11,12,1}
                Cf.crop.stage = struct('initial_days',30,'development_days',40,'mid_days',80,'late_days',30);
            case {3,4}
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',50,'late_days',20);
            otherwise
                error('sim_riego:config_crop','Fresa: mes %d no soportado. Usar: 1,3,4,10,11,12.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.15;
        Cf.crop.Zr_max_m = 0.20;   % [m] Cuadro 22, Fresas: 0.2-0.3 m; extremo inferior (nota 1)
        Cf.p_base     = 0.20;

% =========================================================================
%  CEREALES Y CULTIVOS DE CAMPO
% =========================================================================

    case 'maiz_grano'
        % Cuadro 12: Kc_med=1.20, Kc_fin=0.60 (húmedo) o 0.35 (seco en campo)
        % Cuadro 17: Kcb_med=1.15, Kcb_fin=0.50 o 0.15
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.15;
        Cf.crop.Kcb_end = 0.50;   % cosecha húmeda; usar 0.15 si se seca en campo
        Cf.crop.h_max_m   = 2.00;
        Cf.crop.h_min_m   = 0.20;

        switch planting_month
            case 4   % España primavera-verano / Calif.
                Cf.crop.stage = struct('initial_days',30,'development_days',40,'mid_days',50,'late_days',30);
            case {12,1}  % Clima árido
                Cf.crop.stage = struct('initial_days',25,'development_days',40,'mid_days',45,'late_days',30);
            case {3,5} % E. África (altitud)
                Cf.crop.stage = struct('initial_days',30,'development_days',50,'mid_days',60,'late_days',40);
            otherwise
                error('sim_riego:config_crop','Maíz grano: mes %d no soportado. Usar: 1,3,4,5,12.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.70;
        Cf.crop.Zr_max_m = 1.00;   % [m] Cuadro 22, Maiz grano: 1.0-1.7 m; extremo inferior (nota 1)
        Cf.p_base     = 0.55;

    % ------------------------------------------------------------------
    case 'maiz_dulce'
        % Cuadro 12: Kc_med=1.15, Kc_fin=1.05 (cosecha fresca)
        % Cuadro 17: Kcb_med=1.10, Kcb_fin=1.00 (cosecha fresca)
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 1.00;
        Cf.crop.h_max_m   = 1.50;
        Cf.crop.h_min_m   = 0.20;

        switch planting_month
            case {5,6}   % Mediterráneo
                Cf.crop.stage = struct('initial_days',20,'development_days',25,'mid_days',25,'late_days',10);
            case {10,12} % Clima árido
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',30,'late_days',10);
            otherwise
                error('sim_riego:config_crop','Maíz dulce: mes %d no soportado. Usar: 5,6,10,12.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.60;
        Cf.crop.Zr_max_m = 0.80;   % [m] Cuadro 22, Maiz dulce: 0.8-1.2 m; extremo inferior (nota 1)
        Cf.p_base     = 0.50;

    % ------------------------------------------------------------------
    case 'trigo_invierno'
        % Cuadro 12: Kc_ini=0.7 (suelo no-congelado), Kc_med=1.15, Kc_fin=0.25-0.40
        % Cuadro 17: Kcb_ini=0.15, Kcb_med=1.10, Kcb_fin=0.15-0.30
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.25;
        Cf.crop.h_max_m   = 1.00;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {11,12}   % Mediterráneo / España
                Cf.crop.stage = struct('initial_days',30,'development_days',140,'mid_days',40,'late_days',30);
            case 10        % Idaho, EU (larga temporada)
                Cf.crop.stage = struct('initial_days',160,'development_days',75,'mid_days',75,'late_days',25);
            otherwise
                error('sim_riego:config_crop','Trigo invierno: mes %d no soportado. Usar: 10,11,12.',planting_month);
        end

        Cf.crop.Zr_min_m = 1.20;
        Cf.crop.Zr_max_m = 1.50;   % [m] Cuadro 22, Trigo de Invierno: 1.5-1.8 m; extremo inferior (nota 1)
        Cf.p_base     = 0.55;

    % ------------------------------------------------------------------
    case 'trigo_primavera'
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.25;
        Cf.crop.h_max_m   = 1.00;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {3,4}   % 35-45°N latitud
                Cf.crop.stage = struct('initial_days',20,'development_days',25,'mid_days',60,'late_days',30);
            otherwise
                error('sim_riego:config_crop','Trigo primavera: mes %d no soportado. Usar: 3,4.',planting_month);
        end

        Cf.crop.Zr_min_m = 1.00;
        Cf.crop.Zr_max_m = 1.00;   % [m] Cuadro 22, Trigo de Primavera: 1.0-1.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.55;

    % ------------------------------------------------------------------
    case 'cebada'
        % Cuadro 12: Kc_med=1.15, Kc_fin=0.25
        % Cuadro 17: Kcb_med=1.10, Kcb_fin=0.15
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.15;
        Cf.crop.h_max_m   = 1.00;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {3,4}   % 35-45°N latitud
                Cf.crop.stage = struct('initial_days',20,'development_days',25,'mid_days',60,'late_days',30);
            case 11      % India central
                Cf.crop.stage = struct('initial_days',15,'development_days',25,'mid_days',50,'late_days',30);
            otherwise
                error('sim_riego:config_crop','Cebada: mes %d no soportado. Usar: 3,4,11.',planting_month);
        end

        Cf.crop.Zr_min_m = 1.00;
        Cf.crop.Zr_max_m = 1.00;   % [m] Cuadro 22, Cebada: 1.0-1.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.55;

    % ------------------------------------------------------------------
    case 'girasol'
        % Cuadro 12: Kc_med=1.00-1.15, Kc_fin=0.35
        % Cuadro 17: Kcb_med=0.95-1.10, Kcb_fin=0.25
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.00;
        Cf.crop.Kcb_end = 0.25;
        Cf.crop.h_max_m   = 2.00;
        Cf.crop.h_min_m   = 0.20;

        switch planting_month
            case {4,5}   % Mediterráneo / Calif.
                Cf.crop.stage = struct('initial_days',25,'development_days',35,'mid_days',45,'late_days',25);
            otherwise
                error('sim_riego:config_crop','Girasol: mes %d no soportado. Usar: 4,5.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.70;
        Cf.crop.Zr_max_m = 0.80;   % [m] Cuadro 22, Girasol: 0.8-1.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.45;

% =========================================================================
%  LEGUMINOSAS
% =========================================================================

    case 'frijol_verde'
        % Cuadro 12: Kc_med=1.05, Kc_fin=0.90
        % Cuadro 17: Kcb_med=1.00, Kcb_fin=0.80
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.00;
        Cf.crop.Kcb_end = 0.80;
        Cf.crop.h_max_m   = 0.40;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {2,3}   % Calif. / Mediterráneo
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',30,'late_days',10);
            case {8,9}   % Calif. / Egipto
                Cf.crop.stage = struct('initial_days',15,'development_days',25,'mid_days',25,'late_days',10);
            otherwise
                error('sim_riego:config_crop','Frijol verde: mes %d no soportado. Usar: 2,3,8,9.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.40;
        Cf.crop.Zr_max_m = 0.50;   % [m] Cuadro 22, Frijoles verdes: 0.5-0.7 m; extremo inferior (nota 1)
        Cf.p_base     = 0.45;

    % ------------------------------------------------------------------
    case 'frijol_seco'
        % Cuadro 12: Kc_med=1.15, Kc_fin=0.35
        % Cuadro 17: Kcb_med=1.10, Kcb_fin=0.25
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.25;
        Cf.crop.h_max_m   = 0.40;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {5,6}   % Climas continentales
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',40,'late_days',20);
            case {3,4}   % período seco-cálido
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',40,'late_days',20);
            otherwise
                error('sim_riego:config_crop','Frijol seco: mes %d no soportado. Usar: 3,4,5,6.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.50;
        Cf.crop.Zr_max_m = 0.60;   % [m] Cuadro 22, Frijoles secos: 0.6-0.9 m; extremo inferior (nota 1)
        Cf.p_base     = 0.45;

    % ------------------------------------------------------------------
    case 'garbanzo'
        % Cuadro 12 (grupo leguminosas): Kc_med=1.00, Kc_fin=0.35
        % Cuadro 17: Kcb_med=0.95, Kcb_fin=0.25
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.95;
        Cf.crop.Kcb_end = 0.25;
        Cf.crop.h_max_m   = 0.40;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {10,11}   % Mediterráneo / Región árida
                Cf.crop.stage = struct('initial_days',20,'development_days',35,'mid_days',75,'late_days',40);
            case {3,4}
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',60,'late_days',20);
            otherwise
                error('sim_riego:config_crop','Garbanzo: mes %d no soportado. Usar: 3,4,10,11.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.50;
        Cf.crop.Zr_max_m = 0.60;   % [m] Cuadro 22, Garbanzo: 0.6-1.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.50;

    % ------------------------------------------------------------------
    case 'haba_fresca'
        % Cuadro 12: Kc_med=1.15, Kc_fin=1.10
        % Cuadro 17: Kcb_med=1.10, Kcb_fin=1.05
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 1.05;
        Cf.crop.h_max_m   = 0.80;
        Cf.crop.h_min_m   = 0.15;

        switch planting_month
            case {3,4}   % Mediterráneo
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',35,'late_days',15);
            case 5       % Europa
                Cf.crop.stage = struct('initial_days',15,'development_days',25,'mid_days',35,'late_days',15);
            otherwise
                error('sim_riego:config_crop','Haba fresca: mes %d no soportado. Usar: 3,4,5.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.40;
        Cf.crop.Zr_max_m = 0.50;   % [m] Cuadro 22, Habas frescas: 0.5-0.7 m; extremo inferior (nota 1)
        Cf.p_base     = 0.45;

    % ------------------------------------------------------------------
    case 'haba_seca'
        % Cuadro 12: Kc_med=1.15, Kc_fin=0.30
        % Cuadro 17: Kcb_med=1.10, Kcb_fin=0.20
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.20;
        Cf.crop.h_max_m   = 0.80;
        Cf.crop.h_min_m   = 0.15;

        switch planting_month
            case {3,4}
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',35,'late_days',15);
            case {11}    % Europa (temporada larga)
                Cf.crop.stage = struct('initial_days',90,'development_days',45,'mid_days',40,'late_days',60);
            otherwise
                error('sim_riego:config_crop','Haba seca: mes %d no soportado. Usar: 3,4,11.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.40;
        Cf.crop.Zr_max_m = 0.50;   % [m] Cuadro 22, Habas secas: 0.5-0.7 m; extremo inferior (nota 1)
        Cf.p_base     = 0.45;

    % ------------------------------------------------------------------
    case 'guisante_fresco'
        % Cuadro 12: Kc_med=1.15, Kc_fin=1.10
        % Cuadro 17: Kcb_med=1.10, Kcb_fin=1.05
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 1.05;
        Cf.crop.h_max_m   = 0.50;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {3,4}   % Mediterráneo
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',35,'late_days',15);
            case 5       % Europa
                Cf.crop.stage = struct('initial_days',15,'development_days',25,'mid_days',35,'late_days',15);
            otherwise
                error('sim_riego:config_crop','Guisante fresco: mes %d no soportado. Usar: 3,4,5.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.60;
        Cf.crop.Zr_max_m = 0.60;   % [m] Cuadro 22, Guisantes frescos: 0.6-1.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.35;

    % ------------------------------------------------------------------
    case 'guisante_seco'
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.20;
        Cf.crop.h_max_m   = 0.50;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {3,4}
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',35,'late_days',15);
            otherwise
                error('sim_riego:config_crop','Guisante seco: mes %d no soportado. Usar: 3,4.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.60;
        Cf.crop.Zr_max_m = 0.60;   % [m] Cuadro 22, Guisantes secos: 0.6-1.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.40;

    % ------------------------------------------------------------------
    case 'soja'
        % Cuadro 12: Kc_med=1.15, Kc_fin=0.50
        % Cuadro 17: Kcb_med=1.10, Kcb_fin=0.30
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.30;
        Cf.crop.h_max_m   = 0.80;  % 0.5-1.0 m
        Cf.crop.h_min_m   = 0.15;

        switch planting_month
            case {5,6}    % Centro de EU / climas templados
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',60,'late_days',25);
            case 12       % Trópicos (Nov-Dic)
                Cf.crop.stage = struct('initial_days',15,'development_days',15,'mid_days',40,'late_days',15);
            case {10,11}  % siembra temprana
                Cf.crop.stage = struct('initial_days',15,'development_days',15,'mid_days',40,'late_days',15);
            otherwise
                error('sim_riego:config_crop','Soja: mes %d no soportado. Usar: 5,6,10,11,12.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.60;
        Cf.crop.Zr_max_m = 0.60;   % [m] Cuadro 22, Soya: 0.6-1.3 m; extremo inferior (nota 1)
        Cf.p_base     = 0.50;

    % ------------------------------------------------------------------
    case 'mani'
        % Cuadro 12: Kc_med=1.15, Kc_fin=0.60
        % Cuadro 17: Kcb_med=1.10, Kcb_fin=0.50
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.50;
        Cf.crop.h_max_m   = 0.40;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {4,5,6}   % Mediterráneo / latitudes altas
                Cf.crop.stage = struct('initial_days',35,'development_days',35,'mid_days',35,'late_days',35);
            case {10,11}   % Oeste de Africa (período seco)
                Cf.crop.stage = struct('initial_days',25,'development_days',35,'mid_days',45,'late_days',25);
            otherwise
                error('sim_riego:config_crop','Maní: mes %d no soportado. Usar: 4,5,6,10,11.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.50;
        Cf.crop.Zr_max_m = 0.50;   % [m] Cuadro 22, Mani: 0.5-1.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.50;

% =========================================================================
%  CULTIVOS TROPICALES
% =========================================================================

    case 'mandioca_1'
        % Yuca/Mandioca año 1 — Cuadro 12: Kc_med=0.80, Kc_fin=0.30
        % Cuadro 17: Kcb_med=0.70, Kcb_fin=0.20
        % Nota FAO-56: valores asumen no-estrés durante temporada lluviosa
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.70;
        Cf.crop.Kcb_end = 0.20;
        Cf.crop.h_max_m   = 1.00;
        Cf.crop.h_min_m   = 0.20;

        % Cuadro 11: L_ini=20, L_des=40, L_med=90, L_fin=60 (período lluvioso, trópicos)
        Cf.crop.stage = struct('initial_days',20,'development_days',40,'mid_days',90,'late_days',60);

        Cf.crop.Zr_min_m = 0.40;
        Cf.crop.Zr_max_m = 0.50;   % [m] Cuadro 22, Yuca ano 1: 0.5-0.8 m; extremo inferior (nota 1)
        Cf.p_base     = 0.35;

    % ------------------------------------------------------------------
    case 'mandioca_2'
        % Yuca/Mandioca año 2 — Cuadro 12: Kc_med=1.10, Kc_fin=0.50
        % Cuadro 17: Kcb_med=1.00, Kcb_fin=0.45
        Cf.crop.Kcb_initial = 0.30;
        Cf.crop.Kcb_mid = 1.00;
        Cf.crop.Kcb_end = 0.45;
        Cf.crop.h_max_m   = 1.50;
        Cf.crop.h_min_m   = 0.50;

        % Cuadro 11: L_ini=150, L_des=40, L_med=110, L_fin=60
        Cf.crop.stage = struct('initial_days',150,'development_days',40,'mid_days',110,'late_days',60);

        Cf.crop.Zr_min_m = 0.60;
        Cf.crop.Zr_max_m = 0.70;   % [m] Cuadro 22, Yuca ano 2: 0.7-1.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.40;

    % ------------------------------------------------------------------
    case 'batata'
        % Camote/Batata — Cuadro 12: Kc_med=1.15, Kc_fin=0.65
        % Cuadro 17: Kcb_med=1.10, Kcb_fin=0.55
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.55;
        Cf.crop.h_max_m   = 0.40;
        Cf.crop.h_min_m   = 0.05;

        switch planting_month
            case 4   % Mediterráneo
                Cf.crop.stage = struct('initial_days',20,'development_days',30,'mid_days',60,'late_days',40);
            case {9,10}  % Regiones tropicales (período lluvioso)
                Cf.crop.stage = struct('initial_days',15,'development_days',30,'mid_days',50,'late_days',30);
            otherwise
                error('sim_riego:config_crop','Batata: mes %d no soportado. Usar: 4,9,10.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.80;
        Cf.crop.Zr_max_m = 1.00;   % [m] Cuadro 22, Camote o Batata: 1.0-1.5 m; extremo inferior (nota 1)
        Cf.p_base     = 0.65;

    % ------------------------------------------------------------------
    case 'banana_1'
        % Banana primer año — Cuadro 12: Kc_ini=0.50, Kc_med=1.10, Kc_fin=1.00
        % Cuadro 17: Kcb_ini=0.15, Kcb_med=1.05, Kcb_fin=0.90
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.05;
        Cf.crop.Kcb_end = 0.90;
        Cf.crop.h_max_m   = 3.00;
        Cf.crop.h_min_m   = 0.30;

        % Cuadro 11: L_ini=120, L_des=90, L_med=120, L_fin=60 (Mediterráneo)
        Cf.crop.stage = struct('initial_days',120,'development_days',90,'mid_days',120,'late_days',60);

        Cf.crop.Zr_min_m = 0.40;
        Cf.crop.Zr_max_m = 0.50;   % [m] Cuadro 22, Banana 1er ano: 0.5-0.9 m; extremo inferior (nota 1)
        Cf.p_base     = 0.35;

    % ------------------------------------------------------------------
    case 'banana_2'
        % Banana segundo año
        % Cuadro 12: Kc_ini=1.00, Kc_med=1.20, Kc_fin=1.10
        % Cuadro 17: Kcb_ini=0.60, Kcb_med=1.10, Kcb_fin=1.05
        Cf.crop.Kcb_initial = 0.60;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 1.05;
        Cf.crop.h_max_m   = 4.00;
        Cf.crop.h_min_m   = 1.00;

        % Cuadro 11: L_ini=120, L_des=60, L_med=180, L_fin=5
        Cf.crop.stage = struct('initial_days',120,'development_days',60,'mid_days',180,'late_days',5);

        Cf.crop.Zr_min_m = 0.40;
        Cf.crop.Zr_max_m = 0.50;   % [m] Cuadro 22, Banana 2do ano: 0.5-0.9 m; extremo inferior (nota 1)
        Cf.p_base     = 0.35;

    % ------------------------------------------------------------------
    case 'cana_azucar'
        % Cuadro 12: Kc_ini=0.40, Kc_med=1.25, Kc_fin=0.75
        % Cuadro 17: Kcb_ini=0.15, Kcb_med=1.20, Kcb_fin=0.70
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.20;
        Cf.crop.Kcb_end = 0.70;
        Cf.crop.h_max_m   = 3.00;
        Cf.crop.h_min_m   = 0.30;

        % Cuadro 11 (caña virgen): L_ini=35, L_des=60, L_med=190, L_fin=120
        % Para latitudes bajas / trópicos
        Cf.crop.stage = struct('initial_days',35,'development_days',60,'mid_days',190,'late_days',120);

        Cf.crop.Zr_min_m = 1.00;
        Cf.crop.Zr_max_m = 1.20;   % [m] Cuadro 22, Cana de Azucar: 1.2-2.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.65;

% =========================================================================
%  CULTIVOS ADICIONALES COMUNES
% =========================================================================

    case 'papa'
        % Patata/Papa — Cuadro 12: Kc_med=1.15, Kc_fin=0.75
        % Cuadro 17: Kcb_med=1.10, Kcb_fin=0.65
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.10;
        Cf.crop.Kcb_end = 0.65;
        Cf.crop.h_max_m   = 0.60;
        Cf.crop.h_min_m   = 0.10;

        switch planting_month
            case {1,11}   % Clima semiarido
                Cf.crop.stage = struct('initial_days',25,'development_days',30,'mid_days',30,'late_days',30);
            case {4,5}    % Europa / Mediterráneo
                Cf.crop.stage = struct('initial_days',30,'development_days',35,'mid_days',50,'late_days',30);
            case 12       % Calif. Desierto
                Cf.crop.stage = struct('initial_days',30,'development_days',35,'mid_days',50,'late_days',25);
            otherwise
                error('sim_riego:config_crop','Papa: mes %d no soportado. Usar: 1,4,5,11,12.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.35;
        Cf.crop.Zr_max_m = 0.40;   % [m] Cuadro 22, Papa: 0.4-0.6 m; extremo inferior (nota 1)
        Cf.p_base     = 0.35;

    % ------------------------------------------------------------------
    case 'algodón'
        % Cuadro 12: Kc_med=1.15-1.20, Kc_fin=0.70-0.50
        % Cuadro 17: Kcb_med=1.10-1.15, Kcb_fin=0.50-0.40
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 1.15;
        Cf.crop.Kcb_end = 0.50;
        Cf.crop.h_max_m   = 1.35;
        Cf.crop.h_min_m   = 0.20;

        switch planting_month
            case {3,4,5}   % Egipto/Pakistan/Calif./Texas
                Cf.crop.stage = struct('initial_days',30,'development_days',50,'mid_days',60,'late_days',55);
            otherwise
                error('sim_riego:config_crop','Algodón: mes %d no soportado. Usar: 3,4,5.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.90;
        Cf.crop.Zr_max_m = 1.00;   % [m] Cuadro 22, Algodon: 1.0-1.7 m; extremo inferior (nota 1)
        Cf.p_base     = 0.65;

    % ------------------------------------------------------------------
    case 'vid_mesa'
        % Uvas de mesa/pasas — Cuadro 12: Kc_ini=0.30, Kc_med=0.85, Kc_fin=0.45
        % Cuadro 17: Kcb_ini=0.15, Kcb_med=0.80, Kcb_fin=0.40
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.80;
        Cf.crop.Kcb_end = 0.40;
        Cf.crop.h_max_m   = 2.00;
        Cf.crop.h_min_m   = 0.50;

        % Cuadro 11: L_ini=20, L_des=40, L_med=120, L_fin=60 (latitudes bajas)
        Cf.crop.stage = struct('initial_days',20,'development_days',40,'mid_days',120,'late_days',60);

        Cf.crop.Zr_min_m = 1.00;
        Cf.crop.Zr_max_m = 1.00;   % [m] Cuadro 22, Uvas mesa: 1.0-2.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.35;

    % ------------------------------------------------------------------
    case 'vid_vino'
        % Uvas para vino — Cuadro 12: Kc_ini=0.30, Kc_med=0.70, Kc_fin=0.45
        % Cuadro 17: Kcb_ini=0.15, Kcb_med=0.65, Kcb_fin=0.40
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.65;
        Cf.crop.Kcb_end = 0.40;
        Cf.crop.h_max_m   = 1.70;
        Cf.crop.h_min_m   = 0.50;

        % Cuadro 11: L_ini=30, L_des=60, L_med=40, L_fin=80 (latitudes medias)
        Cf.crop.stage = struct('initial_days',30,'development_days',60,'mid_days',40,'late_days',80);

        Cf.crop.Zr_min_m = 1.00;
        Cf.crop.Zr_max_m = 1.00;   % [m] Cuadro 22, Uvas vino: 1.0-2.0 m; extremo inferior (nota 1)
        Cf.p_base     = 0.45;

    % ------------------------------------------------------------------
    case 'olivo'
        % Olivos (40-60% cobertura del dosel) — Cuadro 12: Kc 0.65/0.70/0.70
        % Cuadro 17: Kcb 0.55/0.65/0.65
        % NOTA OLIVO: se usaron los valores específicos de España de
        % Pastor y Orgaz (1994), mencionados en la nota al pie del
        % Cuadro 12 (pag 113) del FAO-56. Estos difieren de los valores
        % genéricos del cuadro principal.
        Cf.crop.Kcb_initial = 0.55;
        Cf.crop.Kcb_mid = 0.65;
        Cf.crop.Kcb_end = 0.65;
        Cf.crop.h_max_m   = 4.00;
        Cf.crop.h_min_m   = 2.50;

        % Cuadro 11: L_ini=30, L_des=90, L_med=60, L_fin=90 (Mediterráneo)
        Cf.crop.stage = struct('initial_days',30,'development_days',90,'mid_days',60,'late_days',90);

        Cf.crop.Zr_min_m = 1.00;
        Cf.crop.Zr_max_m = 1.20;   % [m] Cuadro 22, Olivos: 1.2-1.7 m; extremo inferior (nota 1)
        Cf.p_base     = 0.65;

    % ------------------------------------------------------------------
    case 'alcachofa'
        % Cuadro 12: Kc_ini=0.50, Kc_med=1.00, Kc_fin=0.95
        % Cuadro 17: Kcb_ini=0.15, Kcb_med=0.95, Kcb_fin=0.90
        Cf.crop.Kcb_initial = 0.15;
        Cf.crop.Kcb_mid = 0.95;
        Cf.crop.Kcb_end = 0.90;
        Cf.crop.h_max_m   = 0.70;
        Cf.crop.h_min_m   = 0.15;

        % Cuadro 11: 1er año Abril California: 40-40-250-30
        % 2do año Mayo: 20-25-250-30
        switch planting_month
            case 4   % 1er año
                Cf.crop.stage = struct('initial_days',40,'development_days',40,'mid_days',250,'late_days',30);
            case 5   % 2do año
                Cf.crop.stage = struct('initial_days',20,'development_days',25,'mid_days',250,'late_days',30);
            otherwise
                error('sim_riego:config_crop','Alcachofa: mes %d no soportado. Usar: 4,5.',planting_month);
        end

        Cf.crop.Zr_min_m = 0.55;
        Cf.crop.Zr_max_m = 0.60;   % [m] Cuadro 22, Alcachofa: 0.6-0.9 m; extremo inferior (nota 1)
        Cf.p_base     = 0.45;

    otherwise
        % ----------------------------------------------------------------
        % Listado de cultivos disponibles para mensaje de error
        disponibles = [ ...
            "lechuga", "repollo", "zanahoria", "coliflor", "apio", "ajo", ...
            "espinaca", "rabano", "berenjena", ...
            "cebolla_seca", "cebolla_verde", "cebolla_semilla", ...
            "tomate", "tomate_empalizada", "pimiento", "pimiento_empalizada", ...
            "melon", "sandia", "pepino", "calabacin", ...
            "citricos_70", "citricos_50", "citricos_20", ...
            "fresa", "alcachofa", "olivo", "vid_mesa", "vid_vino", ...
            "maiz_grano", "maiz_dulce", "trigo_invierno", "trigo_primavera", ...
            "cebada", "girasol", "papa", "algodón", ...
            "frijol_verde", "frijol_seco", "garbanzo", ...
            "haba_fresca", "haba_seca", "guisante_fresco", "guisante_seco", ...
            "soja", "mani", ...
            "mandioca_1", "mandioca_2", "batata", ...
            "banana_1", "banana_2", "cana_azucar" ...
        ];
        error('sim_riego:config_crop', ...
            ['Cultivo desconocido: "%s".\n' ...
             'Cultivos disponibles:\n  %s'], ...
            name, strjoin(disponibles, ', '));
end

end
