function [Cs, Ch] = config_soil(Cs, Ch)
%CONFIG_SOIL  Soil hydraulic parameters for the reference plant and FAO-56.
%
%   [Cs, Ch] = cfg.config_soil(Cs, Ch)
%
%   Sets Cs.soil.type and writes the van Genuchten-Mualem parameters into
%   Ch.selector_in.B.soil, which is what HYDRUS-1D receives. Two sources:
%   "custom" keeps the values written in this file, and any texture name loads
%   them from the HYDRUS-1D catalogue through cfg.soil_catalog (Carsel and
%   Parrish, 1988). Also sets bulk density and longitudinal dispersivity in
%   Ch.selector_in.F.
%
%   The profile geometry and the mesh live in cfg.config_hydrus, and the
%   FAO-56 side copies these parameters in cfg.config_fao.
%
%   See also cfg.soil_catalog, cfg.config_hydrus, cfg.config_fao.

%% Tipo de suelo (van Genuchten-Mualem)
% Opciones:
%   "custom"           -> usa los parametros manuales definidos abajo
%   nombre de textura  -> carga del catalogo HYDRUS-1D (Carsel & Parrish, 1988):
%     "sand", "loamy_sand", "sandy_loam", "loam", "silt", "silt_loam",
%     "sandy_clay_loam", "clay_loam", "silty_clay_loam", "sandy_clay",
%     "silty_clay", "clay"
% La textura del caso de estudio es una eleccion del escenario de demostracion,
% no la de un suelo medido; sus parametros si tienen fuente (el catalogo).
Cs.soil.type = "sandy_clay_loam";

% Parametros HYDRUS manuales (se usan solo cuando Cs.soil.type == "custom")
% thr, ths, Alfa, n, Ks, l
soil.theta_r = 0.10;          % Contenido de agua residual thr [-]
soil.theta_s = 0.39;          % Contenido de agua a saturacion ths [-]
soil.alpha   = 0.059;         % Parametro alfa de van Genuchten [1/cm]
soil.n       = 1.48;          % Parametro n de van Genuchten [-]
soil.K_sat   = 31.44;         % Conductividad hidraulica saturada Ks [cm/dia]
soil.l       = 0.5;           % Parametro l de Mualem (tipicamente 0.5)

% Sobreescribir con catalogo si se eligio un tipo de suelo
if Cs.soil.type ~= "custom"
    cat = cfg.soil_catalog(Cs.soil.type);
    soil.theta_r = cat.theta_r;
    soil.theta_s = cat.theta_s;
    soil.alpha   = cat.alpha;
    soil.n       = cat.n;
    soil.K_sat   = cat.K_sat;
    soil.l       = cat.l;
end
Ch.selector_in.B.soil = soil;

%% Otros parametros fisicos
Ch.selector_in.F.BulkD   = 1.5;    % Densidad aparente [g/cm3]
Ch.selector_in.F.DisperL = 0;      % Dispersividad longitudinal [cm]

end
