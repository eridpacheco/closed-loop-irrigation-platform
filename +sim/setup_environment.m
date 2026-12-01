function [run_id, run_dir, hydrus_work] = setup_environment(Cs, Ch, Cf)
%SETUP_ENVIRONMENT  Creates the run folder, opens the log and stages HYDRUS.
%
%   [run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf)
%
%   run_id is a timestamp, yyyymmdd_HHMMSS, and run_dir is results/<run_id>
%   with the subfolders config_used, hydrus_work, plots and daily_outputs.
%   Opens execution.log in run_dir and leaves its handle in the global fid_log,
%   which every stage writes through.
%
%   Saves the configuration actually used to config_used/config.mat, so a run
%   can be reproduced from its own folder, together with the simulator commit
%   and the state of the working tree (variable `git`, from utils.git_commit).
%
%   Stages the HYDRUS working directory: copies HYDRUS1D.DAT from
%   ref_templates and rewrites its NumberOfNodes to match the configured mesh,
%   copies METEO.IN if present, and writes SELECTOR.IN from Ch. SELECTOR.IN is
%   written ONCE here, not every day; only ATMOSPH.IN, PROFILE.DAT and
%   ROOTDIST.IN are rewritten daily by sim.run_plant.
%
%   See also sim.finalize, hydrus.write_SELECTOR_IN, sim.run_plant.

global fid_log

%% Crear ID único y estructura de carpetas
run_id = datestr(now, 'yyyymmdd_HHMMSS');
run_dir = fullfile(Cs.paths.root_dir, "results", run_id);

if ~exist(run_dir, 'dir')
    mkdir(run_dir);
end
mkdir(fullfile(run_dir, 'config_used'));
mkdir(fullfile(run_dir, 'hydrus_work'));
mkdir(fullfile(run_dir, 'plots'));
mkdir(fullfile(run_dir, 'daily_outputs'));

%% Log de ejecución
fid_log = fopen(fullfile(run_dir, 'execution.log'), 'w');
logf = @(varargin) fprintf(fid_log, varargin{:});
logf('SIMULADOR DE RIEGO - LOG DE EJECUCION\n');
logf('ID: %s\n', run_id);
logf('Fecha: %s\n', datestr(now));
logf('========================================\n\n');
logf('[1] Configurando simulacion...\n');
logf('   ✓ ID: %s\n', run_id);
logf('   ✓ Carpeta: %s\n', run_dir);

%% Guardar configuración usada para reproducibilidad
% El commit del simulador viaja con la configuracion.
git = utils.git_commit(Cs.paths.root_dir);
save(fullfile(run_dir, 'config_used', 'config.mat'), 'Cs', 'Ch', 'Cf', 'git');
logf('   ✓ Configuración guardada en config_used/\n');
if git.sucio; marca = ' (arbol con cambios sin confirmar)'; else; marca = ''; end
logf('   Commit del simulador: %s%s\n', git.commit, marca);
% Los coeficientes del sensor que la corrida uso de verdad, en texto: el commit
% no garantiza que MATLAB ejecutara esa version de la biblioteca (una sesion
% larga puede conservar otra en cache).
if isfield(Cs, 'estimator') && isfield(Cs.estimator, 'meta') && isfield(Cs.estimator.meta, 'season')
    logf('   Coeficientes del sensor: %s (a = %.5f, b = %.5f)\n', ...
        string(Cs.estimator.meta.season), Cs.estimator.a, Cs.estimator.b);
end

%% Copiar template HYDRUS inicial
logf('\n[6] Copiando template HYDRUS...\n');

template_dir = fullfile(Cs.paths.root_dir, Ch.paths.ref_rel);
hydrus_work = fullfile(run_dir, 'hydrus_work');

% Copiar archivos estáticos (HYDRUS1D.DAT, METEO.IN)
copyfile(fullfile(template_dir, 'HYDRUS1D.DAT'), hydrus_work);
% Actualizar NumberOfNodes en HYDRUS1D.DAT para que coincida con la malla
h1d_path = fullfile(hydrus_work, 'HYDRUS1D.DAT');
h1d_txt  = fileread(h1d_path);
h1d_txt  = regexprep(h1d_txt, 'NumberOfNodes=\d+', ...
           sprintf('NumberOfNodes=%d', Ch.perfil.n_nodes));
fid_h1d  = fopen(h1d_path, 'w'); fprintf(fid_h1d, '%s', h1d_txt); fclose(fid_h1d);

if exist(fullfile(template_dir, 'METEO.IN'), 'file')
    copyfile(fullfile(template_dir, 'METEO.IN'), hydrus_work);
end

% SELECTOR.IN se escribe desde la configuracion HYDRUS.
hydrus.write_SELECTOR_IN(Ch, fullfile(hydrus_work, 'SELECTOR.IN'));
logf('   ✓ Template copiado\n');

end
