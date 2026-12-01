%% T4 - Sin fuga temporal en la ventana del controlador
%
%  La prueba positiva que un grep no sustituye. Con la prevision TIGGE, el plan
%  de forecast_rh tiene que depender de la PREVISION y no del clima observado de
%  los dias que todavia no han ocurrido:
%
%    1. Se perturban las curvas de cultivo AJUSTADAS CON EL CLIMA OBSERVADO
%       (crop_curves.Kcb_day, Kcmax_day, fc_vec) de toda la temporada: el plan
%       sale IDENTICO.
%    2. Se perturba el clima horario OBSERVADO de los dias de la ventana
%       posteriores a hoy (lluvia y ET0): el plan sale IDENTICO.
%    3. Se perturba la PREVISION de la emision de hoy: el plan CAMBIA. Si no
%       cambiara, 1 y 2 no demostrarian nada.
%
%  Clima real, sin simular: segundos. El estado se elige para que el
%  controlador dispare y el credito se calcule.
%
%  Ejecutar desde la raiz:  run('test_controller_rh/t4_sin_fuga')

root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
global fid_log %#ok<GVMIS>
log_tmp = [tempname '.log'];
fid_log = fopen(log_tmp, 'w');

[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "forecast_rh", ...
                          "forcing_mode", "climate", "feedback_mode", "open_loop");
[cl, n_days]      = sim.load_and_prepare_climate(Cs, Cf);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
state             = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);

k = 20;
state.Zr_prev_m = crop_curves.Zr_day_cm(k) / 100;
campos = {'mm', 'R_fin', 'R_inf', 'R0', 'D_p', 'dL', 'S', 'sigma'};

[d0, ~] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
R = 0.55 * d0.TAW_mm;
P0 = control.controller_forecast_rh(R, d0.ctx, Cs, Cf);
assert(P0.sigma(1) == 1, 't4: el estado elegido no dispara; la prueba no ejercita la dosis.');
iguales = @(P) all(cellfun(@(c) isequal(P0.(c), P.(c)), campos));

% --- 1. curvas ajustadas con el clima observado ------------------------------
cc = crop_curves;
cc.Kcb_day   = cc.Kcb_day   * 1.20;
cc.Kcmax_day = cc.Kcmax_day * 1.10;
cc.fc_vec    = min(1, cc.fc_vec * 1.30);
[d1, ~] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, cc, state);
P1 = control.controller_forecast_rh(R, d1.ctx, Cs, Cf);
assert(iguales(P1), ['t4(1): FUGA TEMPORAL: el plan cambia al perturbar Kcb/Kcmax/fc ' ...
    'ajustados con el clima OBSERVADO.']);
fprintf('(1) curvas del clima observado perturbadas: plan IDENTICO\n');

% --- 2. clima observado de los dias futuros de la ventana --------------------
cl2 = cl;
futuro = (k*24 + 2) : ((k + d0.ctx.forecast.H - 1)*24 + 1);
cl2.hourly.ET0_mm(futuro)  = cl2.hourly.ET0_mm(futuro) * 1.5;
cl2.hourly.Prec_mm(futuro) = cl2.hourly.Prec_mm(futuro) + 2;
[d2, ~] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl2, crop_curves, state);
P2 = control.controller_forecast_rh(R, d2.ctx, Cs, Cf);
assert(iguales(P2), ['t4(2): FUGA TEMPORAL: el plan cambia al perturbar el clima ' ...
    'OBSERVADO de dias que aun no han ocurrido.']);
fprintf('(2) clima observado de los dias %d-%d perturbado: plan IDENTICO\n', ...
        k + 1, k + d0.ctx.forecast.H - 1);

% --- 3. la prevision de hoy -----------------------------------------------------
cl3 = cl;
cl3.forecast.ET0_mm(k, :) = cl3.forecast.ET0_mm(k, :) * 1.5;
cl3.forecast.P_mm(k, 2)   = cl3.forecast.P_mm(k, 2) + 30;
[d3, ~] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl3, crop_curves, state);
P3 = control.controller_forecast_rh(R, d3.ctx, Cs, Cf);
assert(~isequal(P0.R_fin, P3.R_fin) && ~isequal(P0.R_inf, P3.R_inf), ...
    't4(3): el plan no cambia al perturbar la prevision: 1 y 2 no demuestran nada.');
fprintf('(3) prevision de hoy perturbada: plan CAMBIA (riego de hoy %.3f -> %.3f mm, credito %.3f -> %.3f)\n', ...
        P0.mm(1), P3.mm(1), P0.dL(1), P3.dL(1));

fclose(fid_log);  fid_log = 1;
delete(log_tmp);
fprintf('\nT4 PASS: el plan depende de la prevision y no del clima observado futuro.\n');
