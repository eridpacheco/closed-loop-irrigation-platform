function Cf = config_fao(Cf, Ch)
%CONFIG_FAO  Parameters of the FAO-56 plant model.
%
%   Cf = cfg.config_fao(Cf, Ch)
%
%   Fills Cf with the parameters of the hourly dual crop-coefficient FAO-56
%   balance, the plant model that predicts the controlled variable R_pred.
%
%   By default Cf.soil copies the van Genuchten parameters given to the
%   reference plant (sync_from_hydrus = true), so both share one soil. Setting
%   it to false and editing the fields lets the plant model run on a soil of
%   its own without touching HYDRUS, which is how model mismatch is staged.
%
%   Other settings: tau_mode and tau, the Raes drainage characteristic, which
%   cfg.config derives by default from the saturated hydraulic conductivity of
%   Cf.soil (fao.drainage_tau, AquaCrop 7.1 Eq. 3.7b); Ze_m, the depth of the surface
%   evaporative layer (FAO-56, p. 144); fc_method, h_fc_cm and q_fc_cm_d, the
%   field capacity criterion, either van Genuchten evaluated at h_fc_cm or the
%   flux-based definition of Twarakavi et al. (2009) at a drainage flux
%   q_fc_cm_d, solved exactly (Eq. 5) or by the regression of Twarakavi et al. (Eq. 7);
%   p_mode, whether the depletion fraction p is held constant over the day or
%   recomputed each hour; delta_Zr_mode, the reference water content used for
%   the reserve gained by root growth; fw_irrig, the fraction of soil wetted by
%   irrigation (FAO-56, Table 20); and rew_method, how the readily evaporable
%   water of the surface layer is obtained: "aquacrop" (default, AquaCrop 7.1
%   Eq. 3.9b) or "table" (the blend of the boxes of FAO-56 Table 19).
%
%   See also fao.Water_Reserve_FAO56, fao.evap_layer_params, cfg.config_soil,
%   hydrus.calc_field_capacity_twarakavi.

%% Suelo FAO-56
% Por defecto copia el VG HYDRUS; si se cambia a false, editar estos campos
% para que FAO use un suelo propio sin modificar HYDRUS.
hydrus_soil = Ch.selector_in.B.soil;
Cf.soil.sync_from_hydrus = true;
Cf.soil.theta_r = hydrus_soil.theta_r;
Cf.soil.theta_s = hydrus_soil.theta_s;
Cf.soil.alpha   = hydrus_soil.alpha;
Cf.soil.n       = hydrus_soil.n;
Cf.soil.K_sat   = hydrus_soil.K_sat;
Cf.soil.l       = hydrus_soil.l;

%% Balance hidrico FAO-56
% Dinamica de drenaje Raes (Raes et al., 1982 / AquaCrop)
% tau es la caracteristica de drenaje: la fraccion del agua drenable (entre
% saturacion y capacidad de campo) que pierde en un dia una capa saturada. Es
% propia del SUELO. Con tau_mode = "ksat" cfg.config la calcula con
% fao.drainage_tau (AquaCrop 7.1, Ec. 3.7b) a partir del Ksat de Cf.soil, el
% suelo que ve el modelo, que por defecto es el de HYDRUS. Con tau_mode =
% "manual" se usa Cf.tau tal cual, que es como se fija un valor calibrado para
% un suelo concreto. cfg.config deja en Cf.tau_fuente de donde sale el valor
% usado.
Cf.tau_mode = "ksat";   % "ksat" | "manual"
Cf.tau = 0.6;           % [dia^-1] Valor con tau_mode = "manual"

% Profundidad de la capa evaporante (FAO-56, pag. 144)
Cf.Ze_m = 0.10;  % [m] Espesor de la capa evaporante superficial (Ze)

% Metodo de calculo de la capacidad de campo (theta_FC):
%   "vg"            -> van Genuchten evaluado en h_fc_cm
%   "twarakavi"     -> Twarakavi et al. (2009), Ec. 5: theta donde la
%                      conductividad VGM iguala q_fc (gradiente unitario);
%                      solo suelos uniformes
%   "twarakavi_eq7" -> la regresion empirica de Twarakavi et al. (2009, Ec. 7), para
%                      q_fc = 0.01 cm/dia; sin raiz ni l, pensada para VGM
%                      estimados desde la textura (error < 0.04 segun autores)
% Por defecto, Ec. 5: sin parametro libre, sale de los mismos VGM y Ksat que
% resuelve HYDRUS.
Cf.fc_method = "twarakavi";
% [cm] Cabeza matricial de FC. ENTRADA solo con fc_method = "vg", que exige
% fijarla (NaN la rechaza a proposito: no hay valor por defecto defendible
% para todo suelo). Con Twarakavi, cfg.config la sobrescribe con la cabeza que
% corresponde a theta_FC (SALIDA).
Cf.h_fc_cm   = NaN;
% Flujo de drenaje despreciable que define FC por flujo. 0.01 cm/dia es el
% valor que Twarakavi et al. (2009, Sec. 4.3-5) hallan adecuado para un
% rango de suelos, y el unico para el que vale la Ec. 7.
Cf.q_fc_cm_d = 0.01; % [cm/dia]

% Modo de variacion intra-diaria del coeficiente de agotamiento p (FAO-56 Ec.86):
%   "daily"  -> p constante durante el dia, calculado con ETc diaria
%   "hourly" -> p varia hora a hora, proyectando ETc horaria a equivalente diario
Cf.p_mode = "hourly";

% Humedad de referencia para deltaR por crecimiento radicular:
%   "fc"      -> theta_FC
%   "manual"  -> Cf.theta_delta_Zr
%   "current" -> theta media actual derivada de R_k
Cf.delta_Zr_mode = "current";

% Fraccion de suelo humedecido por riego (FAO-56 Cuadro 20, p. 149):
%   Goteo:     0.3 a 0.4
%   Aspersion: 1.0 (cubre toda la superficie)
Cf.fw_irrig = 0.30;  % [-]

% Agua facilmente evaporable (REW) de la capa superficial:
%   "aquacrop" -> AquaCrop 7.1, Cap. 3, Ec. 3.9b (pp. 3-85 y 3-86):
%                 REW = 1000 (theta_FC - 0.5 theta_WP) Ze_surf, Ze_surf = 0.04 m.
%                 Continua en theta_FC y con los mismos contenidos de agua que TEW
%   "table"    -> mezcla de las cajas del Cuadro 19 de FAO-56 que contienen
%                 (theta_FC, theta_WP): escalonada en theta_FC; el suelo del caso
%                 queda a 0.0006 de un escalon
Cf.rew_method = "aquacrop";

end
