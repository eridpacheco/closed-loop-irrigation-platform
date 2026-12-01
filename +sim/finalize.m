function finalize(Cs, Ch, Cf, results, state, cl, crop_curves, run_dir, run_id)
%FINALIZE  Saves the run, writes the figures and metrics, and closes the log.
%
%   sim.finalize(Cs, Ch, Cf, results, state, cl, crop_curves, run_dir, run_id)
%
%   Everything that happens after the daily loop, in this order.
%
%   Saves results_complete.mat (results, the three configuration structs, the
%   climate struct and the crop curves unpacked as Kcb_day, Kcmax_day,
%   Zr_day_cm, metaK and Eev) and simulation_workspace.mat (the same plus the
%   final state and crop_curves itself). Computes the evaluation metrics
%   through sim.compute_metrics, with Ch and Cf so that the control family is
%   complete (set-point count and Feddes split), which writes metrics.txt, and
%   stores them in results_summary.mat under summary.metrics. The metrics are
%   computed here, and not inside the plotting layer, so that they exist with
%   the figures switched off.
%
%   Runs a dimensional audit of the results arrays, which fails loudly rather
%   than letting a silently misshaped array reach the figures.
%
%   An interrupted run (state.simulation_ok false: HYDRUS failed on some day
%   and main.m left the loop) is finalised, not aborted: the .mat files and
%   metrics.txt are written with the days actually completed, the figures are
%   skipped, since the arrays of the days that never ran are empty, README.txt
%   records INTERRUPTED with the count of completed days, and the log is
%   closed. The audit compares the number of archived HYDRUS profiles with the
%   days completed, not with the days planned, so that it does not stop an
%   interrupted run (test_sim/t1_finalize_interrupted.m).
%
%   Builds the curve struct the figures consume and passes it to
%   plots.generate_all.
%
%   Writes README.txt listing the run's configuration and the files produced,
%   and closes the execution log.
%
%   See also sim.compute_metrics, plots.generate_all, sim.setup_environment.

global fid_log
logf = @(varargin) fprintf(fid_log, varargin{:});

n_days = results.meta.n_days;
simulation_ok = state.simulation_ok;

%% [10] Guardar resultados completos
logf('[10] Guardando resultados...\n');

% Curvas del cultivo sueltas en el .mat, con los nombres de sus campos en crop_curves
Kcb_day   = crop_curves.Kcb_day;
Kcmax_day = crop_curves.Kcmax_day;
Zr_day_cm = crop_curves.Zr_day_cm;
metaK     = crop_curves.metaK;
Eev       = crop_curves.Eev;

results_file = fullfile(run_dir, 'results_complete.mat');
save(results_file, 'results', 'Cs', 'Ch', 'Cf', 'cl', 'Kcb_day', 'Kcmax_day', ...
     'Zr_day_cm', 'metaK', 'Eev', '-v7.3');
logf('   ✓ Guardado en: results_complete.mat\n');

%% [11] Guardar workspace y generar gráficos
logf('\n');
logf('╔═══════════════════════════════════════════════════════════════╗\n');
logf('║  SECCION 11: GUARDAR WORKSPACE Y GENERAR GRAFICOS            ║\n');
logf('╚═══════════════════════════════════════════════════════════════╝\n');

% Guardar workspace resumido
workspace_file = fullfile(run_dir, 'simulation_workspace.mat');
logf('Guardando workspace...\n');
save(workspace_file, 'results', 'Cs', 'Ch', 'Cf', 'cl', 'crop_curves', 'state', ...
     'Kcb_day', 'Kcmax_day', 'Zr_day_cm', 'metaK', 'Eev', '-v7.3');
logf('✓ Workspace guardado: %s\n', workspace_file);
logf('  Tamaño: %.2f MB\n', dir(workspace_file).bytes / 1e6);

% Resumen
% Metricas de evaluacion. Se calculan aqui, y no dentro de la capa de graficos,
% para que existan tambien con los graficos desactivados. Con Ch y Cf: sin
% ellos no se rehace la consigna R_RAW ni el reparto humedo/seco del deficit.
metrics = sim.compute_metrics(Cs, results, run_dir, Ch, Cf);
logf('✓ Metricas guardadas: metrics.txt\n');

results_summary_file = fullfile(run_dir, 'results_summary.mat');
summary = struct();
summary.metrics = metrics;
summary.config = struct('Cs', Cs, 'Ch', Ch, 'Cf', Cf);
summary.simulation_info = struct();
summary.simulation_info.n_days = n_days;
summary.simulation_info.start_date = datestr(cl.t(1));
summary.simulation_info.end_date = datestr(cl.t(end));
summary.results_meta = results.meta;

save(results_summary_file, 'summary');
logf('✓ Resumen guardado: %s\n', results_summary_file);

%% Audit dimensional post-loop
% Los arrays preasignados miden [n_days, 24] pase lo que pase; el numero de
% perfiles archivados es el de dias que HYDRUS termino, que compute_metrics
% cuenta por los balances guardados. En una corrida completa coinciden con
% n_days; en una interrumpida son menos, y eso no es un error de dimension.
n_completed = metrics.run.n_days_completados;

assert(isequal(size(results.FAO56.R_mm),            [n_days, 24]), 'sim_riego:dim', 'FAO56.R_mm dimension error');
assert(isequal(size(results.forcing.Zr_m_hourly),    [n_days, 24]), 'sim_riego:dim', 'forcing.Zr_m_hourly dimension error');
assert(length(results.hydrus.profiles) == n_completed,              'sim_riego:dim', 'hydrus.profiles length error');
assert(isequal(size(results.hydrus.ET.E_act_h),      [n_days, 24]), 'sim_riego:dim', 'hydrus.ET.E_act_h dimension error');
if simulation_ok
    assert(n_completed == n_days, 'sim_riego:dim', ...
        'La corrida consta como completa con %d dias de %d.', n_completed, n_days);
else
    assert(n_completed < n_days, 'sim_riego:dim', ...
        'La corrida consta como interrumpida con los %d dias completados.', n_days);
end

%% Construir struct de curvas del cultivo para los gráficos
% (añadir campos que se calculan durante el loop y no están en crop_curves)
plot_curves = struct();
plot_curves.Kcb_day       = crop_curves.Kcb_day;
plot_curves.Kcmax_day     = crop_curves.Kcmax_day;
plot_curves.h_day         = crop_curves.h_day;
plot_curves.theta_P2H     = crop_curves.theta_P2H;
plot_curves.theta_P2L     = crop_curves.theta_P2L;

% Generar gráficos según banderas en Cs.plots. En una corrida interrumpida se
% omiten: los arrays de los dias que no corrieron estan vacios y las figuras
% de perfiles leen daily_outputs/ dia a dia.
if simulation_ok
    plots.generate_all(Cs, Ch, Cf, results, cl, plot_curves, run_dir);
else
    logf('   Figuras omitidas: corrida interrumpida en el dia %d de %d\n', n_completed + 1, n_days);
    fprintf('[sim_riego] Corrida INTERRUMPIDA en el dia %d de %d: figuras omitidas; datos hasta el dia %d en %s\n', ...
        n_completed + 1, n_days, n_completed, run_dir);
end

%% Resumen final
logf('\n');
logf('═══════════════════════════════════════════════════════════════\n');
logf('  ARCHIVOS GENERADOS\n');
logf('═══════════════════════════════════════════════════════════════\n');
logf('Carpeta principal: %s\n\n', run_dir);

logf('1. Workspace completo:\n');
logf('   - simulation_workspace.mat (%.1f MB)\n', dir(workspace_file).bytes/1e6);
logf('   - results_summary.mat\n\n');

logf('2. Datos diarios:\n');
logf('   - daily_outputs/ (%d carpetas)\n\n', n_completed);

if simulation_ok
    logf('3. Figures written to plots/:\n');
    logf('   - fao_depletion_evolution.png\n');
    logf('   - fao_reserve_Rsl_evolution.png\n');
    logf('   - fao_reserve_R_evolution.png\n');
    logf('   - et_components.png\n');
    logf('   - crop_parameters.png\n');
    logf('   - theta_h_evolution_hourly.png\n');
    logf('   - theta_profiles.png\n');
    logf('   - water_inputs_hourly.png\n');
    logf('   - virtual_sensors_evolution.png\n');
    logf('   (cada una tambien en .pdf vectorial)\n');
else
    logf('3. Figures: none (corrida interrumpida)\n');
end

logf('\n═══════════════════════════════════════════════════════════════\n');
if simulation_ok
    logf('  SIMULACION COMPLETADA EXITOSAMENTE\n');
else
    logf('  SIMULACION INTERRUMPIDA EN EL DIA %d DE %d\n', n_completed + 1, n_days);
end
logf('═══════════════════════════════════════════════════════════════\n');
logf('Resultados guardados en: %s\n', run_dir);
if simulation_ok
    logf('\n[sim_riego] Simulacion completada. Resultados: %s\n', run_dir);
else
    logf('\n[sim_riego] Simulacion interrumpida (%d de %d dias). Resultados: %s\n', n_completed, n_days, run_dir);
end

%% [12] Crear README
logf('\n[12] Creando documentación...\n');

readme_file = fullfile(run_dir, 'README.txt');
fid = fopen(readme_file, 'w');
fprintf(fid, '==========================================\n');
fprintf(fid, 'IRRIGATION SIMULATION - RESULTS\n');
fprintf(fid, '==========================================\n\n');
fprintf(fid, 'ID: %s\n', run_id);
fprintf(fid, 'Run date: %s\n\n', datestr(now));
fprintf(fid, 'CONFIGURATION:\n');
fprintf(fid, '--------------\n');
fprintf(fid, 'Location: %s\n', Cs.crop.location);
fprintf(fid, 'Crop: %s\n', Cs.crop.name);
fprintf(fid, 'Period: %s -> %s\n', datestr(cl.t(1)), datestr(cl.t(end)));
fprintf(fid, 'Days planned: %d\n', n_days);
fprintf(fid, 'Days completed: %d of %d\n', n_completed, n_days);
if simulation_ok
    fprintf(fid, 'Status: COMPLETED\n\n');
else
    fprintf(fid, 'Status: INTERRUPTED at day %d of %d (HYDRUS-1D did not complete that day)\n\n', n_completed + 1, n_days);
end
fprintf(fid, 'FILES:\n');
fprintf(fid, '---------\n');
fprintf(fid, 'results_complete.mat      - Full results\n');
fprintf(fid, 'results_summary.mat       - Compact summary, including summary.metrics\n');
fprintf(fid, 'simulation_workspace.mat  - Reduced workspace (final state, crop curves)\n');
fprintf(fid, 'metrics.txt               - Evaluation metrics of the run\n');
fprintf(fid, 'plots/                    - Summary figures%s\n', ternary(simulation_ok, '', ' (none: run interrupted)'));
fprintf(fid, 'daily_outputs/            - Archived HYDRUS outputs\n');
fprintf(fid, 'hydrus_work/              - HYDRUS working files\n');
fprintf(fid, 'config_used/              - Configuration used\n');
fclose(fid);

logf('   ✓ README.txt creado\n');

fclose(fid_log);
% Restaurar el log a la consola. Sin esto el identificador queda colgando y la
% SIGUIENTE cfg.config de la misma sesion aborta con "Invalid file identifier":
% un script que encadene dos corridas completas fallaria en la segunda,
% despues de haber pagado la primera entera.
fid_log = 1;

end

%% Función auxiliar
function str = ternary(condition, true_val, false_val)
    if condition
        str = true_val;
    else
        str = false_val;
    end
end
