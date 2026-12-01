%% T6 - Con disparo "apertura", sin credito y con el oraculo, forecast_rh decide como pulse
%
%  La comprobacion de fontaneria del controlador. Con disparo = "apertura",
%  credito_lluvia = "ninguno" y la serie observada servida como prevision, la
%  ley se reduce a la de pulse: dispara si R < R_inf y riega f_rep (TAW - R).
%  Si la ventana, la consigna prevista o el reparto horario tuvieran un error,
%  aqui se veria. Se exige, bit a bit y en cada dia de la temporada canonica,
%  para una rejilla de estados que incluye la propia consigna y sus vecinos:
%
%    1. La consigna del controlador es la que da el oraculo: R_inf = (1 - p_k)
%       TAW_k, con la p diaria del dia k que la planta calcula con su ETc
%       potencial (day.p_k) y el TAW del dia (day.TAW_mm).
%    2. Con ESA consigna, disparo, dosis y riego horario son los de pulse:
%       sigma = (R < R_inf), y el riego que devuelve es el de
%       control.controller_pulse alimentado con R_inf, repartido por
%       control.distribute_drip.
%    3. El despachador devuelve lo mismo para los dos, y plan vacio para pulse.
%
%  Con f_rep = 0,3 y 1. Sin HYDRUS: la igualdad de cada decision no depende
%  del resto del bucle.
%
%  No exige que R_inf sea la consigna de pulse, day.R_RAW_mm: pulse construye
%  su consigna con la p del dia ANTERIOR (sim.prepare_daily_forcing; p_base el
%  dia 1), porque al decidir no conoce la ET del dia, y el oraculo sirve la
%  del dia que se decide.
%  La prueba imprime en cuantos dias difieren las dos consignas. El state se pasa de un dia al siguiente, como
%  en main.m, para que day.R_RAW_mm sea la consigna que pulse usaria; la
%  rejilla de estados no lo necesita.
%
%  Ejecutar desde la raiz:  run('test_controller_rh/t6_apertura_es_pulse')

root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
global fid_log %#ok<GVMIS>
log_tmp = [tempname '.log'];
fid_log = fopen(log_tmp, 'w');

opts = {"forcing_mode", "climate", "feedback_mode", "open_loop"};
[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "forecast_rh", opts{:});
Cs.controlador.fuente_prevision = "oraculo";
Cs.controlador.disparo          = "apertura";
Cs.controlador.credito_lluvia   = "ninguno";
[Cp, ~, ~] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "pulse", opts{:});

[cl, n_days]      = sim.load_and_prepare_climate(Cs, Cf);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
state0            = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);

n = 0;  n_riego = 0;  n_disparo = 0;  dif_consigna = 0;  max_dif = 0;
for f_rep = [0.3 1]
    Cs.controlador.reposicion_factor = f_rep;
    Cp.controlador.reposicion_factor = f_rep;
    state = state0;
    for k = 1:n_days
        state.Zr_prev_m = crop_curves.Zr_day_cm(k) / 100;
        [d, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
        consigna = (1 - d.p_k) * d.TAW_mm;
        if f_rep == 1
            dif_consigna = dif_consigna + (consigna ~= d.R_RAW_mm);
            max_dif = max(max_dif, abs(consigna - d.R_RAW_mm));
        end
        estados = [linspace(0, 1.1, 23) * d.TAW_mm, consigna, consigna*(1 - eps), consigna*(1 + eps)];
        for R = estados
            p = control.controller_forecast_rh(R, d.ctx, Cs, Cf);
            assert(isequal(p.R_inf(1), consigna), ...
                't6(1): dia %d: consigna %.17g frente a (1 - p_k) TAW_k = %.17g.', k, p.R_inf(1), consigna);

            assert(isequal(p.sigma(1), double(R < consigna)), ...
                't6(2): dia %d, R = %.17g: disparo %g frente a %d.', k, R, p.sigma(1), R < consigna);
            ref = control.distribute_drip(control.controller_pulse(R, p.R_inf(1), d.R_fc_mm, Cp), Cp);
            assert(isequal(p.riego, ref), ...
                't6(2): dia %d, R = %.17g, f = %.1f: %.17g mm frente a %.17g de pulse con la misma consigna.', ...
                k, R, f_rep, p.riego.total_mm, ref.total_mm);

            [irr_rh, plan_rh] = control.compute_daily_irrigation_mm(Cs, R, d.R_RAW_mm, d.R_fc_mm, k, d.ctx, Cf);
            [irr_p,  plan_p]  = control.compute_daily_irrigation_mm(Cp, R, p.R_inf(1), d.R_fc_mm, k);
            assert(isequal(irr_rh, irr_p) && isempty(plan_p) && ~isempty(plan_rh), ...
                't6(3): dia %d, R = %.17g: el despachador no da lo mismo.', k, R);
            n = n + 1;
            n_riego = n_riego + (ref.total_mm > 0);
            n_disparo = n_disparo + p.sigma(1);
        end
    end
end

fclose(fid_log);  fid_log = 1;
delete(log_tmp);
fprintf(['T6 PASS: %d decisiones de forecast_rh (apertura, sin credito, oraculo) identicas bit a bit ' ...
         'a pulse con la misma consigna (%d disparos, %d con riego). La consigna del oraculo, la del ' ...
         'dia, difiere de la de pulse, la del dia anterior, en %d de %d dias (hasta %.3f mm).\n'], ...
        n, n_disparo, n_riego, dif_consigna, n_days, max_dif);
