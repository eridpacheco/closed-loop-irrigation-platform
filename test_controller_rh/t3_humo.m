%% T3 - Humo del controlador con prevision en el bucle diario
%
%  Solo comprueba QUE CORRE y que el plan sale con la forma prometida.
%  test_mode a proposito: el clima sintetico no invalida una comprobacion de
%  fontaneria, y NINGUNA CIFRA DE AQUI ES REPORTABLE. La prevision si es real
%  (archivo TIGGE), porque lo que se prueba es que la ventana llega.
%
%  Lo que verifica, con los dos disparos y los dos creditos:
%    1. cfg.config acepta "forecast_rh"; cl.forecast y day.ctx se montan.
%    2. El plan tiene H dias, H = min(horizonte_dias, dias que quedan), y todos
%       sus campos con esa longitud.
%    3. Lo aplicado es el dia 1 del plan, con el mismo reparto horario.
%    4. El plan llega a results.plan; lo que sobra de la ventana acortada queda
%       en NaN.
%    5. Con "pulse", init_results no crea results.plan y el despachador no
%       devuelve plan.
%  El estado avanza con el cierre proyectado del plan, sin HYDRUS.
%
%  Ejecutar desde la raiz:  run('test_controller_rh/t3_humo')

root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
global fid_log %#ok<GVMIS>
log_tmp = [tempname '.log'];
fid_log = fopen(log_tmp, 'w');

[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "forecast_rh", ...
                          "forcing_mode", "climate", "feedback_mode", "open_loop", ...
                          "test_mode", true, "test_days", 5);
assert(control.usa_prevision(Cs), 't3(1): usa_prevision no reconoce forecast_rh.');
[cl, n_days] = sim.load_and_prepare_climate(Cs, Cf);
assert(isfield(cl, 'forecast'), 't3(1): cl.forecast no se cargo.');
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
Hmax = Cs.controlador.horizonte_dias;

casos = ["cierre", "modelo"; "cierre", "ninguno"; "apertura", "modelo"; "apertura", "ninguno"];
campos = {'mm', 'R_fin', 'R_inf', 'R0', 'D_p', 'dL', 'S', 'sigma', 'dL_neg'};
fprintf('\n%-9s %-8s %4s %3s %8s %8s %8s %8s %6s\n', ...
        'disparo', 'credito', 'dia', 'H', 'R', 'R_inf', 'riego', 'dL', 'n_eval');
for ic = 1:size(casos, 1)
    Cs.controlador.disparo        = casos(ic, 1);
    Cs.controlador.credito_lluvia = casos(ic, 2);
    results = sim.init_results(Cs, Ch, cl, n_days, "humo", crop_curves);
    assert(isfield(results, 'plan') && isequal(size(results.plan.mm), [n_days Hmax]), ...
        't3(4): results.plan no se prealoco con %d x %d.', n_days, Hmax);
    state = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);

    for k = 1:n_days
        [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
        assert(isfield(day, 'ctx'), 't3(1): day.ctx no se monto el dia %d.', k);
        R = state.W_Res_prev;
        [day, results] = sim.run_controller(k, Cs, Cf, day, state, results);

        P = day.plan;
        H = numel(P.mm);
        assert(H == min(Hmax, n_days - k + 1), 't3(2): dia %d, ventana de %d dias.', k, H);
        for c = campos
            assert(numel(P.(c{1})) == H, 't3(2): plan.%s mal formado.', c{1});
        end
        assert(isequal(day.riego_hourly, P.riego.hourly) && day.Ie_mm == P.mm(1), ...
            't3(3): dia %d: lo aplicado no es el dia 1 del plan.', k);
        assert(results.plan.H(k) == H && isequal(results.plan.mm(k, 1:H), P.mm) && ...
               isequal(results.plan.dL(k, 1:H), P.dL), ...
            't3(4): dia %d: el plan no se archivo en results.', k);
        assert(all(isnan(results.plan.mm(k, H+1:end))), ...
            't3(4): dia %d: la parte sobrante de la ventana no es NaN.', k);
        assert(results.plan.n_eval(k) >= 2*H, 't3(4): n_eval = %d con H = %d.', P.n_eval, H);

        fprintf('%-9s %-8s %4d %3d %8.2f %8.2f %8.2f %8.3f %6d\n', casos(ic, 1), casos(ic, 2), ...
                k, H, R, P.R_inf(1), P.mm(1), P.dL(1), P.n_eval);

        % Fontaneria, no fisica: el estado avanza con el cierre proyectado.
        state.W_Res_prev = P.R_fin(1);
    end
end

% 5. pulse no trae plan
[Cp, Chp, Cfp] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "pulse", ...
                            "forcing_mode", "climate", "test_mode", true, "test_days", 5);
[clp, ndp] = sim.load_and_prepare_climate(Cp, Cfp);
assert(~isfield(clp, 'forecast'), 't3(5): pulse no deberia cargar previsiones.');
[ccp, Cfp] = sim.compute_crop_curves(Cp, Cfp, Chp, clp, ndp);
rp = sim.init_results(Cp, Chp, clp, ndp, "humo", ccp);
assert(~isfield(rp, 'plan'), 't3(5): pulse no deberia tener results.plan.');
[irr, plan] = control.compute_daily_irrigation_mm(Cp, 10, 20, 30, 1);
assert(isempty(plan) && irr.total_mm > 0, 't3(5): el despachador de pulse cambio.');

fclose(fid_log);  fid_log = 1;
delete(log_tmp);
fprintf('\nT3 PASS: el controlador corre en el bucle, archiva el plan y aplica el dia 1.\n');
fprintf('Ninguna cifra de esta prueba es reportable (test_mode).\n');
