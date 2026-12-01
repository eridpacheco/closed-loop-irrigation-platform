function state = run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state)
%RUN_SPINUP  Optional HYDRUS warm-up before the first simulated day.
%
%   state = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state)
%
%   Runs the reference plant for Cs.spinup.days days on the forcing of day 1,
%   repeated, so that the profile develops a realistic matric-head gradient
%   instead of starting from the uniform profile of the configuration. No
%   irrigation is applied during the warm-up and the rooting depth is held at
%   its day-1 value.
%
%   Returns at once when Cs.spinup.enabled is false. A solver failure, or a
%   warm-up day that stops short of t = 1, is an error: the whole point is the
%   initial condition, and a bad one would be inherited by every day that
%   follows.
%
%   The final profile becomes state.theta_init and state.h_init. With
%   Cs.spinup.sync_fao = true the plant model is also restarted from that
%   profile - reserve, surface-layer reserve and both depletions - so that
%   model and reference plant begin the season from the same state. With it
%   false the plant model keeps its own initial condition from
%   Cf.initial.theta_fao, which is how an initial mismatch is staged.
%
%   See also sim.init_state, hydrus.calc_depletions, sim.run_plant.

global fid_log
logf = @(varargin) fprintf(fid_log, varargin{:});

if ~Cs.spinup.enabled
    logf('\n[7c] Spin-up desactivado (Cs.spinup.enabled = false)\n');
    return;
end

Zr_day_cm = crop_curves.Zr_day_cm;
Kcb_day   = crop_curves.Kcb_day;
Kcmax_day = crop_curves.Kcmax_day;
fc_vec    = crop_curves.fc_vec;

N_spinup = Cs.spinup.days;
logf('\n========================================\n');
logf('[7c] SPIN-UP: %d dias de precalentamiento\n', N_spinup);
logf('========================================\n');
logf('[sim_riego] Spin-up: %d dias\n', N_spinup);

%% --- Construir forzamiento del día 1 (se repite N_spinup veces) ---
hora_ini_d1 = 2;
hora_fin_d1 = 25;
ET0_hourly_d1 = cl.hourly.ET0_mm(hora_ini_d1:hora_fin_d1);
if ismember('Prec_mm', cl.hourly.Properties.VariableNames)
    Prec_hourly_d1 = cl.hourly.Prec_mm(hora_ini_d1:hora_fin_d1);
else
    Prec_hourly_d1 = zeros(24, 1);
end
ET0_d1 = sum(ET0_hourly_d1);

% Parámetros del día 1
Kcb_d1   = Kcb_day(1);
Kcmax_d1 = Kcmax_day(1);
Zr_d1_cm = Zr_day_cm(1);
Zr_d1_m  = Zr_d1_cm / 100;
fc_d1    = fc_vec(1);

% E_pot, T_pot del día 1
[T_pot_d1, E_pot_d1, ~] = fao.calc_potential_etc( ...
    Cs, Cf, ET0_d1, ET0_hourly_d1, Kcb_d1, Kcmax_d1, Zr_d1_m, fc_d1);

% Sin riego durante spin-up
riego_spinup = zeros(24, 1);

% Zr horario constante en spin-up
Zr_d1_cm_h = repmat(Zr_d1_cm, 24, 1);

% Struct daily_fao para write_ATMOSPH_IN
spinup_fao = struct();
spinup_fao.ET0_hourly   = ET0_hourly_d1;
spinup_fao.Prec_hourly  = Prec_hourly_d1;
spinup_fao.riego_hourly = riego_spinup;
spinup_fao.T_pot_hourly = T_pot_d1;
spinup_fao.E_pot_hourly = E_pot_d1;
spinup_fao.Zr_k_cm_h = Zr_d1_cm_h;

% Estado HYDRUS para spin-up (se actualiza iterativamente)
theta_sp = [];  h_sp = [];

for s = 1:N_spinup
    logf('  Spin-up día %d/%d...\n', s, N_spinup);

    % Escribir ATMOSPH.IN
    hydrus.write_ATMOSPH_IN(fullfile(hydrus_work, 'ATMOSPH.IN'), spinup_fao, Ch);

    % La distribucion radicular va en la columna Beta de PROFILE.DAT, que es la
    % que el solver lee, asi que se arma antes de escribirlo.
    root_data_sp.z_nodes = Ch.perfil.z_nodes;
    root_data_sp.Zr = -Zr_d1_cm;
    root_data_sp.model = Ch.rootdist_in.model;
    root_data_sp.z_star_frac = Ch.rootdist_in.z_star_frac;

    % Escribir PROFILE.DAT
    profile_path_sp = fullfile(hydrus_work, 'PROFILE.DAT');
    if s == 1
        hydrus.write_PROFILE_DAT(Ch, profile_path_sp, Cf.theta_fc, [], [], [], root_data_sp);
    else
        hydrus.write_PROFILE_DAT(Ch, profile_path_sp, Cf.theta_fc, theta_sp, [], h_sp, root_data_sp);
    end

    % Escribir ROOTDIST.IN
    hydrus.write_ROOTDIST_IN(root_data_sp, hydrus_work);

    % Ejecutar HYDRUS
    [ok_sp, ~, ~] = hydrus.run_hydrus(hydrus_work, Ch);
    if ~ok_sp
        error('sim_riego:spinup', 'HYDRUS falló durante spin-up (día %d/%d).', s, N_spinup);
    end

    % Verificar completitud
    nod_sp = hydrus.read_Nod_Inf(fullfile(hydrus_work, 'Nod_Inf.out'));
    if abs(nod_sp.t(end) - 1.0) > 0.02
        error('sim_riego:spinup', ...
            'HYDRUS incompleto en spin-up día %d: t_final=%.4f', s, nod_sp.t(end));
    end

    % Extraer perfil final para siguiente iteración
    [theta_sp, ~, h_sp] = hydrus.prepare_next_day(hydrus_work, Ch.atmosph_in.hCritA_cm);
    logf('    θ_medio = %.4f | h_sup = %.1f cm\n', mean(theta_sp), h_sp(1));
end

%% --- Transferir estado spin-up al bucle principal ---
logf('\n  Spin-up completado. Actualizando condiciones iniciales...\n');

% Perfil HYDRUS: theta_sp, h_sp se usarán en día 1
state.theta_init = theta_sp;
state.h_init     = h_sp;

% Recalcular estados FAO-56 desde perfil HYDRUS para coherencia
Zr_d1_cm_pos = Zr_d1_cm;
dep_sp = hydrus.calc_depletions(theta_sp, Ch, Cf, Zr_d1_cm_pos, ...
    sum(T_pot_d1), 0, 0);

% Reservas FAO-56 desde perfil HYDRUS
Dr_prev_mm_sp = dep_sp.Dr_mm;
De_prev_mm_sp = dep_sp.De_mm;

if Cs.spinup.sync_fao
    % Sincronizar: FAO-56 arranca con reserva igual a HYDRUS
    state.W_Res_prev = dep_sp.R_hydrus_mm;
    W_evap_min_mm = 0.5 * Cf.theta_wp * Cf.Ze_m * 1000;
    Rsl_max = 1000 * (Cf.soil.theta_s - 0.5*Cf.theta_wp) * Cf.Ze_m;
    if isfield(dep_sp, 'W_evap_actual_mm')
        state.W_Res_SL_prev = max(0, min(dep_sp.W_evap_actual_mm - W_evap_min_mm, Rsl_max));
    end
    state.Dr_prev_mm = Dr_prev_mm_sp;
    state.De_prev_mm = De_prev_mm_sp;
    logf('    [sync_fao=true] FAO-56 sincronizado con HYDRUS\n');
    logf('    W_Res  = %.2f mm | W_Res_SL = %.2f mm\n', state.W_Res_prev, state.W_Res_SL_prev);
    logf('    Dr = %.2f mm | De = %.2f mm\n', Dr_prev_mm_sp, De_prev_mm_sp);
else
    logf('    [sync_fao=false] FAO-56 conserva CI desde theta_fao = %.4f\n', Cf.initial.theta_fao);
    logf('    W_Res  = %.2f mm | W_Res_SL = %.2f mm\n', state.W_Res_prev, state.W_Res_SL_prev);
end
logf('  Spin-up -> condiciones iniciales actualizadas\n');

end
