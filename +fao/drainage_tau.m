function tau = drainage_tau(K_sat_cm_d)
%DRAINAGE_TAU  Raes drainage characteristic tau from the saturated hydraulic conductivity.
%
%   tau = fao.drainage_tau(K_sat_cm_d)
%
%   AquaCrop 7.1 reference manual, Chapter 3, Eq. 3.7b (p. 3-56):
%
%       0 <= tau = 0.0866 Ksat^0.35 <= 1,    Ksat in mm/day
%
%   tau is the dimensionless drainage characteristic: the fraction of the
%   drainable water, between saturation and field capacity, that a saturated
%   soil layer loses in one day of free drainage. It is a property of the soil,
%   so cfg.config derives it from the soil the plant model sees (Cf.soil) unless
%   Cf.tau_mode is "manual".
%
%   Input:
%     K_sat_cm_d  saturated hydraulic conductivity [cm/day], the unit of the
%                 van Genuchten parameters in cfg.soil_catalog
%
%   Output:
%     tau         drainage characteristic [-], per day, in [0, 1]
%
%   See also cfg.config_fao, fao.Water_Reserve_FAO56.

assert(isnumeric(K_sat_cm_d) && all(isfinite(K_sat_cm_d(:))) && all(K_sat_cm_d(:) >= 0), ...
    'sim_riego:drainage_tau', 'Ksat debe ser finito y no negativo.');
tau = min(max(0.0866 * (10 * K_sat_cm_d).^0.35, 0), 1);
end
