%% T2 - Propiedades de la ley de control.controller_forecast_rh, sin HYDRUS
%
%  Comprueba sobre la temporada canonica (lechuga, Sevilla, 01-04-2022), con el
%  clima observado servido como prevision (oraculo) y una rejilla de estados,
%  lo que la cabecera del controlador afirma de su ley:
%
%    1. Nunca riega mas que la dosis de pulse: mm <= max(D_p, 0).
%    2. Si dispara, no riega menos que el suelo: mm >= min(D_p, R_inf - R0),
%       salvo la hora parcial que control.distribute_drip descarta (< 1e-4 mm).
%    3. Con credito_lluvia = "ninguno", mm es exactamente el reparto de
%       sigma * max(D_p, 0), y el credito vale cero.
%    4. El credito no es negativo (se recorta y se marca) y no pasa de D_p mas
%       lo que la raiz gana en la ventana: con delta_Zr_mode = "current" el
%       crecimiento radicular suma reserva en proporcion a R, y esa agua puede
%       drenar tambien.
%    5. Ventana sin lluvia: el credito es CERO exacto. Con f_rep <= 1 el riego no
%       lleva la reserva por encima de capacidad de campo, y Raes no drena por
%       debajo.
%    6. Lluvia grande prevista para manana, reposicion completa: dispara, el
%       credito es positivo y la dosis queda por debajo de la de pulse.
%    7. Ajustes invalidos y ventana vacia dan error.
%  Y deja impreso, como diagnostico: cuantas veces dispara, cuantas actua el
%  credito, cuantas se recorta un credito negativo, cuantas manda el suelo y
%  cuanto queda entonces el cierre proyectado bajo la consigna (el suelo es de
%  primer orden), y el mayor descenso del credito al subir el factor.
%
%  Ejecutar desde la raiz:  run('test_controller_rh/t2_ley')

root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
global fid_log %#ok<GVMIS>
log_tmp = [tempname '.log'];
fid_log = fopen(log_tmp, 'w');

[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "forecast_rh", ...
                          "forcing_mode", "climate", "feedback_mode", "open_loop");
Cs.controlador.fuente_prevision = "oraculo";
[cl, n_days]      = sim.load_and_prepare_climate(Cs, Cf);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
state             = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);

fracciones = linspace(0.05, 1.1, 12);
tol_parcial = 1e-4;
n = 0;  n_sigma = 0;  n_credito = 0;  n_neg = 0;  n_suelo = 0;  max_bajo = 0;
bajo = zeros(0, 3);   % dia, R/TAW y cierre bajo la consigna [mm] de cada decision en que manda el suelo

for k = 1:n_days
    % Raiz coherente con el dia: el estado se congela, la raiz no.
    state.Zr_prev_m = crop_curves.Zr_day_cm(k) / 100;
    [d, ~] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
    ctx = d.ctx;
    TAW = d.TAW_mm;
    zr  = [ctx.estado.Zr_prev_m; ctx.feno.Zr_m_h(:, end)];
    crecimiento = sum(max(0, diff(zr)) ./ zr(1:end-1));

    ctx_seco = ctx;
    ctx_seco.forecast.P_mm(:) = 0;

    for R = fracciones * TAW
        for credito = ["modelo", "ninguno"]
            Cs.controlador.credito_lluvia = credito;
            p  = control.controller_forecast_rh(R, ctx, Cs, Cf);
            Dp = p.D_p(1);
            u  = p.mm(1);

            % 1
            assert(u <= max(Dp, 0) + 1e-9, ...
                't2(1): dia %d, R = %.3f: riega %.6f mm, mas que pulse (%.6f).', k, R, u, Dp);
            % 2
            if p.sigma(1)
                assert(u >= min(Dp, p.R_inf(1) - p.R0(1)) - tol_parcial - 1e-9, ...
                    't2(2): dia %d, R = %.3f: riega %.6f mm, menos que el suelo %.6f.', ...
                    k, R, u, min(Dp, p.R_inf(1) - p.R0(1)));
            end
            if credito == "ninguno"
                % 3
                esperado = control.distribute_drip(p.sigma(1) * max(Dp, 0), Cs);
                assert(isequal(p.riego, esperado) && u == esperado.total_mm, ...
                    't2(3): dia %d, R = %.3f: sin credito no es sigma*D_p.', k, R);
                assert(all(p.dL == 0), 't2(3): sin credito el credito tiene que ser cero.');
            else
                % 4
                assert(all(p.dL >= 0), 't2(4): dia %d: credito negativo sin recortar.', k);
                assert(p.dL(1) <= max(Dp, 0) * (1 + crecimiento) + 1e-9, ...
                    't2(4): dia %d, R = %.3f: credito %.6f mayor que D_p %.6f (+%.3g).', ...
                    k, R, p.dL(1), Dp, crecimiento);
                if p.sigma(1) && Dp > 0
                    n_credito = n_credito + (p.dL(1) > 0);
                    n_neg     = n_neg + p.dL_neg(1);
                    if p.S(1) > Dp - p.dL(1)
                        n_suelo  = n_suelo + 1;
                        max_bajo = max(max_bajo, p.R_inf(1) - p.R_fin(1));
                        bajo(end+1, :) = [k, R / TAW, p.R_inf(1) - p.R_fin(1)]; %#ok<SAGROW>
                    end
                end
                % 5
                if R <= TAW
                    q = control.controller_forecast_rh(R, ctx_seco, Cs, Cf);
                    assert(all(q.dL == 0) && all(q.dL_neg == 0), ...
                        't2(5): dia %d, R = %.3f: credito %s en una ventana sin lluvia.', ...
                        k, R, mat2str(q.dL, 4));
                end
            end
            n = n + 1;
            n_sigma = n_sigma + p.sigma(1);
        end
    end
end

% 6. lluvia grande prevista para manana
k = 30;
state.Zr_prev_m = crop_curves.Zr_day_cm(k) / 100;
[d, ~] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
ctx = d.ctx;
ctx.forecast.P_mm(:) = 0;
ctx.forecast.P_mm(2) = 40;
Cs.controlador.credito_lluvia = "modelo";
Cs.controlador.reposicion_factor = 1;
R = 0.5 * d.TAW_mm;
p = control.controller_forecast_rh(R, ctx, Cs, Cf);
fprintf('(6) 40 mm manana, R = %.2f, TAW = %.2f: D_p = %.2f, credito = %.2f, suelo = %.2f, riega %.2f\n', ...
        R, d.TAW_mm, p.D_p(1), p.dL(1), p.S(1), p.mm(1));
assert(p.sigma(1) == 1, 't2(6): no disparo con la reserva a la mitad.');
assert(p.dL(1) > 0, 't2(6): 40 mm manana sobre una reposicion completa no dan credito.');
assert(p.mm(1) < p.D_p(1), 't2(6): el credito no recorto la dosis.');

% Diagnostico: el credito al subir el factor (no es una prueba: el riego puede
% subir la evaporacion y bajar algo el credito).
fs = 0.1:0.1:1;
dLs = zeros(size(fs));
for i = 1:numel(fs)
    Cs.controlador.reposicion_factor = fs(i);
    q = control.controller_forecast_rh(R, ctx, Cs, Cf);
    dLs(i) = q.dL(1);
end
max_desc = max([0, -diff(dLs)]);
Cs.controlador.reposicion_factor = 1;

% 7. errores
malos = {{'disparo', "x"}, {'credito_lluvia', "x"}, {'reposicion_factor', 0}, ...
         {'reposicion_factor', 1.5}};
for i = 1:numel(malos)
    Cm = Cs;
    Cm.controlador.(malos{i}{1}) = malos{i}{2};
    local_espera_error(@() control.controller_forecast_rh(R, ctx, Cm, Cf), malos{i}{1});
end
ctx_vacio = ctx;
ctx_vacio.forecast.H = 0;
local_espera_error(@() control.controller_forecast_rh(R, ctx_vacio, Cs, Cf), 'H = 0');

fclose(fid_log);  fid_log = 1;
delete(log_tmp);

fprintf(['\nT2 PASS: %d decisiones (%d dias x %d estados x 2 creditos); disparo en %d.\n' ...
         'Con credito por modelo: actua en %d, credito negativo recortado en %d, ' ...
         'manda el suelo en %d\n(cierre proyectado hasta %.3f mm bajo la consigna). ' ...
         'Mayor descenso del credito al subir el factor: %.4f mm.\n'], ...
        n, n_days, numel(fracciones), n_sigma, n_credito, n_neg, n_suelo, max_bajo, max_desc);
% Un maximo solo no dice cuanto se repite: se imprime cada caso.
fprintf('Decisiones en que manda el suelo (dia, R/TAW, cierre bajo la consigna [mm]):\n');
fprintf('  dia %2d, R/TAW %.3f: %.3f mm\n', bajo');


function local_espera_error(f, que)
fallo = false;
try
    f();
catch err
    fallo = true;
    assert(err.identifier == "sim_riego:controlador", ...
        't2(7): %s dio un error inesperado: %s', que, err.message);
end
assert(fallo, 't2(7): %s tenia que dar error.', que);
end
