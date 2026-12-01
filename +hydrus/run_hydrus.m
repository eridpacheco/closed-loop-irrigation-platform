function [ok, status, info] = run_hydrus(run_dir, Ch, varargin)
% RUN_HYDRUS  Runs HYDRUS-1D in run_dir and checks how it went.
%
% Usage:
%   [ok, status, info] = hydrus.run_hydrus(run_dir, Ch)
%   [ok, status, info] = hydrus.run_hydrus(run_dir, Ch, 'Name', Value, ...)
%
% Inputs:
%   run_dir  folder holding the HYDRUS input files (SELECTOR.IN, PROFILE.DAT,
%            ATMOSPH.IN, HYDRUS1D.DAT and the rest)
%   Ch       HYDRUS configuration; only Ch.paths.hydrus_exec is used, the path
%            to H1D_CALC.exe
%
% Options (name-value):
%   'Verbose'   true (default) or false. Prints progress to the screen.
%   'CleanOld'  true (default) or false. Deletes the previous run's outputs
%               (Run_Inf.out, Profile.out, Nod_Inf.out, I_Check.out and so on),
%               so that a failed run cannot be read as if it had succeeded.
%
% Outputs:
%   ok      true when system() returned 0 and Run_Inf.out holds no error
%           lines, false otherwise. It does not check that the solver reached
%           the end of the day: sim.run_plant and sim.run_spinup read the last
%           time of Nod_Inf.out and stop the run when the day is incomplete.
%   status  the code returned by system(); 0 means no system-level error
%   info    struct with:
%             .cmd           the command executed
%             .system_output the text system() returned
%             .runinf_text   the contents of Run_Inf.out, partial, if present
%             .has_error     true when Run_Inf.out contains error strings
%             .error_lines   the lines of Run_Inf.out holding "error" or
%                            "*ERROR*"
%             .convergence   time steps and their convergence flag, from
%                            hydrus.read_convergence
%             .log_file      path of the text log, run_hydrus_log.txt
%
% Notes:
%   - The function only runs the solver and inspects its status. Reading the
%     profiles and feeding them back into the loop is done elsewhere, by
%     sim.run_plant.
%   - It writes LEVEL_01.DIR into run_dir, which HYDRUS requires.
%   - A time step that HYDRUS flags as not converged (F in Run_Inf.out) does
%     not stop the run and does not make ok false: it writes a warning
%     (hydrus:noConvergence) to the screen and to the execution log, whatever
%     'Verbose' says.
%
%   See also sim.run_plant, hydrus.prepare_next_day, sim.run_spinup.
global fid_log
if isempty(fid_log) || fid_log < 1; fid_log = 1; end
level_file = fullfile(run_dir, 'LEVEL_01.DIR');
fid = fopen(level_file, 'w');
if fid > 0
    test_dir_win = strrep(run_dir, '/', '\');
    fprintf(fid, '%s', test_dir_win);
    fclose(fid);
end
    % ---------------- Parámetros opcionales ----------------
    p = inputParser;
    p.addParameter('Verbose',  true,  @(x)islogical(x) || isnumeric(x));
    p.addParameter('CleanOld', true,  @(x)islogical(x) || isnumeric(x));
    p.parse(varargin{:});
    Verbose  = logical(p.Results.Verbose);
    CleanOld = logical(p.Results.CleanOld);

    info = struct();
    ok   = false;   % inicial, se pondrá a true si todo va bien

    % ---------------- Comprobaciones básicas ----------------
    if ~isfield(Ch, 'paths') || ~isfield(Ch.paths, 'hydrus_exec')
        error('run_hydrus: Ch.paths.hydrus_exec no está definido en la configuración.');
    end

    exe = Ch.paths.hydrus_exec;
    if ~isfile(exe)
        error('run_hydrus: no se encontró el ejecutable HYDRUS en:\n%s', exe);
    end

    if ~isfolder(run_dir)
        error('run_hydrus: carpeta de ejecución no encontrada:\n%s', run_dir);
    end

    % Comprobar que al menos están los ficheros clave
    must_have = {'SELECTOR.IN','PROFILE.DAT','ATMOSPH.IN','HYDRUS1D.DAT'};
    for i = 1:numel(must_have)
        f = fullfile(run_dir, must_have{i});
        if ~isfile(f)
            error('run_hydrus: falta el archivo requerido: %s', f);
        end
    end

    % ---------------- Preparar LOG ----------------
    log_file = fullfile(run_dir, 'run_hydrus_log.txt');
    info.log_file = log_file;

    if Verbose
        fprintf(fid_log, '\n[run_hydrus] Directorio de ejecución:\n  %s\n', run_dir);
        fprintf(fid_log, '[run_hydrus] Ejecutable:\n  %s\n', exe);
    end

    % ---------------- Limpiar salidas antiguas (opcional) ----------------
    if CleanOld
        old_out = { ...
            'Run_Inf.out', ...
            'Profile.out', ...
            'Nod_Inf.out', ...
            'I_Check.out', ...
            'Balance.out', ...
            'Obs_Node.out', ...
            'T_Level.out', ...
            'A_Level.out', ...
            'Error.msg' ...
        };
        for i = 1:numel(old_out)
            f = fullfile(run_dir, old_out{i});
            if isfile(f)
                try
                    delete(f);
                catch
                    % si no se puede borrar, lo avisamos pero no paramos
                    if Verbose
                        fprintf(fid_log, '[run_hydrus] Aviso: no se pudo borrar %s\n', f);
                    end
                end
            end
        end
    end

        % ---------------- Ejecutar HYDRUS ----------------
    oldDir = pwd;
    cleaner = onCleanup(@() cd(oldDir));
    cd(run_dir);

    % Construir el comando: inyectar un ENTER para evitar que HYDRUS espere en consola
    if ispc
        % Windows: echo. envía una línea en blanco (ENTER) al ejecutable
        cmd = sprintf('echo.| "%s"', exe);
    else
        % Por si algún día se ejecuta en otro SO, usar el comando "tal cual"
        cmd = sprintf('"%s"', exe);
    end
    info.cmd = cmd;

    if Verbose
        fprintf(fid_log, '[run_hydrus] Ejecutando comando:\n  %s\n', cmd);
    end

    t_start = tic;
    [status, sys_out] = system(cmd);
    elapsed_s = toc(t_start);

    info.system_output = sys_out;

    if Verbose
        fprintf(fid_log, '[run_hydrus] system() status = %d, tiempo = %.2f s\n', status, elapsed_s);
    end

    % Guardar log básico
    try
        fid_run_log = fopen(log_file, 'w');
        if fid_run_log > 0
            fprintf(fid_run_log, 'run_hydrus log\n');
            fprintf(fid_run_log, 'Fecha/hora: %s\n\n', datestr(now));
            fprintf(fid_run_log, 'Comando:\n%s\n\n', cmd);
            fprintf(fid_run_log, 'Status system(): %d\n', status);
            fprintf(fid_run_log, 'Tiempo (s): %.2f\n\n', elapsed_s);
            fprintf(fid_run_log, 'Salida de system():\n%s\n', sys_out);
            fclose(fid_run_log);
        end
    catch
        % si falla el log, no paramos
    end

    % ---------------- Analizar Run_Inf.out (si existe) ----------------
    runinf_file = fullfile(run_dir, 'Run_Inf.out');
    info.runinf_text = '';
    info.has_error   = false;
    info.error_lines = {};

    % Bandera de convergencia de cada paso: un paso con F no para la corrida,
    % pero queda avisado en pantalla y en el log de la corrida.
    info.convergence = hydrus.read_convergence(runinf_file);
    if info.convergence.n_not_converged > 0
        msg = sprintf(['%d de %d pasos de tiempo sin converger (bandera F de ' ...
            'Run_Inf.out); el primero en t = %.6g d, en %s'], ...
            info.convergence.n_not_converged, info.convergence.n_steps, ...
            info.convergence.t_not_converged(1), run_dir);
        fprintf(fid_log, '[run_hydrus] AVISO: %s\n', msg);
        warning('hydrus:noConvergence', '%s', msg);
    end

    if isfile(runinf_file)
        try
            txt = fileread(runinf_file);
            info.runinf_text = txt;

            % Partir en líneas para buscar "ERROR"
            lines = regexp(txt, '\r\n|\n', 'split');

            err_idx = false(numel(lines),1);
            for i = 1:numel(lines)
                L = lower(strtrim(lines{i}));
                if contains(L, 'error') || contains(L, '*error*')
                    err_idx(i) = true;
                end
            end

            if any(err_idx)
                info.has_error   = true;
                info.error_lines = lines(err_idx);
                if Verbose
                    fprintf(fid_log, '[run_hydrus] Se han encontrado posibles errores en Run_Inf.out:\n');
                    for i = 1:sum(err_idx)
                        fprintf(fid_log, '    %s\n', info.error_lines{i});
                    end
                end
            else
                if Verbose
                    fprintf(fid_log, '[run_hydrus] Run_Inf.out no muestra líneas con "error".\n');
                end
            end

        catch ME
            if Verbose
                fprintf(fid_log, '[run_hydrus] No se pudo leer Run_Inf.out: %s\n', ME.message);
            end
        end
    else
        if Verbose
            fprintf(fid_log, '[run_hydrus] Aviso: no existe Run_Inf.out tras la ejecución.\n');
        end
    end

    % ---------------- Decidir ok / no ok ----------------
    % Criterio simple:
    %   - status == 0
    %   - no se han detectado errores en Run_Inf.out
    ok = (status == 0) && ~info.has_error;

    if Verbose
        if ok
            fprintf(fid_log, '[run_hydrus] Ejecución HYDRUS: OK.\n');
        else
            fprintf(fid_log, '[run_hydrus] Ejecución HYDRUS: PROBLEMAS DETECTADOS.\n');
        end
    end
end
