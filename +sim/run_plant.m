function [day, state, results] = run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results)
%RUN_PLANT  Third stage of the daily cycle: the reference plant (HYDRUS-1D).
%
%   [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, ...
%                                         state, results)
%
%   Runs one day of the Richards-equation reference plant and brings its state
%   back into the loop. HYDRUS is the reference against which the plant model
%   is measured; it is not field truth.
%
%   The day proceeds as: build the ATMOSPH.IN forcing from day and the
%   controller's irrigation; write ATMOSPH.IN, PROFILE.DAT and ROOTDIST.IN;
%   run the solver; check the run reached the end of the day; read Nod_Inf.out,
%   Profile.out, T_Level.out and BALANCE.OUT; store the results; archive the
%   day's HYDRUS files under daily_outputs/day_<k>; and convert the final
%   profile into the depletions the plant model carries forward.
%
%   Two conditions stop the run: the solver fails, or it returns but stopped
%   short of t = 1 day. Either way state.simulation_ok is set to false and the
%   function returns before reading or archiving the day, leaving the loop to
%   break and sim.finalize to close the run as interrupted. An incomplete day
%   is never carried forward: it would propagate silently into every quantity
%   downstream.
%
%   Virtual sensing does NOT happen here. It is a stage of its own,
%   sim.run_sensing, which runs after the plant and before the reserve model.
%   What is left ready here is the hourly profile it consumes, day.theta_hourly,
%   day.h_hourly and day.z_profile_cm, taken as the last 24 print times of the
%   day.
%
%   Drainage is recorded at two depths. DP_rz_mm is the flux through the BASE
%   OF THE ROOT ZONE, the percolation loss a controller can actually avoid;
%   DP_mm is the flux through the bottom of the 2 m column, which mixes the
%   controller's effect with the emptying of the deep profile and responds
%   weeks later. HYDRUS reports the bottom flux negative downwards and it is
%   inverted here so that drainage is positive out of the domain.
%
%   The depletions are integrated over the END-OF-DAY rooting depth, not the
%   starting one: the profile being integrated is the end-of-day profile, and
%   so are the plant-model state and the sensor reconstruction. Using the
%   starting depth would introduce a systematic offset of about 1 mm per cm of
%   daily growth, contaminating all three feedback modes alike.
%
%   The reserve of each hourly profile over the rooting depth of its hour is
%   left in state.horario.R_hydrus (hydrus.calc_reserve_hourly), in every
%   mode; its element 24 is the day's R_HYDRUS. day.horas_ok says whether
%   the 24 profiles kept fall at the end of hours 1 to 24 (checked on their
%   print times, not on their count); when they do not, the new series read
%   from the hourly profiles -- R_hydrus, theta_s, R_obs, and theta or h as
%   controlled variable -- are NaN for that day, while the end-of-day values
%   are kept (R_pred does not depend on the profiles). sim.run_controller
%   passes R_hydrus to the controller only under feedback_mode =
%   "hydrus_state".
%
%   See also sim.run_sensing, sim.run_reserve_model, hydrus.run_hydrus,
%   hydrus.calc_depletions, hydrus.calc_rootzone_drainage,
%   hydrus.calc_reserve_hourly.

global fid_log
logf = @(varargin) fprintf(fid_log, varargin{:});

% Compatibilidad con ATMOSPH.IN: la duración del riego viaja en daily_fao.

%% (F) Preparar struct para ATMOSPH.IN
daily_fao = struct();

daily_fao.ET0_mm      = day.ET0_k;
daily_fao.P_mm        = day.P_mm;
daily_fao.Ie_mm       = day.Ie_mm;
daily_fao.Kcb         = day.Kcb_k;
daily_fao.Kcmax       = day.Kcmax_k;
daily_fao.T_pot_mm    = day.T_pot_mm;
daily_fao.E_pot_mm    = day.E_pot_mm;
daily_fao.Dr_prev_mm  = day.Dr_prev_mm;
daily_fao.De_prev_mm  = day.De_prev_mm;
daily_fao.Zr_k_cm     = day.Zr_k_cm;
daily_fao.Zr_k_m      = day.Zr_k_m;

daily_fao.ET0_hourly        = day.ET0_hourly;
daily_fao.Prec_hourly       = day.Prec_hourly;
daily_fao.riego_hourly      = day.riego_hourly;
daily_fao.T_pot_hourly      = day.T_pot_h;
daily_fao.E_pot_hourly      = day.E_pot_h;
daily_fao.Zr_k_m_h          = day.Zr_k_m_h;
daily_fao.Zr_k_cm_h         = day.Zr_k_cm_h;

daily_fao.hora_inicio_riego = Cs.riego.hora_inicio;
daily_fao.duracion_riego    = day.duracion_riego;

%% (G) Escribir archivos HYDRUS para el día k
logf('  Escribiendo archivos HYDRUS...\n');

atmosph_path = fullfile(hydrus_work, 'ATMOSPH.IN');
hydrus.write_ATMOSPH_IN(atmosph_path, daily_fao, Ch);

% La distribucion radicular del dia se arma ANTES de PROFILE.DAT, porque va en
% su columna Beta: es la que el solver lee. ROOTDIST.IN tambien se escribe,
% pero no llega al solver.
root_data.z_nodes = Ch.perfil.z_nodes;
root_data.Zr = -day.Zr_k_cm;
root_data.model = Ch.rootdist_in.model;
root_data.z_star_frac = Ch.rootdist_in.z_star_frac;

profile_path = fullfile(hydrus_work, 'PROFILE.DAT');
if k == 1 && ~isempty(state.h_init)
    hydrus.write_PROFILE_DAT(Ch, profile_path, Cf.theta_fc, state.theta_init, [], state.h_init, root_data);
elseif k == 1
    hydrus.write_PROFILE_DAT(Ch, profile_path, Cf.theta_fc, [], [], [], root_data);
else
    hydrus.write_PROFILE_DAT(Ch, profile_path, Cf.theta_fc, state.theta_init, [], state.h_init, root_data);
end

%% (H) Escribir ROOTDIST.IN
logf('  Escribiendo ROOTDIST.IN...\n');
hydrus.write_ROOTDIST_IN(root_data, hydrus_work);

%% (I) Ejecutar HYDRUS
logf('  Ejecutando HYDRUS...\n');

success = hydrus.run_hydrus(hydrus_work, Ch);

if ~success
    fprintf('\n  HYDRUS fallo en dia %d\n', k);
    logf('  HYDRUS FALLO en dia %d\n', k);
    state.simulation_ok = false;
    return;
end
logf('  HYDRUS completado\n');

%% (I-CHECK) Verificar completitud
nod_check = hydrus.read_Nod_Inf(fullfile(hydrus_work, 'Nod_Inf.out'));
t_final_hydrus = nod_check.t(end);
n_horas_hydrus = floor(t_final_hydrus * 24 + 1e-6);   % 0.4583 d son 11 h, no 10
hydrus_completo = (abs(t_final_hydrus - 1.0) < 0.02);

if ~hydrus_completo
    % Igual que un fallo del solver: la corrida se detiene aqui, sin leer ni
    % archivar el dia, y sim.finalize la cierra como interrumpida. Un error()
    % dejaria la carpeta sin README ni metricas y el log abierto, donde
    % cfg.config de la siguiente corrida de la sesion escribiria (test_sim/t5).
    msg = sprintf(['HYDRUS INCOMPLETO en dia %d (%s): alcanzo t=%.4f (~%d de 24 horas). ' ...
           'La simulacion se detiene para evitar propagacion de errores. ' ...
           'Revise los archivos del dia en hydrus_work/ (solo un dia completo se copia a ' ...
           'daily_outputs/) y los parametros de convergencia en config ' ...
           '(dtMin, dtMax, TolTh, TolH, MaxIt).'], ...
           k, datestr(day.date), t_final_hydrus, n_horas_hydrus);
    fprintf('\n  %s\n', msg);
    logf('  %s\n', msg);
    state.simulation_ok = false;
    return;
end

%% (J) Leer resultados de HYDRUS
logf('  Leyendo resultados...\n');
prof = hydrus.read_Profile_out(fullfile(hydrus_work, 'Profile.out')); %#ok<NASGU>
balance = hydrus.read_BALANCE_OUT(hydrus_work);
tlevel = hydrus.read_T_Level(hydrus_work);

[theta_final, ~, h_final] = hydrus.prepare_next_day(hydrus_work, Ch.atmosph_in.hCritA_cm);

% Actualizar condiciones iniciales para próxima iteración
state.theta_init = theta_final;
state.h_init     = h_final;

nod_inf_file = fullfile(hydrus_work, 'Nod_Inf.out');
if exist(nod_inf_file, 'file')
    nod = hydrus.read_Nod_Inf(nod_inf_file);
    z_profile_cm = nod.z;
else
    z_profile_cm = [];
end

%% (K) Guardar resultados del día k
results.forcing.ET0_mm(k)          = day.ET0_k;
results.forcing.ET0_hourly(k,:)    = day.ET0_hourly(:)';
results.forcing.Prec_mm(k)         = day.P_mm;
results.forcing.Prec_hourly(k,:)   = day.Prec_hourly(:)';
results.forcing.Ie_mm(k)           = day.Ie_mm;
results.forcing.Ie_hourly(k,:)     = day.riego_hourly(:)';
results.forcing.T_pot_mm(k)        = day.T_pot_mm;
results.forcing.E_pot_mm(k)        = day.E_pot_mm;
results.forcing.T_pot_hourly(k,:)  = day.T_pot_h(:)';
results.forcing.E_pot_hourly(k,:)  = day.E_pot_h(:)';
results.forcing.Zr_m_hourly(k,:)   = day.Zr_k_m_h(:)';
results.forcing.p_real(k)          = day.p_k;
results.forcing.p_real_hourly(k,:) = day.p_k_h(:)';

results.FAO56.Dr_prev(k) = day.Dr_prev_mm;
results.FAO56.De_prev(k) = day.De_prev_mm;

results.hydrus.profiles(k).theta = state.theta_init;
results.hydrus.profiles(k).h     = h_final;
results.hydrus.profiles(k).z_cm  = z_profile_cm;

results.hydrus.balance{k} = balance;

results.hydrus.ET.E_act_h(k,:)   = tlevel.E_act_hourly(:)';
results.hydrus.ET.T_act_h(k,:)   = tlevel.T_act_hourly(:)';
results.hydrus.ET.ETc_act_h(k,:) = tlevel.ETc_act_hourly(:)';

% Salidas por los contornos del perfil, acumuladas dentro del dia (cada dia es
% una corrida HYDRUS independiente, asi que el acumulado final es el del dia).
% HYDRUS da el flujo inferior negativo cuando el agua sale hacia abajo; aqui se
% invierte para que el drenaje se reporte positivo. Estos dos son del FONDO de
% la columna: para juzgar controladores, usar DP_rz_mm (base de la zona
% radicular), que se calcula mas abajo.
results.hydrus.coupling.DP_mm(k) = -tlevel.sum_vBot(end) * 10;
results.hydrus.coupling.RO_mm(k) =  tlevel.sum_RunOff(end) * 10;

% Copiar outputs diarios
day_backup = fullfile(fileparts(hydrus_work), 'daily_outputs', sprintf('day_%03d', k));
mkdir(day_backup);
copyfile(fullfile(hydrus_work, '*'), day_backup);
logf('  Outputs guardados en daily_outputs/day_%03d\n', k);

%% (I-BIS) Geometría del perfil y drenaje bajo la zona radicular
% El sensado virtual NO se hace aqui: es una etapa propia del ciclo diario
% (sim.run_sensing), que corre despues de la planta y antes del modelo de
% reserva. Aqui solo se deja preparado el perfil horario que esa etapa consume.
if exist(nod_inf_file, 'file')
    if length(nod.t) > 24
        idx_keep = (length(nod.t)-23):length(nod.t);
    else
        idx_keep = 1:length(nod.t);
    end

    day.theta_hourly  = nod.theta(:, idx_keep);
    day.h_hourly      = nod.head(:, idx_keep);
    day.z_profile_cm  = z_profile_cm;
    % Las series horarias que reciben el observador y el controlador exigen que
    % la columna j sea el FINAL de la hora j. El recuento de columnas no lo
    % garantiza (una impresion perdida desplazaria las horas), asi que se mira el
    % tiempo de cada una; Nod_Inf.out lo imprime con cuatro decimales.
    t_keep = nod.t(idx_keep);
    day.horas_ok = numel(idx_keep) == 24 && all(abs(t_keep(:) - (1:24)'/24) < 1e-3);

    % Agua que se escapa por debajo de las raices: la perdida por percolacion
    % que un controlador puede evitar, a diferencia del flujo por el fondo de la
    % columna, que mezcla el efecto del controlador con el vaciado del perfil
    % profundo y responde con semanas de retardo.
    results.hydrus.coupling.DP_rz_mm(k) = hydrus.calc_rootzone_drainage(nod, day.Zr_k_m_h);
else
    day.theta_hourly  = [];
    day.h_hourly      = [];
    day.z_profile_cm  = [];
    day.horas_ok      = false;
end

%% (M) Actualizar agotamientos desde perfil HYDRUS
logf('  Calculando agotamientos desde perfil HYDRUS...\n');
% Zr de FIN de dia (`Zr_k_m_h(end)`), no de inicio: el perfil que se integra es
% el del final del dia, y el estado FAO y la reconstruccion desde sensor tambien
% se refieren a ese instante. Integrar un perfil de fin de dia sobre la zona
% radicular de inicio introduciria un desfase sistematico (~1 mm por cm de
% crecimiento diario) que contaminaria por igual las tres bandas de comparacion.
Zr_eod_cm = day.Zr_k_m_h(end) * 100;
dep = hydrus.calc_depletions(state.theta_init, Ch, Cf, Zr_eod_cm, day.T_pot_mm, day.Dr_prev_mm, day.De_prev_mm);

logf('  Agotamientos HYDRUS -> FAO:\n');
logf('    Dr: %.2f -> %.2f mm\n', day.Dr_prev_mm, dep.Dr_mm);
logf('    De: %.2f -> %.2f mm\n', day.De_prev_mm, dep.De_mm);

state.Dr_prev_mm  = dep.Dr_mm;
state.De_prev_mm  = dep.De_mm;
state.R_hydrus_mm = dep.R_hydrus_mm;
state.theta_mean_series(k) = dep.theta_mean;
% Serie horaria de la misma reserva, perfil a perfil y con el Zr de cada hora: su
% elemento 24 es dep.R_hydrus_mm. Se calcula en todos los modos; al controlador
% solo le llega en hydrus_state (sim.run_controller).
if day.horas_ok
    state.horario.R_hydrus = hydrus.calc_reserve_hourly(day.theta_hourly, Ch, Cf, day.Zr_k_m_h);
else
    state.horario.R_hydrus = nan(24, 1);
end

results.hydrus.coupling.Dr_mm(k)      = dep.Dr_mm;
results.hydrus.coupling.De_mm(k)      = dep.De_mm;
results.hydrus.coupling.R_mm(k)       = dep.R_hydrus_mm;
results.hydrus.coupling.theta_mean(k) = dep.theta_mean;

day.dep = dep;

end
