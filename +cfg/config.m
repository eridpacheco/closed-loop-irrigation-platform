function [Cs, Ch, Cf] = config(lugar, v_cultivo, fecha_siembra, controlador, varargin)
%CONFIG  Entry point of the simulator configuration.
%
%   [Cs, Ch, Cf] = cfg.config(lugar, v_cultivo, fecha_siembra, controlador, ...)
%
%   Required arguments:
%     lugar          site name, e.g. "sevilla_bioalverde"; must match a folder
%                    under data/clima/
%     v_cultivo      crop name, one of the 51 defined in cfg.config_crop
%     fecha_siembra  planting date, "dd-MM-yyyy". The window must lie inside
%                    the site's climate CSV: 01-01-2022 to 31-12-2024 for
%                    sevilla_bioalverde, to 31-12-2025 for huelva_finca1.
%     controlador    "pulse", "manual", "custom" or "forecast_rh"
%
%   Options (name-value pairs, all with defaults):
%     "forcing_mode"    "climate" (default) | "custom"
%     "feedback_mode"   "open_loop" (default) | "hydrus_state" |
%                       "sensor_estimator"
%     "simulation_mode" alias of feedback_mode under other names ("open_loop",
%                       "close_loop" -> "hydrus_state", "sensor_model" ->
%                       "sensor_estimator")
%     "plant_model"     "fao56" (default): the plant model that predicts the
%                       controlled variable, dispatched in
%                       sim.run_reserve_model
%     "test_mode"       false (default) | true
%     "test_days"       5 (default) | number of days
%     "feddes"          "catalogo" (default): the Feddes parameters of the
%                       reference plant come from cfg.feddes_catalog for the
%                       case's crop; a crop without an entry gets the reserve
%                       set, with a warning, recorded in Ch.feddes_catalogo |
%                       "fijo": the fixed set in cfg.config_hydrus
%     "fc_method"       field-capacity criterion, overriding cfg.config_fao:
%                       "twarakavi" (its default, Eq. 5 of Twarakavi et al.
%                       2009), "twarakavi_eq7" or "vg" (van Genuchten at the
%                       head "h_fc_cm"). Applied before field capacity, the
%                       thresholds and the initial water contents are derived
%     "h_fc_cm"         matric head of field capacity [cm], negative; required
%                       with "vg"
%
%   Examples:
%     [Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", ...
%                               "20-04-2023", "pulse");
%     [Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", ...
%                               "20-04-2023", "pulse", ...
%                               "feedback_mode", "hydrus_state");
%
%   Calls the per-domain sub-configurations (cfg.config_hydrus,
%   cfg.config_soil, cfg.config_controlador, cfg.config_fao,
%   cfg.config_sensores, cfg.config_plots, cfg.config_custom_forcing,
%   cfg.config_crop) and then computes the derived quantities: field capacity
%   and wilting point from the van Genuchten parameters, the evaporative-layer
%   depths TEW and REW, the initial profile water contents (field capacity,
%   FAO-56 Eq. 87), the minimum surface pressure head of HYDRUS from the
%   season's mean air humidity and temperature (manual Eq. 2.74; this reads
%   the season's forcing once) and the spin-up settings.
%
%   feedback_mode selects the observability of the loop:
%     "open_loop"        the controller uses the plant-model prediction R_pred
%                        or its own schedule; no plant state is fed back
%     "sensor_estimator" partial feedback; the controlled variable R_est is
%                        reconstructed from the virtual sensor by the soft
%                        sensor whose coefficients are loaded here
%     "hydrus_state"     full-state feedback from the reference plant, R_HYDRUS
%
%   Soft-sensor coefficients are read from the auto-generated library
%   +cfg/sensor_estimator_coeffs.m through cfg.pick_estimator_coeffs, which
%   selects the set for this crop and planting month. When the file is absent
%   the identity (a = 1, b = 0) is used, with a warning if the run actually
%   needs it. Cs.estimator.coeffs_del_caso records in the archived
%   configuration whether the set belongs to this case.
%
%   Side effect: writes configuraciones.mat, holding Cs, Ch and Cf, to the
%   current folder.
%
%   HYDRUS units: L = cm, T = days, M = mol (see cfg.config_hydrus).
%
%   See also cfg.config_crop, cfg.pick_estimator_coeffs,
%   control.compute_daily_irrigation_mm, sim.setup_environment.
global fid_log
if isempty(fid_log); fid_log = 1; end
import cfg.*

Cs = struct();
Ch = struct();
Cf = struct();

%% Rutas
Cs.paths.root_dir    = fileparts(fileparts(mfilename('fullpath')));  % Carpeta raiz (padre de +cfg/)
Ch.paths.ref_rel     = 'ref_templates';   % Carpeta (relativa a root_dir) con los archivos plantilla originales de HYDRUS
Ch.paths.hydrus_exec = 'C:/Program Files (x86)/PC-Progress/Hydrus-1D 4.xx/H1D_CALC.exe';

%% Configuraciones generales de simulacion
Cs.sim.timebase = "day";                 % Base temporal: "hour" o "day"
if Cs.sim.timebase == "hour"
    Cs.sim.dt_hours = 1;                  % Duracion del paso de simulacion logico [h]
else
    Cs.sim.dt_hours = 24;                 % Si se trabaja en base diaria, un paso logico son 24 h
end
Cs.sim.steps_per_day = 24 / Cs.sim.dt_hours;  % Numero de pasos logicos por dia

%% Modo test (datos ficticios configurables)
Cs.test_mode.enabled = false;          % true: usa datos ficticios en lugar de clima real
Cs.test_mode.days = 5;                 % Numero de dias a simular en modo test
Cs.test_mode.ET0_mm = 5.0;             % ET0 diario fijo [mm/dia]
Cs.test_mode.Prec_mm = 0.0;            % Precipitacion diaria fija [mm/dia]
% Valores climaticos de apoyo (constantes) para Kcb
Cs.test_mode.RHmin_pct = 45;           % Humedad relativa minima [%]
Cs.test_mode.U10_ms = 2.0;             % Viento a 10 m [m/s]
Cs.test_mode.Tmax_C = 25;              % Temperatura maxima diaria [C]
Cs.test_mode.Tmin_C = 15;              % Temperatura minima diaria [C]

%% Opciones adicionales (name-value pairs)
Cs.feedback_mode = "open_loop";        % Fuente de realimentacion FAO: open_loop | hydrus_state | sensor_estimator

% Modelo de planta (ranura): "fao56" = balance FAO-56 horario en reserva
% (fao.Water_Reserve_FAO56). Uno nuevo: su funcion, un case en
% sim.run_reserve_model y su nombre en local_validate_plant_model.
Cs.plant_model = "fao56";

% Reparto del deficit de transpiracion en los lados humedo y seco de Feddes
% (hydrus.split_uptake_deficit), calculado al cerrar la corrida para
% metrics.txt y results_summary.mat (sim.control_metrics). Relee los 25
% perfiles horarios de cada dia archivado.
% false lo omite; ningun otro valor de metrics.txt cambia.
Cs.metrics.reparto_feddes = true;

% Origen de las forzantes climaticas:
%   "climate" -> datos CSV reales o test_mode sintetico (comportamiento por defecto)
%   "custom"  -> vectores definidos manualmente en config_custom_forcing.m
Cs.forcing_mode = "climate";

% Origen de los parametros de Feddes: "catalogo" (cfg.feddes_catalog) o "fijo".
opt_feddes = "catalogo";

% Criterio de capacidad de campo, si la llamada lo cambia (ver cfg.config_fao).
% Se aplica tras config_fao y antes de derivar theta_FC, los umbrales y el
% estado inicial: un ajuste posterior a cfg.config ya no lo alcanzaria.
opt_fc_method = string.empty;
opt_h_fc_cm   = [];

% Permiten configurar modos de simulacion directamente desde la llamada
% a cfg.config(), sin necesidad de editar este archivo manualmente.
for i = 1:2:length(varargin)
    key = lower(string(varargin{i}));
    val = varargin{i+1};
    switch key
        case "forcing_mode"
            Cs.forcing_mode = string(val);
        case "feedback_mode"
            Cs.feedback_mode = string(val);
        case "plant_model"
            Cs.plant_model = string(val);
        case "simulation_mode"
            Cs.feedback_mode = local_feedback_mode_from_legacy(string(val));
        case "test_mode"
            Cs.test_mode.enabled = logical(val);
        case "test_days"
            Cs.test_mode.days = val;
        case "feddes"
            opt_feddes = lower(string(val));
        case "fc_method"
            opt_fc_method = string(val);
        case "h_fc_cm"
            opt_h_fc_cm = val;
        otherwise
            error('sim_riego:config', ...
                'Opcion desconocida: "%s". Opciones validas: forcing_mode, feedback_mode, plant_model, simulation_mode (legacy), test_mode, test_days, feddes, fc_method, h_fc_cm.', key);
    end
end
Cs.feedback_mode = local_validate_feedback_mode(Cs.feedback_mode);
Cs.plant_model   = local_validate_plant_model(Cs.plant_model);

%% Crop case identity (NO MODIFICAR: gestionado externamente)
Cs.crop.location       = lugar;           % Ubicacion del cultivo (ej. "sevilla", "huelva", "la colmena")
Cs.crop.name           = v_cultivo;       % Nombre del cultivo (ej. "lechuga", "pimiento", "acelga")
Cs.crop.planting_date  = fecha_siembra;   % Fecha de siembra "dd-MM-yyyy"; dentro del CSV de clima del sitio (ver la ayuda)
Cs.crop.planting_month = month(datetime(fecha_siembra, 'InputFormat', 'dd-MM-yyyy'));  % Mes extraido automaticamente

%% Sub-configuraciones por dominio
Ch = config_hydrus(Ch);
[Cs, Ch] = config_soil(Cs, Ch);
Cs = config_controlador(Cs, controlador);

% Ruta por defecto del archivo de previsiones. Se resuelve aqui porque
% Cs.crop.location y Cs.paths.root_dir ya estan fijados mas arriba.
% Es el PUNTO DE ENTRADA al archivo, no necesariamente el unico fichero: si la
% temporada cruza el 31 de diciembre, clima.load_forecast_tigge deriva de esta
% ruta el fichero de cada anio que abarque. Aqui no se sabe cuantos dias dura la
% temporada -n_days se fija en sim.load_and_prepare_climate-, y por eso la
% expansion vive en el cargador y no aqui.
% Con el oraculo no se lee ningun archivo y no se resuelve.
if control.usa_prevision(Cs) && control.fuente_prevision(Cs) == "tigge" && ...
        strlength(Cs.controlador.fichero_prevision) == 0
    anio_siembra = year(datetime(fecha_siembra, 'InputFormat', 'dd-MM-yyyy'));
    Cs.controlador.fichero_prevision = fullfile(Cs.paths.root_dir, 'data', 'clima', ...
        char(Cs.crop.location), sprintf('tigge_ensemble_%d.csv', anio_siembra));
end

Cf = config_fao(Cf, Ch);
if ~isempty(opt_fc_method); Cf.fc_method = opt_fc_method; end
if ~isempty(opt_h_fc_cm);   Cf.h_fc_cm   = opt_h_fc_cm;   end
Cs = config_sensores(Cs);

% Control de PLAUSIBILIDAD de la lectura de la sonda. Sin el, la realimentacion
% solo descartaria un NaN, y una sonda PEGADA -valor constante, o fuera del
% rango fisico del suelo- pasaria el filtro y realimentaria. Es el modo de fallo
% mas comun de una sonda de campo.
%
% RECHAZAR NO ES RECORTAR. La lectura que no supera estos controles se descarta
% (sim.run_sensing la pone a NaN) y el dia se propaga en lazo abierto. La
% reconstruccion NO se recorta a un techo fisico: las excursiones altas de la
% lectura pueden ser mojados reales.
%
% El rango fisico sale del SUELO DEL CASO, no de un literal: theta_r y theta_s
% del van Genuchten que ya esta en Ch (config_soil). El margen existe porque la
% lectura es una media por la regla del trapecio sobre la ventana de la sonda y
% puede rozar los extremos sin ser mala.
vg_sonda = Ch.selector_in.B.soil;
Cs.estimator.validez.theta_min = max(0, vg_sonda.theta_r - 0.02);
Cs.estimator.validez.theta_max = min(1, vg_sonda.theta_s + 0.02);
% Varianza nula: una sonda pegada repite el MISMO valor de fin de dia. Con tres
% dias iguales a 1e-6 se rechaza; en un suelo con riego o evaporacion, tres dias
% con variacion nula no es una condicion de operacion, es un instrumento muerto.
% El historial de sim.init_state se dimensiona con este numero, asi que subirlo
% no apaga el control.
% ATENCION al margen real: Nod_Inf.out imprime la humedad con CUATRO decimales,
% y la lectura es una media trapezoidal de esos valores, asi que el menor paso
% posible es del orden de 1e-4, no de 1e-6. Un perfil casi estatico que redondee
% al mismo valor tres dias seguidos se rechazaria estando sano; cuantas lecturas
% rechaza en una temporada lo dice results.FAO56.sensor_rechazo.
Cs.estimator.validez.dias_pegada = 3;
Cs.estimator.validez.tol_pegada  = 1e-6;
% Salto horario imposible entre dos horas consecutivas [m3/m3]. Un riego de 10 mm
% en 0,1 m de ventana sube la humedad ~0,10; 0,15 deja pasar el mojado real y
% rechaza el salto instrumental. NO se ha calibrado contra una sonda real: es un
% valor declarado, no medido.
Cs.estimator.validez.salto_max_h = 0.15;
% Con false no se aplica ningun control.
Cs.estimator.validez.activo = true;

%% Estimador basado en sensores (feedback_mode="sensor_estimator")
% Funcion de transferencia de representatividad: theta_bar = a*theta_s + b.
% Los coeficientes se generan con calibrate_sensor_estimator.m -> +cfg/sensor_estimator_coeffs.m
% Si el fichero no existe todavia, se usa la identidad (a=1, b=0).
Cs.estimator.sensor_id = "S_{est}";
% Plug-in de reconstruccion activo. "affine": mapa de coeficientes constantes.
% "affine_zr_slope" (M5): la pendiente depende de la profundidad radicular,
% theta_bar = (a + c*Zr)*theta_s + b. En una temporada Zr crece casi linealmente
% con el tiempo, y el termino en Zr absorbe tambien la deriva de la temporada.
% Por defecto "affine", la opcion conservadora: que mapa conviene depende del
% regimen, y se mide fuera de muestra frente a la sonda sin calibrar.
% Ver sweep_sensor_depth.m / analyze_sensor_depth.m.
Cs.estimator.model     = "affine";
coeffs_file = fullfile(Cs.paths.root_dir, '+cfg', 'sensor_estimator_coeffs.m');
if exist(coeffs_file, 'file') == 2
    % El fichero es una biblioteca: se elige el juego del cultivo y mes de
    % siembra en curso. cfg.pick_estimator_coeffs avisa si hay que recurrir a
    % otro regimen.
    [Cs.estimator.a, Cs.estimator.b, Cs.estimator.meta, hay_juego_propio] = ...
        cfg.pick_estimator_coeffs(Cs.crop.name, Cs.crop.planting_month);
    % Queda anotado en la configuracion archivada de la corrida: si los
    % coeficientes vienen de otro regimen, el aviso de consola se pierde pero
    % esto no, y cualquier lectura posterior del .mat lo ve.
    Cs.estimator.coeffs_del_caso = hay_juego_propio;
    % Segundo plug-in: M5, solo la pendiente depende de Zr.
    if isfield(Cs.estimator.meta, 'zr5')
        Cs.estimator.zr5 = Cs.estimator.meta.zr5;
    end
    % Los coeficientes NO son transferibles entre cultivos ni entre geometrias
    % de sensor: la relacion entre lectura puntual y media de zona radicular
    % depende de ambos. Avisar si se estan usando fuera de su caso.
    local_check_estimator_coeffs(Cs);
else
    Cs.estimator.a = 1.0;
    Cs.estimator.b = 0.0;
    Cs.estimator.meta = struct('season', 'sin calibrar (identidad a=1, b=0)');
    if Cs.feedback_mode == "sensor_estimator"
        warning('sim_riego:estimador', ...
            ['No existe +cfg/sensor_estimator_coeffs.m: se usa la identidad (a=1, b=0), ' ...
             'que supone que el sensor representa exactamente la media de la zona ' ...
             'radicular. Ejecute calibrate_sensor_estimator.m.']);
    end
end

Cs = config_plots(Cs);
if Cs.forcing_mode == "custom"
    Cs = config_custom_forcing(Cs);
end

%% Carga de parametros FAO-56 del cultivo (NO MODIFICAR)
[Cs, Cf] = config_crop(Cs, Cf, Cs.crop.name, Cs.crop.planting_month);

%% Parametros de Feddes del cultivo (cfg.feddes_catalog)
% Van AQUI: despues de conocer el cultivo y ANTES de que P3 fije el punto de
% marchitez de FAO-56 (Cf.theta_wp, abajo). Cambiar de cultivo mueve asi la TAW
% de FAO-56 donde P3 no es -16000 cm (pradera, maiz). Un cultivo sin entrada no
% se detiene: recibe el juego de reserva, lo dice y queda registrado en
% Ch.feddes_catalogo, que viaja con la configuracion archivada de la corrida.
switch opt_feddes
    case "catalogo"
        [Fcat, Ch.feddes_catalogo] = cfg.feddes_catalog(Cs.crop.name);
        for fn = string(fieldnames(Fcat))'
            Ch.selector_in.G.Feddes.(fn) = Fcat.(fn);
        end
        if ~Ch.feddes_catalogo.propio
            warning('sim_riego:feddes', ...
                ['El cultivo "%s" no tiene entrada en el catalogo de Feddes ' ...
                 '(Wesseling 1991; Taylor y Ashcroft 1972). Se usa el juego de ' ...
                 'reserva: %s.'], Cs.crop.name, Ch.feddes_catalogo.entrada);
        end
    case "fijo"
        Ch.feddes_catalogo = struct('entrada', "fijo", 'fuente', "cfg.config_hydrus", ...
                                    'propio', false, 'relleno', "");
    otherwise
        error('sim_riego:config', 'Opcion "feddes" no reconocida: "%s". Use "catalogo" o "fijo".', opt_feddes);
end

%% Calculos derivados FAO-56/HYDRUS
hydrus_soil = local_vg_soil(Ch.selector_in.B.soil);
fao_soil_eff = local_vg_soil(Cf.soil);

% Caracteristica de drenaje de Raes (ver cfg.config_fao).
switch Cf.tau_mode
    case "ksat"
        Cf.tau = fao.drainage_tau(fao_soil_eff.K_sat);
        Cf.tau_fuente = sprintf('AquaCrop 7.1 Ec. 3.7b, Ksat = %.2f mm/dia', 10*fao_soil_eff.K_sat);
    case "manual"
        assert(isfinite(Cf.tau) && Cf.tau >= 0 && Cf.tau <= 1, 'sim_riego:config', ...
            'tau debe estar en [0, 1]; vale %g.', Cf.tau);
        Cf.tau_fuente = "manual";
    otherwise
        error('sim_riego:config', 'tau_mode no reconocido: "%s". Opciones: "ksat", "manual"', Cf.tau_mode);
end
% Con los criterios de Twarakavi, Cf.h_fc_cm es SALIDA (la cabeza que
% corresponde a theta_FC en el suelo del plant model); con "vg" es entrada.
[Cf.theta_fc, h_fc_fao] = local_calc_theta_fc(fao_soil_eff, Cf.fc_method, Cf.h_fc_cm, Cf.q_fc_cm_d);
Cf.h_fc_cm = h_fc_fao;
Cf.theta_wp = hydrus.calc_wilting_point_vg(fao_soil_eff.theta_r, fao_soil_eff.theta_s, fao_soil_eff.alpha, fao_soil_eff.n, Ch.selector_in.G.Feddes.P3);
hydrus_theta_fc = local_calc_theta_fc(hydrus_soil, Cf.fc_method, Cf.h_fc_cm, Cf.q_fc_cm_d);
E = fao.evap_layer_params(Cf.theta_fc, Cf.theta_wp, Cf.Ze_m, Cf.rew_method);
Cf.theta_delta_Zr = Cf.theta_wp;  % [m3/m3] rama viva para delta_Zr_mode="manual".

Cf.REW_mm = E.REW_mm;       % AFE (Agotamiento facilmente evaporable)
Cf.TEW_mm = E.TEW_mm;       % AET (Agotamiento total evaporable)
if Cf.theta_fc < Cf.theta_wp
    warning('theta_fc < theta_wp. Revisa h_theta_* en cultivo (FC~33 kPa; WP~1500 kPa).');
end

%% Condiciones iniciales del perfil de humedad
% HYDRUS y FAO-56 pueden inicializarse con valores diferentes de theta.
% theta_hydrus: contenido volumetrico inicial para el perfil HYDRUS (PROFILE.DAT).
% theta_fao:    contenido volumetrico inicial para el balance FAO-56
%               (de donde se derivan W_Res, W_Res_SL, Dr, De).
% Los dos arrancan en capacidad de campo: FAO-56, Ec. 87 y el texto que la sigue
% (p. 170): tras una lluvia fuerte o un riego puede tomarse la zona radicular
% cerca de capacidad de campo, Dr = 0. Con la theta_FC de Twarakavi (flujo
% q_fc con gradiente unitario) y drenaje libre en el fondo, la columna uniforme
% en theta_FC drena justo q_fc: arranca casi estacionaria.
Ch.initial.theta_hydrus = hydrus_theta_fc;   % HYDRUS: capacidad de campo
Cf.initial.theta_fao    = Cf.theta_fc;       % FAO-56: capacidad de campo
Ch.profile_dat.theta_init = Ch.initial.theta_hydrus;

%% Presion minima en superficie de HYDRUS (hCritA)
% Con hCritA_mode = "kelvin_season", la del equilibrio con el vapor del aire a la
% humedad y temperatura MEDIAS del forzamiento de esta temporada (manual 4.17,
% Ec. 2.74; hydrus.hcrita_kelvin). Se lee el mismo forzamiento que usara la
% corrida, con clima.load_timeseries, por eso va aqui, con el cultivo y el
% forzamiento ya configurados. Queda en Ch.atmosph_in.hCritA_cm y viaja con la
% configuracion archivada de la corrida.
switch string(Ch.atmosph_in.hCritA_mode)
    case "kelvin_season"
        cl_hA = clima.load_timeseries(Cs, Cf);
        n_h   = 24 * sum([Cf.crop.stage.initial_days, Cf.crop.stage.development_days, ...
                          Cf.crop.stage.mid_days, Cf.crop.stage.late_days]);
        n_h   = min(n_h, height(cl_hA.hourly));
        [Ch.atmosph_in.hCritA_cm, Ch.atmosph_in.hCritA_info] = hydrus.hcrita_kelvin( ...
            cl_hA.hourly.RH(1:n_h), cl_hA.hourly.T_C(1:n_h));
        fprintf(fid_log, 'hCritA = %.4g cm (Ec. 2.74 a HR media %.1f %% y T media %.1f C)\n', ...
            Ch.atmosph_in.hCritA_cm, Ch.atmosph_in.hCritA_info.RH_mean_pct, ...
            Ch.atmosph_in.hCritA_info.T_mean_C);
    case "fixed"
        assert(isfinite(Ch.atmosph_in.hCritA_cm) && Ch.atmosph_in.hCritA_cm > 0, 'sim_riego:config', ...
            'hCritA_mode = "fixed" necesita Ch.atmosph_in.hCritA_cm finito y positivo; vale %g.', ...
            Ch.atmosph_in.hCritA_cm);
    otherwise
        error('sim_riego:config', 'hCritA_mode no reconocido: "%s". Opciones: "kelvin_season", "fixed".', ...
            string(Ch.atmosph_in.hCritA_mode));
end

%% Spin-up (precalentamiento) de HYDRUS
% Ejecuta HYDRUS durante N dias antes del bucle principal, repitiendo el
% forzamiento meteorologico del dia 1 sin riego, y usa el perfil final como
% condicion inicial del dia 1 "real" en lugar del perfil uniforme de arriba.
Cs.spinup.enabled  = true;    % true: ejecutar spin-up; false: omitir
Cs.spinup.days     = 3;       % Numero de dias de precalentamiento (tipico: 2-5)
Cs.spinup.sync_fao  = true;   % true: tras spin-up, FAO-56 arranca con reserva
                              %       recalculada desde perfil HYDRUS (coherencia).
                              % false: FAO-56 conserva su CI desde Cf.initial.theta_fao.
%% Validacion de coherencia de vectores custom
if Cs.forcing_mode == "custom"
    if Cs.custom_forcing.resolution == "hourly"
        n_forcing = size(Cs.custom_forcing.ET0_mm, 1);
    else
        n_forcing = length(Cs.custom_forcing.ET0_mm);
    end
    n_prec = size(Cs.custom_forcing.Prec_mm, 1);
    assert(n_prec == n_forcing, ...
        'sim_riego:config', ...
        'custom_forcing: Prec_mm (%d dias) y ET0_mm (%d dias) deben tener la misma longitud.', ...
        n_prec, n_forcing);
end
if lower(string(controlador)) == "custom"
    cst = Cs.controlador.custom;
    if cst.resolution == "daily"
        n_ctrl = length(cst.riego_mm);
    else
        n_ctrl = size(cst.riego_mm, 1);
    end
    if isfield(cst, 'hora_inicio') && ~isempty(cst.hora_inicio)
        assert(length(cst.hora_inicio) >= n_ctrl, ...
            'sim_riego:config', ...
            'controlador custom: hora_inicio (%d) debe tener al menos %d elementos.', ...
            length(cst.hora_inicio), n_ctrl);
    end
    if isfield(cst, 'duracion_h') && ~isempty(cst.duracion_h)
        assert(length(cst.duracion_h) >= n_ctrl, ...
            'sim_riego:config', ...
            'controlador custom: duracion_h (%d) debe tener al menos %d elementos.', ...
            length(cst.duracion_h), n_ctrl);
    end
end

%% --- Guardado a .mat  -----------------------
outFile = 'configuraciones.mat';        % Nombre del archivo .mat donde se guarda la configuracion
save(outFile, 'Cs', 'Ch', 'Cf');
fprintf(fid_log, 'Configuracion guardada en: %s\n', outFile);
end

function feedback_mode = local_feedback_mode_from_legacy(simulation_mode)
switch simulation_mode
    case "open_loop"
        feedback_mode = "open_loop";
    case "close_loop"
        feedback_mode = "hydrus_state";
    case "sensor_model"
        feedback_mode = "sensor_estimator";
    otherwise
        error('sim_riego:config', ...
            'simulation_mode legacy no reconocido: "%s". Opciones legacy: open_loop, close_loop, sensor_model.', ...
            char(simulation_mode));
end
feedback_mode = local_validate_feedback_mode(feedback_mode);
end

function feedback_mode = local_validate_feedback_mode(feedback_mode)
feedback_mode = string(feedback_mode);
valid_modes = ["open_loop", "hydrus_state", "sensor_estimator"];
if ~isscalar(feedback_mode) || ~ismember(feedback_mode, valid_modes)
    error('sim_riego:config', ...
        'feedback_mode no reconocido: "%s". Opciones: %s.', ...
        char(feedback_mode), char(strjoin(valid_modes, ', ')));
end
end

function plant_model = local_validate_plant_model(plant_model)
% Antes del dia 1: un nombre desconocido no debe descubrirse tras el spin-up.
% La lista es la de los case de sim.run_reserve_model (local_modelo_planta).
plant_model = string(plant_model);
valid_models = "fao56";
if ~isscalar(plant_model) || ~ismember(plant_model, valid_models)
    error('sim_riego:config', ...
        'plant_model no reconocido: "%s". Opciones: %s.', ...
        char(plant_model), char(strjoin(valid_models, ', ')));
end
end

function local_check_estimator_coeffs(Cs)
%LOCAL_CHECK_ESTIMATOR_COEFFS  Warns when the coefficients are not this case's.
%
%   The coefficients (a, b) translate a point reading into the mean root-zone
%   water content. That relation depends on the crop, through rooting depth and
%   its growth, on the soil and on where the sensor sits, so a set is only
%   valid for the case it was fitted on. This check compares crop, sensor depth
%   and sensor window; the soil is not compared. It warns rather than aborting:
%   using a set outside its case is an error of interpretation, not of
%   execution, and can be deliberate in a sensitivity study.

if ~isfield(Cs, 'estimator') || ~isfield(Cs.estimator, 'meta'); return; end
meta = Cs.estimator.meta;

% Solo importa cuando los coeficientes se van a usar de verdad.
if Cs.feedback_mode ~= "sensor_estimator"; return; end

problemas = string.empty;

if isfield(meta, 'crop') && isfield(Cs, 'crop') && isfield(Cs.crop, 'name')
    if string(meta.crop) ~= string(Cs.crop.name)
        problemas(end+1) = sprintf('cultivo (calibrado con "%s", se simula "%s")', ...
            string(meta.crop), string(Cs.crop.name));
    end
end

if isfield(meta, 'sensor_depth_cm')
    ids = string({Cs.sensors.ID});
    j = find(ids == Cs.estimator.sensor_id, 1);
    if ~isempty(j)
        if abs(Cs.sensors(j).Depth_cm - meta.sensor_depth_cm) > 1e-6
            problemas(end+1) = sprintf('profundidad del sensor (calibrado a %.2f cm, ahora %.2f cm)', ...
                meta.sensor_depth_cm, Cs.sensors(j).Depth_cm);
        end
        if isfield(meta, 'sensor_range_cm') && abs(Cs.sensors(j).Range_cm - meta.sensor_range_cm) > 1e-6
            problemas(end+1) = sprintf('ventana del sensor (calibrada %.2f cm, ahora %.2f cm)', ...
                meta.sensor_range_cm, Cs.sensors(j).Range_cm);
        end
    end
end

if ~isempty(problemas)
    warning('sim_riego:estimador', ...
        ['Los coeficientes de +cfg/sensor_estimator_coeffs.m no corresponden a este caso: %s. ' ...
         'Vuelva a ejecutar calibrate_sensor_estimator.m para el caso actual.'], ...
        char(strjoin(problemas, '; ')));
end
end

function soil = local_vg_soil(S)
fields = {'theta_r', 'theta_s', 'alpha', 'n', 'K_sat', 'l'};
soil = struct();
for i = 1:numel(fields)
    f = fields{i};
    if ~isfield(S, f)
        error('sim_riego:config', 'Falta el parametro de suelo "%s".', f);
    end
    soil.(f) = S.(f);
end
end

function [theta_fc, h_fc_cm] = local_calc_theta_fc(soil, fc_method, h_fc_cm, q_fc_cm_d)
% Capacidad de campo de un suelo VGM segun Cf.fc_method (ver cfg.config_fao).
% Con "vg" devuelve h_fc_cm tal cual; con Twarakavi, la cabeza calculada.
switch fc_method
    case "vg"
        assert(isfinite(h_fc_cm) && h_fc_cm < 0, 'sim_riego:config', ...
            'fc_method = "vg" necesita Cf.h_fc_cm finito y negativo; vale %g.', h_fc_cm);
        theta_fc = hydrus.calc_field_capacity_vg(soil.theta_r, soil.theta_s, soil.alpha, soil.n, h_fc_cm);
    case "twarakavi"
        [theta_fc, h_fc_cm] = hydrus.calc_field_capacity_twarakavi(soil.theta_r, soil.theta_s, ...
            soil.alpha, soil.n, soil.K_sat, soil.l, q_fc_cm_d, "eq5");
    case "twarakavi_eq7"
        [theta_fc, h_fc_cm] = hydrus.calc_field_capacity_twarakavi(soil.theta_r, soil.theta_s, ...
            soil.alpha, soil.n, soil.K_sat, soil.l, q_fc_cm_d, "eq7");
    otherwise
        error('sim_riego:config', ...
            'fc_method no reconocido: "%s". Opciones: "vg", "twarakavi", "twarakavi_eq7"', fc_method);
end
end
