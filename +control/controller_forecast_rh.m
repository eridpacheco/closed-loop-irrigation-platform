function plan = controller_forecast_rh(R_prev_mm, ctx, Cs, Cf)
%CONTROLLER_FORECAST_RH  Threshold controller with a forecast set-point and a model-based rainfall credit.
%
%   plan = control.controller_forecast_rh(R_prev_mm, ctx, Cs, Cf)
%
%   Decides today's irrigation with the plant model itself as internal model:
%   fao.Water_Reserve_FAO56, the hourly FAO-56 balance with Raes drainage that
%   the platform runs as plant model, driven by the forecast of days k..k+H-1.
%   It is a rule-based controller: it has no cost function, optimises nothing
%   and offers no stability or feasibility guarantee. It is not model
%   predictive control.
%
%   THE LAW. For each day j of the window, from the projected state
%   x_j = (R_j, Rsl_j):
%
%     TAW_j   = 1000 (theta_FC - theta_WP) Zr_j        daily rooting depth
%     R_inf_j = (1 - p_j) TAW_j                         p_j from the FORECAST ETc
%     R0_j    = reserve at the end of day j with no irrigation
%     sigma_j = R0_j < R_inf_j                          trigger "cierre"
%             = R_j  < R_inf_j                          trigger "apertura"
%     D_p     = f_rep (TAW_j - R_j)                     the pulse dose
%     dL_j    = L_j(D_p) - L_j(0)                       rainfall credit
%     S_j     = min(D_p, R_inf_j - R0_j)                floor
%     u_j     = sigma_j max(0, max(D_p - dL_j, S_j))
%
%   L_j(D) is the drainage plus runoff the model predicts from day j to the end
%   of the window when D is applied on day j and nothing afterwards, under the
%   forecast rain. dL_j is therefore the part of the pulse dose the model
%   expects to lose. Irrigation wets the evaporative layer and raises
%   evaporation, so a small dose can end a day with slightly less reserve and
%   give a slightly negative dL_j; it is clipped to zero and flagged.
%
%   Only u_1 is applied. Days 2..H are an open-loop projection returned as the
%   plan; the next day everything is recomputed from the new state and the new
%   forecast issue.
%
%   WHAT FOLLOWS FROM THE LAW
%     - u <= D_p: it never irrigates more than `pulse` would from the same
%       state with the same set-point.
%     - Forecast rain reaches today's dose through the trigger, through the
%       floor and through dL. dL is zero unless rain and irrigation take the
%       reserve above field capacity inside the window, where Raes drainage
%       starts: in a dry window the law is `pulse` with a trigger one day
%       ahead and a set-point from the forecast.
%     - The floor keeps today's projected end-of-day reserve at the set-point,
%       to first order (irrigating raises Ks and with it transpiration), and
%       within what the drip system can deliver in the hours left in the day:
%       control.distribute_drip truncates the rest and drops a partial hour
%       below 1e-4 mm. It is computed with today's forecast rain, so rain that
%       is forecast and does not fall can leave the day below the set-point by
%       up to that amount.
%     - Losses after the end of the window are not counted, which makes dL
%       smaller and the dose larger.
%     - With credito_lluvia = "ninguno", u = sigma D_p. With the "apertura"
%       trigger as well, and the observed weather served as forecast
%       (fuente_prevision = "oraculo"), the hourly irrigation equals bit for
%       bit that of the `pulse` law fed with the same set-point, (1 - p_k)
%       TAW_k of the observed day: the plumbing check. `pulse` itself builds
%       its set-point with the ET of the previous day.
%
%   INSIDE THE WINDOW rainfall and ET0 are spread flat over 24 h. Kcb, Kcmax
%   and the canopy cover are recomputed from the forecast u2 and RHmin with
%   fao.kcb_climate_adjust, so the observed climate of future days never
%   enters. p follows the same expression and the same p_mode branches as
%   sim.prepare_daily_forcing, so that the internal model is the plant model's
%   function with the plant model's inputs.
%
%   SETTINGS, Cs.controlador:
%     reposicion_factor  f_rep, in (0, 1]; 1 when absent, as in `pulse`
%     disparo            "cierre" (default) | "apertura"
%     credito_lluvia     "modelo" (default) | "ninguno"
%   The window length H, horizonte_dias, is applied by
%   sim.prepare_daily_forcing when it assembles ctx.
%
%   INPUTS
%     R_prev_mm  controlled variable at the start of the day [mm]
%     ctx        .forecast  .P_mm .ET0_mm [mm] .u2 [m/s] .RHmin [%] (Hx1), .H
%                .feno      .Kcb_tab .h_m [m] .aplicar_ec70 .Zr_m [m] (Hx1),
%                           .Zr_m_h [m] (Hx24)
%                .estado    .Rsl_mm [mm], .Zr_prev_m [m]
%     Cs, Cf     configuration
%
%   OUTPUT plan; row vectors 1xH unless noted, depths in mm:
%     .mm            irrigation the drip system applies
%     .R_fin         projected end-of-day reserve with that irrigation
%     .R_inf         set-point
%     .R0            projected end-of-day reserve without irrigation
%     .D_p           pulse dose
%     .dL            rainfall credit
%     .S             floor
%     .sigma         trigger, 0 or 1
%     .dL_neg        1 where the model gave a negative credit, clipped to zero
%     .riego         control.distribute_drip output for day 1, applied as is
%     .n_eval        internal-model days evaluated (scalar)
%     .n_residuos    of those, days whose balance residual exceeded 0.01 mm
%     .t_decision_s  wall-clock time of the decision [s] (scalar)
%
%   See also control.distribute_drip, fao.Water_Reserve_FAO56,
%   fao.kcb_climate_adjust, sim.prepare_daily_forcing, control.usa_prevision,
%   control.fuente_prevision.

t0 = tic;

H = ctx.forecast.H;
assert(H >= 1, 'sim_riego:controlador', ...
    ['controller_forecast_rh recibio una ventana vacia (H = %d). Sin prevision ' ...
     'no puede decidir, y devolver cero en silencio correria la temporada sin ' ...
     'regar. Revise control.usa_prevision.'], H);

f_rep   = local_opt(Cs.controlador, 'reposicion_factor', 1);
disparo = string(local_opt(Cs.controlador, 'disparo', "cierre"));
credito = string(local_opt(Cs.controlador, 'credito_lluvia', "modelo"));
assert(isscalar(f_rep) && f_rep > 0 && f_rep <= 1, 'sim_riego:controlador', ...
    'reposicion_factor debe estar en (0, 1]; vale %g.', f_rep);
assert(ismember(disparo, ["cierre", "apertura"]), 'sim_riego:controlador', ...
    'disparo "%s" no reconocido. Opciones: "cierre", "apertura".', disparo);
assert(ismember(credito, ["modelo", "ninguno"]), 'sim_riego:controlador', ...
    'credito_lluvia "%s" no reconocido. Opciones: "modelo", "ninguno".', credito);

% El modelo interno se evalua decenas de veces por dia simulado: se silencia.
% El residuo de balance no se pierde: se cuenta y viaja en el plan.
Cs_q = Cs;
Cs_q.log.silencio = true;

% Forzamiento de cada dia de la ventana. Depende solo de la prevision y de la
% fenologia, no del estado, asi que se calcula una vez por decision.
F = local_forzamiento(ctx, Cs_q, Cf, H);

plan = local_plan_vacio(H);
R      = R_prev_mm;
Rsl    = ctx.estado.Rsl_mm;
Zr_ant = ctx.estado.Zr_prev_m;
sin_riego = zeros(24, 1);
n_eval = 0;
n_res  = 0;

for j = 1:H
    % (1) consigna, con la ETc prevista y el TAW de la raiz diaria (como pulse)
    TAW   = 1000*(Cf.theta_fc - Cf.theta_wp) * ctx.feno.Zr_m(j);
    R_inf = (1 - F(j).p_d) * TAW;

    % (2) el dia sin regar
    [R0, Rsl0, L0, nr] = local_dia(R, Rsl, sin_riego, F(j), Zr_ant, Cs_q, Cf);
    n_eval = n_eval + 1;  n_res = n_res + nr;

    % (3) disparo
    switch disparo
        case "cierre";   sigma = R0 < R_inf;
        case "apertura"; sigma = R  < R_inf;
    end

    % (4) dosis
    D_p = f_rep * (TAW - R);
    S   = min(D_p, R_inf - R0);
    dL  = 0;
    negativo = false;
    D   = 0;
    if sigma && D_p > 0
        if credito == "modelo"
            % Perdidas de la ventana regando D_p hoy y nada despues, frente a
            % no regar. El tramo sin riego de hoy ya esta calculado (R0, L0).
            Zr_fin = F(j).Zr_h(end);
            [R1, Rsl1, L1, nr] = local_dia(R, Rsl, control.distribute_drip(D_p, Cs).hourly, ...
                                           F(j), Zr_ant, Cs_q, Cf);
            [Lc_con, ne1, nr1] = local_cola(R1, Rsl1, F, j, Zr_fin, Cs_q, Cf);
            [Lc_sin, ne0, nr0] = local_cola(R0, Rsl0, F, j, Zr_fin, Cs_q, Cf);
            n_eval = n_eval + 1 + ne1 + ne0;
            n_res  = n_res + nr + nr1 + nr0;
            dL = (L1 + Lc_con) - (L0 + Lc_sin);
            if dL < 0
                dL = 0;
                negativo = true;
            end
        end
        D = max(0, max(D_p - dL, S));
    end

    % (5) lo que el goteo aplica, y avance del estado proyectado
    riego = control.distribute_drip(D, Cs);
    [R, Rsl, ~, nr] = local_dia(R, Rsl, riego.hourly, F(j), Zr_ant, Cs_q, Cf);
    n_eval = n_eval + 1;  n_res = n_res + nr;
    Zr_ant = F(j).Zr_h(end);

    if j == 1
        plan.riego = riego;
    end
    plan.mm(j)     = riego.total_mm;
    plan.R_fin(j)  = R;
    plan.R_inf(j)  = R_inf;
    plan.R0(j)     = R0;
    plan.D_p(j)    = D_p;
    plan.dL(j)     = dL;
    plan.S(j)      = S;
    plan.sigma(j)  = double(sigma);
    plan.dL_neg(j) = double(negativo);
end

plan.n_eval       = n_eval;
plan.n_residuos   = n_res;
plan.t_decision_s = toc(t0);

end


% ---------------------------------------------------------------------------
function [R, Rsl, L, nres] = local_dia(R0, Rsl0, I_h, f, Zr_ant, Cs, Cf)
%LOCAL_DIA  Un dia del modelo interno, que es la MISMA funcion que la planta.
%   L es el agua que el modelo da por perdida ese dia: drenaje de Raes mas
%   escorrentia. nres vale 1 si el residuo del balance pasa de 0,01 mm, la
%   tolerancia con la que la propia funcion avisa cuando no esta silenciada.
[R, Rsl, ~, ~, ~, ~, DP_h, ~, residuo, RO_h] = fao.Water_Reserve_FAO56( ...
    R0, Rsl0, f.E_pot_h, f.T_pot_h, Cs, Cf, f.ET0_h, f.out, f.p_h, f.P_h, ...
    I_h, f.Zr_h, Zr_ant);
L    = sum(DP_h) + sum(RO_h);
nres = double(residuo > 0.01);
end

function [L, n_eval, n_res] = local_cola(R, Rsl, F, j, Zr_ant, Cs, Cf)
%LOCAL_COLA  Perdidas de los dias j+1..H sin regar, desde el cierre del dia j.
L = 0;  n_eval = 0;  n_res = 0;
sin_riego = zeros(24, 1);
for i = j+1:numel(F)
    [R, Rsl, Li, nr] = local_dia(R, Rsl, sin_riego, F(i), Zr_ant, Cs, Cf);
    L = L + Li;
    n_eval = n_eval + 1;
    n_res  = n_res + nr;
    Zr_ant = F(i).Zr_h(end);
end
end

function F = local_forzamiento(ctx, Cs, Cf, H)
%LOCAL_FORZAMIENTO  Forzamiento previsto de cada dia de la ventana.
%   Lluvia y ET0 planas en 24 h. Kcb, Kcmax y fc con el u2 y la RHmin
%   PREVISTOS: el clima observado de dias futuros no entra. p con la misma
%   expresion, en el mismo orden de operaciones y con las mismas ramas que
%   sim.prepare_daily_forcing: con el oraculo, la consigna del dia 1 es bit a
%   bit (1 - p_k) TAW_k con la p que la planta calcula para el dia (day.p_k).
F = struct('ET0_h', {}, 'P_h', {}, 'T_pot_h', {}, 'E_pot_h', {}, 'out', {}, ...
           'p_h', {}, 'p_d', {}, 'Zr_h', {});
for j = 1:H
    ET0   = ctx.forecast.ET0_mm(j);
    ET0_h = repmat(ET0/24, 24, 1);
    P_h   = repmat(ctx.forecast.P_mm(j)/24, 24, 1);
    h_m   = ctx.feno.h_m(j);
    [Kcb, Kcmax] = fao.kcb_climate_adjust(ctx.feno.Kcb_tab(j), h_m, ...
        ctx.forecast.u2(j), ctx.forecast.RHmin(j), ctx.feno.aplicar_ec70(j));
    fc = fao.calc_fc(Kcb, Kcmax, h_m, 'dry');
    [T_pot_h, E_pot_h, out] = fao.calc_potential_etc(Cs, Cf, ET0, ET0_h, ...
        Kcb, Kcmax, ctx.feno.Zr_m(j), fc);

    p_d = Cf.p_base + 0.04*(5-(out.T_pot_diario_mm + out.E_pot_diario_mm));
    p_d = max(0.1, min(0.8, p_d));
    if Cf.p_mode == "hourly"
        p_h = Cf.p_base + 0.04*(5 - (T_pot_h + E_pot_h) * 24);
        p_h = max(0.1, min(0.8, p_h));
    else
        p_h = repmat(p_d, 24, 1);
    end

    F(j).ET0_h   = ET0_h;
    F(j).P_h     = P_h;
    F(j).T_pot_h = T_pot_h;
    F(j).E_pot_h = E_pot_h;
    F(j).out     = out;
    F(j).p_h     = p_h;
    F(j).p_d     = p_d;
    F(j).Zr_h    = ctx.feno.Zr_m_h(j, :)';
end
end

function plan = local_plan_vacio(H)
z = zeros(1, H);
plan = struct('mm', z, 'R_fin', z, 'R_inf', z, 'R0', z, 'D_p', z, 'dL', z, ...
              'S', z, 'sigma', z, 'dL_neg', z, ...
              'riego', struct('hourly', zeros(24, 1), 'total_mm', 0, 'duration_h', 0), ...
              'n_eval', 0, 'n_residuos', 0, 't_decision_s', 0);
end

function v = local_opt(S, campo, defecto)
if isfield(S, campo); v = S.(campo); else; v = defecto; end
end
