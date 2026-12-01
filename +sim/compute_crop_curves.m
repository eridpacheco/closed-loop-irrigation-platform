function [crop_curves, Cf] = compute_crop_curves(Cs, Cf, Ch, cl, n_days)
%COMPUTE_CROP_CURVES  Crop curves over the cycle and the derived soil parameters.
%
%   [crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days)
%
%   Computes, once per run, everything about the crop and the soil that does
%   not depend on the daily state.
%
%   Cf is returned unchanged. REW_mm and TEW_mm are set once, by cfg.config,
%   and are not recomputed here, so a value set between the two calls
%   survives.
%
%   Fields of crop_curves:
%     Kcb_day, Kcmax_day, h_day   daily basal crop coefficient, maximum crop
%                                 coefficient and crop height
%     Zr_day_cm                   daily rooting depth [cm]
%     fc_vec                      fraction of soil covered by the canopy
%     metaK                       metadata of the Kcb curve
%     Eev                         full output of fao.evap_layer_params
%     theta_P2H, theta_P2L        the Feddes P2 heads expressed as water
%                                 contents, through the van Genuchten curve
%
%   p_real_hourly is NOT here. It is produced day by day inside the loop and
%   assembled from the state by sim.finalize, which is why figures rebuilt from
%   an archived crop_curves alone fail without it.
%
%   See also fao.kcb_curve, fao.root_depth, fao.evap_layer_params,
%   fao.calc_fc, sim.finalize.

global fid_log
logf = @(varargin) fprintf(fid_log, varargin{:});

%% θ_FC y θ_WP — REW/TEW
logf('\n[3] Calculando parámetros hidráulicos...\n');
logf('   θ_FC = %.3f | θ_WP = %.3f\n', Cf.theta_fc, Cf.theta_wp);

% Solo para crop_curves.Eev (rangos del Cuadro 19 y metodo); REW y TEW son los
% de cfg.config y no se tocan aqui.
Eev = fao.evap_layer_params(Cf.theta_fc, Cf.theta_wp, Cf.Ze_m, Cf.rew_method);

logf('   REW = %.2f mm (%s) | TEW = %.2f mm\n', Cf.REW_mm, Cf.rew_method, Cf.TEW_mm);

%% Zr(t) [cm] diario
logf('\n[4] Calculando profundidad de raíces...\n');
[~, Zr_day_cm] = fao.root_depth(Cf, cl.daily.Time, "day");
logf('   Zr inicial = %.1f cm\n', Zr_day_cm(1));
logf('   Zr máximo  = %.1f cm\n', max(Zr_day_cm));

%% Kcb(t) y Kcmax
logf('\n[5] Calculando coeficientes de cultivo...\n');
[~, Kcb_tab_day, Kcb_day, Kcmax_day, h_day, metaK] = fao.kcb_curve(Cf, cl, Cs.sim.timebase);
logf('   Kcb_tab (medio) = %.2f\n', mean(Kcb_tab_day(1:min(n_days,end)), 'omitnan'));
logf('   Kcb_adj (medio) = %.2f\n', mean(Kcb_day(1:min(n_days,end)), 'omitnan'));
logf('   Kcmax   (medio) = %.2f\n', mean(Kcmax_day(1:min(n_days,end)), 'omitnan'));

[fc_vec, ~] = fao.calc_fc(Kcb_day, Kcmax_day, h_day, 'dry');

%% Umbrales de Feddes en contenido volumétrico
theta_P2H = fao.vg_theta_at(abs(Ch.selector_in.G.Feddes.P2H), 'cm', Ch.selector_in.B.soil);
theta_P2L = fao.vg_theta_at(abs(Ch.selector_in.G.Feddes.P2L), 'cm', Ch.selector_in.B.soil);

%% Empaquetar struct de salida
crop_curves = struct();
crop_curves.Kcb_day   = Kcb_day;
crop_curves.Kcmax_day = Kcmax_day;
crop_curves.h_day     = h_day;
crop_curves.Zr_day_cm = Zr_day_cm;
crop_curves.fc_vec    = fc_vec;
crop_curves.metaK     = metaK;
crop_curves.Eev       = Eev;
crop_curves.theta_P2H = theta_P2H;
crop_curves.theta_P2L = theta_P2L;

end
