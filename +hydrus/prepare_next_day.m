function [theta_init, conc_init, h_final] = prepare_next_day(hydrus_work_dir, hCritA_cm)
% PREPARE_NEXT_DAY  Final HYDRUS state of day k as the initial condition of k+1.
%
% Usage:
%   [theta_init, conc_init, h_final] = hydrus.prepare_next_day(hydrus_work_dir)
%   [theta_init, conc_init, h_final] = hydrus.prepare_next_day(hydrus_work_dir, hCritA_cm)
%
% Inputs:
%   hydrus_work_dir  folder holding day k's HYDRUS output
%   hCritA_cm        absolute value of the minimum surface pressure head of
%                    the day's ATMOSPH.IN [cm]. Optional; with it, a node below
%                    -hCritA raises a warning: the surface condition excludes
%                    such a head, so it signals a numerical fault
%
% Outputs:
%   theta_init  [Nnodes x 1] final water content [m3/m3]
%   conc_init   [Nnodes x NS] final concentrations; empty when Nod_Inf.out
%               carries no solute columns
%   h_final     [Nnodes x 1] final pressure head [cm]
%
% Reads Nod_Inf.out, takes the last time level and returns it ready to be
% written into day k+1's PROFILE.DAT. This handover is the coupling itself:
% each day is an independent HYDRUS run, and the profile is what carries the
% state across the boundary between them.
%
% The state is checked rather than trusted: NaNs and implausibly negative
% pressure heads raise a WARNING here, and the state is still returned. The
% hard stop for a day HYDRUS did not finish lives in sim.run_plant, which
% stops the run when it falls short of t = 1 day.
%
%   See also hydrus.read_Nod_Inf, hydrus.write_PROFILE_DAT, sim.run_plant.
global fid_log
if isempty(fid_log); fid_log = 1; end

fprintf(fid_log, '   Preparando condiciones iniciales para día siguiente...\n');

%% 1) Leer Nod_Inf.out
nod_inf_file = fullfile(hydrus_work_dir, 'Nod_Inf.out');

if ~exist(nod_inf_file, 'file')
    error('prepare_next_day: No se encuentra Nod_Inf.out en:\n  %s', nod_inf_file);
end

% Lectura de Nod_Inf.out con hydrus.read_Nod_Inf
nod = hydrus.read_Nod_Inf(nod_inf_file);

%% 2) Extraer estado final (último tiempo) - CON VALIDACIONES
% nod.t      : [Nt x 1] tiempos [días]
% nod.theta  : [Nn x Nt] contenido volumétrico [-]
% nod.head   : [Nn x Nt] carga de presión [cm]
% nod.conc   : [Nn x Nt x NS] concentraciones [M/L³]

Nt = length(nod.t);  % Número de tiempos guardados
Nn = length(nod.z);  % Número de nodos

if Nt == 0
    error('prepare_next_day: Nod_Inf.out no tiene datos temporales.');
end

% ========================================================================
% VALIDACIÓN CRÍTICA: Verificar si hay suficientes timesteps
% ========================================================================
if Nt < 2
    warning('╔══════════════════════════════════════════════════════════╗');
    warning('║  ⚠️  ADVERTENCIA: DATOS INCOMPLETOS EN NOD_INF.OUT  ⚠️   ║');
    warning('╠══════════════════════════════════════════════════════════╣');
    warning('║  Solo hay %d timestep(s) en Nod_Inf.out                  ║', Nt);
    warning('║  HYDRUS probablemente NO CONVERGIÓ en este día          ║');
    warning('║                                                          ║');
    warning('║  Las "condiciones finales" son en realidad las          ║');
    warning('║  CONDICIONES INICIALES del día que falló.               ║');
    warning('║                                                          ║');
    warning('║  RECOMENDACIÓN: Mantener el estado del día anterior     ║');
    warning('║  en lugar de usar estos datos.                          ║');
    warning('╚══════════════════════════════════════════════════════════╝');
end

% Tiempo final del dia, para el log.
t_final = nod.t(end);
% La completitud del dia (t_final = 1 d a 0.02 d) la comprueban sim.run_plant y
% sim.run_spinup antes de llamar aqui, y detienen la corrida si falla: no se repite.

fprintf(fid_log, '     Tiempo final leído: %.4f días (%d timesteps guardados)\n', t_final, Nt);

% Extraer perfiles finales
theta_init = nod.theta(:, end);    % [Nn x 1]
h_final    = nod.head(:, end);     % [Nn x 1]

%% 3) Extraer concentraciones finales
% nod.conc es [Nn x Nt x NS]
if ~isempty(nod.conc)
    NS = size(nod.conc, 3);  % Número de solutos
    conc_init = zeros(Nn, NS);
    
    for s = 1:NS
        conc_init(:, s) = nod.conc(:, end, s);  % [Nn x 1]
    end
    
    fprintf(fid_log, '     Concentraciones finales: %d solutos\n', NS);
else
    % Sin solutos, devolver matriz vacía
    conc_init = [];
    fprintf(fid_log, '     Sin solutos para transferir\n');
end

%% 4) Validación de datos
% Verificar que no haya NaN o valores fuera de rango físico
if any(isnan(theta_init))
    warning('╔══════════════════════════════════════════════════════════╗');
    warning('║  ❌ ERROR: θ final contiene valores NaN                 ║');
    warning('╠══════════════════════════════════════════════════════════╣');
    warning('║  Esto indica un fallo crítico en HYDRUS.                ║');
    warning('║  Revisar Error.msg y parámetros del suelo.              ║');
    warning('╚══════════════════════════════════════════════════════════╝');
end

if any(theta_init < 0) || any(theta_init > 1)
    warning('╔══════════════════════════════════════════════════════════╗');
    warning('║  ❌ ERROR: θ final fuera del rango físico [0,1]        ║');
    warning('╠══════════════════════════════════════════════════════════╣');
    warning('║  Min θ = %.6f | Max θ = %.6f                           ║', ...
            min(theta_init), max(theta_init));
    warning('║                                                          ║');
    warning('║  Posibles causas:                                        ║');
    warning('║    - Parámetros de van Genuchten incorrectos            ║');
    warning('║    - Condiciones iniciales inconsistentes               ║');
    warning('║    - Error numérico en HYDRUS                           ║');
    warning('╚══════════════════════════════════════════════════════════╝');
end

% Validación adicional: Verificar h_final
if any(isnan(h_final))
    warning('prepare_next_day: h final contiene NaN. Revisar simulación HYDRUS.');
end

% Ninguna carga puede quedar por debajo de -hCritA: es el limite que la condicion
% de superficie impone al perfil. Margen relativo de 1e-4 por la precision con
% que Nod_Inf.out imprime la carga.
if nargin >= 2 && ~isempty(hCritA_cm) && isfinite(hCritA_cm) && ...
        min(h_final) < -hCritA_cm * (1 + 1e-4)
    warning('prepare_next_day: carga por debajo de -hCritA (min = %.1f cm, hCritA = %.1f cm). Revisar la corrida de HYDRUS.', ...
        min(h_final), hCritA_cm);
end

%% 5) Resumen
fprintf(fid_log, '     ✔ θ rango: [%.3f, %.3f]\n', min(theta_init), max(theta_init));
fprintf(fid_log, '     ✔ h rango: [%.1f, %.1f] cm\n', min(h_final), max(h_final));

if ~isempty(conc_init)
    for s = 1:size(conc_init, 2)
        fprintf(fid_log, '     ✔ Soluto %d rango: [%.4g, %.4g]\n', ...
                s, min(conc_init(:,s)), max(conc_init(:,s)));
    end
end

% Indicador de calidad de datos
if Nt >= 10 && abs(t_final - 1.0) < 0.01
    fprintf(fid_log, '     ✔ ✨ Datos de alta calidad: simulación completa y convergente\n');
elseif Nt >= 5 && abs(t_final - 1.0) < 0.05
    fprintf(fid_log, '     ⚠ Datos aceptables pero con convergencia lenta\n');
else
    fprintf(fid_log, '     ❌ Datos de baja calidad: usar con precaución\n');
end

fprintf(fid_log, '     ✔ Condiciones iniciales preparadas para día k+1\n');

end
