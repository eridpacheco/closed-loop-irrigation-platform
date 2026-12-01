function Ch = config_hydrus(Ch)
%CONFIG_HYDRUS  Configuration of the HYDRUS-1D reference plant.
%
%   Ch = cfg.config_hydrus(Ch)
%
%   Sets everything the solver needs: the SELECTOR.IN blocks, the profile
%   geometry and mesh, the root-distribution model, and the defaults for
%   ATMOSPH.IN.
%
%   SELECTOR.IN. Block A fixes the units, L = cm, T = days, M = mol, and the
%   process flags: water flow and root uptake on, solute transport and heat
%   off. Block B holds the convergence tolerances and the bottom boundary
%   condition, free drainage. Block C holds the time stepping; dtMax is 15 min
%   so that the wetting front of a drip pulse, which crosses the surface layer
%   within the hour, is resolved over several steps. Block G holds the Feddes
%   root water uptake parameters.
%
%   Profile. The domain runs from 0 to -200 cm, negative downwards, on a
%   non-uniform mesh of about 261 nodes: 0.2 cm spacing over the first 10 cm,
%   0.5 cm down to 30 cm and 1 cm to the bottom, so that sharp wetting fronts
%   are resolved where they occur.
%
%   ROOTDIST.IN. Four normalised root density models are available, all
%   integrating to one over the root zone: "linear", "uniform", "hoffman_vg"
%   and "vrugt"; z_star_frac applies to "vrugt" only.
%
%   Block B takes TolTh and TolH from the manual (4.17, Table 12.2) and MaxIt =
%   50 from the range of its Section 7.4.2 (10 to 50); with 20 the reference
%   season does not converge. Block C's step multipliers and iteration bounds
%   (1.3, 0.7, 3, 7) lie in the ranges of the same section.
%
%   ATMOSPH.IN and METEO.IN. Of the atmospheric block only the two surface
%   pressure-head limits reach the file: hCritS = 0 cm, the manual's usual
%   value, and hCritA, which by default (hCritA_mode = "kelvin_season")
%   cfg.config derives from the season's mean air humidity and temperature
%   with the manual's Eq. 2.74 (hydrus.hcrita_kelvin). The other values are
%   defaults from the reference project; the surface fluxes are overwritten
%   each day from the FAO-56 forcing, and METEO.IN is not used because lMeteo
%   is false.
%
%   See also cfg.config, hydrus.write_SELECTOR_IN, hydrus.write_ATMOSPH_IN,
%   hydrus.write_ROOTDIST_IN.

%% Archivo SELECTOR.IN
% --- BLOCK A: BASIC INFORMATION -----------------------------------------
Ch.selector_in.A.units.L = "cm";         % Unidad de longitud usada en HYDRUS
Ch.selector_in.A.units.T = "days";       % Unidad de tiempo ("days"); dt y tMax estaran en dias
Ch.selector_in.A.units.M = "mol";        % Unidad de masa para solutos

% Flags principales (se corresponden con el SELECTOR.IN de referencia)
Ch.selector_in.A.lWat    = true;         % Resolver flujo de agua
Ch.selector_in.A.lChem   = false;        % Solute transport disabled (water-only simulator)
Ch.selector_in.A.lTemp   = false;        % Resolver transporte de calor (aqui desactivado)
Ch.selector_in.A.lSink   = true;         % Considerar extraccion radicular
% lRoot activa el modelo de crecimiento radicular INTERNO de HYDRUS, que aqui
% sobra: el simulador ya calcula Zr(t) con fao.root_depth y reescribe la
% distribucion cada dia. Con lRoot = true y el BLOQUE D en 0 (profundidad dada
% con las condiciones de contorno, manual 4.17, Tabla 12.4), HYDRUS recibiria la
% Zr diaria por la columna RootDepth de ATMOSPH.IN y aplicaria su PROPIA
% distribucion (Ec. 2.17 del manual), sin leer la columna Beta. Con lRoot = false
% la distribucion la fija la columna Beta de PROFILE.DAT, que es constante
% dentro del dia -que es lo que dura una corrida- y se reescribe en la del dia
% siguiente.
Ch.selector_in.A.lRoot   = false;        % Crecimiento radicular: lo lleva el simulador
Ch.selector_in.A.lMeteo  = false;        % No usar archivo METEO.IN
Ch.selector_in.A.lFluxes = true;         % Guardar flujos en salidas

% --- BLOCK B: WATER FLOW INFORMATION ------------------------------------
% TolTh y TolH: los recomendados por el manual 4.17, Tabla 12.2 (p. 189).
% MaxIt: 50, dentro del rango que da el manual en la Sec. 7.4.2 d (p. 110,
% "usually between 10 and 50"); la Tabla 12.2 dice "usually 20". Con 20 y estas
% tolerancias HYDRUS no converge el dia 38 de la temporada de referencia, al
% empezar el goteo sobre una superficie muy seca; con 50 lo cierra.
Ch.selector_in.B.maxIt  = 50;            % Max. numero de iteraciones por paso de tiempo (MaxIt)
Ch.selector_in.B.TolTh  = 0.0001;        % Tolerancia en contenido de agua (TolTh)
Ch.selector_in.B.TolH   = 0.1;           % Tolerancia en carga de presion [cm] (TolH)

% Condicion de contorno inferior (coherente con SELECTOR.IN de referencia)
Ch.selector_in.B.bottom_BC.mode = 'free_drainage';  % Tipo de BC inferior: 'free_drainage' (FreeD = t en SELECTOR.IN)
Ch.selector_in.B.bottom_BC.head_value_cm = -150000.0; % Valor de carga fija [cm] (reservado si se cambia la BC)

% --- BLOCK C: TIME INFORMATION ------------------------------------------
% Estos valores estan tomados del SELECTOR.IN de referencia (simulacion de 1 dia con paso ~1 h)
Ch.selector_in.C.dt_days      = 0.00694;   % Paso de tiempo inicial [d] (aprox 10 min)
Ch.selector_in.C.dtMin_days   = 0.000001;  % Paso de tiempo minimo [d] (aprox 0.086 s)
Ch.selector_in.C.dtMax_days   = 0.010417;  % Paso de tiempo maximo [d] (15 min)
% 15 min: con riego por goteo el frente de mojado atraviesa la capa superficial
% dentro de la hora, y el paso maximo lo resuelve en varios pasos. Las
% tolerancias de convergencia (TolTh/TolH) controlan el error DENTRO del paso,
% no el de discretizacion entre pasos, asi que apretarlas no compensa un paso
% grande.
Ch.selector_in.C.DMul         = 1.3;       % Factor de aumento del paso de tiempo (DMul)
Ch.selector_in.C.DMul2        = 0.7;       % Factor de reduccion del paso de tiempo (DMul2)
Ch.selector_in.C.ItMin        = 3;         % Numero minimo de iteraciones antes de aumentar dt
Ch.selector_in.C.ItMax        = 7;         % Numero maximo de iteraciones antes de reducir dt
Ch.selector_in.C.MPL          = 24;        % Numero de puntos de impresion de tiempo (MPL)

Ch.selector_in.C.tInit_days   = 0.0;       % Tiempo inicial de la simulacion [d]
Ch.selector_in.C.tMax_days    = 1.0;       % Tiempo final de la simulacion [d]

Ch.selector_in.C.lPrintD      = false;     % Imprimir a intervalos regulares (f) o tiempos especificos (t)
Ch.selector_in.C.nPrintSteps  = 1;         % Numero de pasos de impresion (si lPrintD = f)
Ch.selector_in.C.tPrintInterval = 1.0;     % Intervalo de impresion en dias (si lPrintD = t)
Ch.selector_in.C.TPrint_days  = (1:24) / 24; % Tiempo de impresion (cuando MPL=1) [d]

%% Parametros de Feddes (root water uptake)
% Juego por defecto: la entrada Lettuce del catalogo de la interfaz de HYDRUS
% (h3 de Taylor y Ashcroft, 1972: -400/-600 cm; h1, h2 y h4 de Wesseling, 1991).
% cfg.config lo SUSTITUYE por el del cultivo del caso con cfg.feddes_catalog,
% salvo con la opcion "feddes", "fijo". Un cultivo sin entrada en ninguna de las
% dos tablas (el pimiento, por ejemplo) recibe este mismo juego, declarado como
% reserva. P0 y POpt, el lado HUMEDO, no son propios del cultivo en esas
% fuentes: son los de la patata de Wesseling para todas las entradas de Taylor y
% Ashcroft.
Ch.selector_in.G.Feddes.P0   = -10;     % P0 [cm]: sin anoxia hasta esta presion
Ch.selector_in.G.Feddes.POpt = -25;     % POpt [cm]: presion optima de extraccion
Ch.selector_in.G.Feddes.P2H  = -400;    % P2H [cm]: limite seco para alta demanda
Ch.selector_in.G.Feddes.P2L  = -600;    % P2L [cm]: limite seco para baja demanda
Ch.selector_in.G.Feddes.P3   = -16000;  % P3 [cm]: marchitez permanente
Ch.selector_in.G.Feddes.r2H  = 0.5;     % r2H [cm/d]: tasa de ET alta por encima de este valor
Ch.selector_in.G.Feddes.r2L  = 0.1;     % r2L [cm/d]: tasa de ET baja por debajo de este valor

%% Archivo PROFILE.DAT
% Valores iniciales del perfil (se pueden sobrescribir leyendo salidas de una simulacion anterior)
Ch.profile_dat.theta_init = [];           % Humedad inicial (theta). []=default; scalar o vector Nnodesx1

% Nodos de observacion (profundidades en cm; negativas hacia abajo)
Ch.profile_dat.observation_nodes_cm = -linspace(5,50,10);  % Vector de profundidades de nodos de observacion [cm]

%% Geometria del perfil HYDRUS
Ch.perfil.z_top = 0;        % Profundidad superior [cm]
Ch.perfil.z_bottom = -200;  % Profundidad inferior [cm] (negativo hacia abajo)

% Malla no-uniforme: mas densa cerca de la superficie para resolver frentes
% de humectacion abruptos (lluvia sobre suelo seco).
z_fine   = (0 : -0.2 : -10)';
z_medium = (-10.5 : -0.5 : -30)';
z_coarse = (-31 : -1 : -200)';
Ch.perfil.z_nodes = [z_fine; z_medium; z_coarse];
Ch.perfil.n_nodes = length(Ch.perfil.z_nodes);  % ~261

%% Archivo ROOTDIST.IN
% Modelo de distribucion normalizada (int b(z)dz = 1 sobre zona radicular):
%   "linear"      -> b(z) = (2/Zr)(1 - z/Zr)
%   "uniform"     -> b(z) = 1/Zr
%   "hoffman_vg"  -> b(z) = (3/2Zr)sqrt(1 - z/Zr)
%   "vrugt"       -> b(z) propto exp(-z/z*)
Ch.rootdist_in.model = "hoffman_vg";
Ch.rootdist_in.z_star_frac = 0.25;  % Solo para "vrugt": z* = z_star_frac x Zr

%% Archivo ATMOSPH.IN
% En el proyecto de referencia se conservan los parametros climaticos base.
Ch.atmosph_in.MaxAL        = 1;         % Numero maximo de registros de datos atmosfericos (MaxAL)
Ch.atmosph_in.DailyVar     = true;      % Usar variacion diaria (DailyVar = t)
% hCritS: presion maxima en superficie antes de escorrentia; "usually 0.0"
% (manual 4.17, p. 145).
Ch.atmosph_in.hCritS_cm    = 0;         % hCritS [cm]
% hCritA: presion minima en superficie, del equilibrio entre el agua del suelo y
% el vapor del aire (manual 4.17, Ec. 2.73-2.74, p. 37). Con hCritA_mode =
% "kelvin_season", cfg.config la calcula con hydrus.hcrita_kelvin a partir de la
% humedad y la temperatura medias del forzamiento de la temporada, y la deja en
% hCritA_cm; con "fixed" se usa hCritA_cm tal cual.
Ch.atmosph_in.hCritA_mode  = "kelvin_season";   % "kelvin_season" | "fixed"
Ch.atmosph_in.hCritA_cm    = NaN;       % [cm], valor absoluto; SALIDA con "kelvin_season"

% Parametros de temperatura/atmosfera en la superficie
Ch.atmosph_in.tTop_degC    = 10;        % Temperatura del suelo a nivel superficial [C] (tTop, en el ATMOSPH.IN base)
Ch.atmosph_in.tBot_degC    = 0;         % Temperatura en el limite inferior [C] (tBot)
Ch.atmosph_in.Ampl_degC    = 0.1;       % Amplitud de variacion de temperatura en superficie [C] (Ampl)

% Parametros climaticos medios diarios (utiles cuando se genera ATMOSPH.IN desde ETc FAO)
Ch.atmosph_in.TMax_degC    = 30;        % Temperatura diaria maxima [C] (placeholder, se sobrescribira desde datos climaticos)
Ch.atmosph_in.TMin_degC    = 15;        % Temperatura diaria minima [C]
Ch.atmosph_in.RHMean_pct   = 70;        % Humedad relativa media diaria [%]

% Flujos superficiales (valores por defecto; normalmente se rellenan desde FAO-56 o METEO)
Ch.atmosph_in.irrigacion_mm   = 0;      % Lamina efectiva de riego [mm/d] (se reparte segun esquema horario o diario)
Ch.atmosph_in.rain_mm         = 0;      % Precipitacion efectiva [mm/d]
Ch.atmosph_in.evaporation_mm  = 0;      % Evaporacion potencial (K_r*K_e*ET0) [mm/d]
Ch.atmosph_in.transpiration_mm = 0;     % Transpiracion potencial (K_s*K_cb*ET0) [mm/d]

% --- BLOCK F: SOLUTE TRANSPORT INFORMATION -------------------------------
Ch.selector_in.F.NS = 0;

end
