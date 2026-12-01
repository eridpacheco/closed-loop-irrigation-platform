function balance = read_BALANCE_OUT(work_dir)
% READ_BALANCE_OUT  Reads the mass balance from BALANCE.OUT.
%
% Input:
%   work_dir  folder holding the HYDRUS output files
%
% Output:
%   balance - struct with:
%       .time       times [days]
%       .vTop       cumulative surface flux [cm]
%       .vRoot      cumulative root uptake [cm]
%       .vBot       cumulative lower-boundary flux [cm]
%       .WatVolume  water stored in the profile [cm]
%       .Sum        balance closure [cm]
%       .vTopR      surface flux rate [cm/day]
%       .vRootR     root uptake rate [cm/day]
%       .vBotR      lower-boundary flux rate [cm/day]
%
% This is the numerical-integrity evidence of the platform: sim.compute_metrics
% turns the closure into the run's mass-balance error, and a day whose balance
% is absent is a day that did not run.
%
%   See also hydrus.read_T_Level, sim.compute_metrics, sim.run_plant.
global fid_log
if isempty(fid_log); fid_log = 1; end

filepath = fullfile(work_dir, 'BALANCE.OUT');

if ~exist(filepath, 'file')
    error('Archivo no encontrado: %s', filepath);
end

% Leer archivo completo
opts = detectImportOptions(filepath, 'FileType', 'text');
opts.Delimiter = {' ', '\t'};
opts.ConsecutiveDelimitersRule = 'join';
opts.LeadingDelimitersRule = 'ignore';

% Leer como tabla
try
    ws = warning('off', 'MATLAB:table:ModifiedAndSavedVarnames');
    T = readtable(filepath, opts);
    warning(ws);
    
    % Identificar columnas (pueden variar según configuración)
    balance = struct();
    
    % Columna 1: Time
    if width(T) >= 1
        balance.time = T{:, 1};
    end
    
    % Columnas típicas de BALANCE.OUT:
    % Time | Area | W-volume | vTop | vRoot | vBot | Sum | ... (versión básica)
    % O con tasas: Time | vTopR | vRootR | vBotR | vTop | vRoot | vBot | WatVolume | Sum
    
    % Detectar por nombres de columnas o número
    col_names = T.Properties.VariableNames;
    
    % Buscar columnas clave
    if any(contains(col_names, 'vTop', 'IgnoreCase', true))
        idx = find(contains(col_names, 'vTop', 'IgnoreCase', true), 1);
        balance.vTop = T{:, idx};
    end
    
    if any(contains(col_names, 'vRoot', 'IgnoreCase', true))
        idx = find(contains(col_names, 'vRoot', 'IgnoreCase', true), 1);
        balance.vRoot = T{:, idx};
    end
    
    if any(contains(col_names, 'vBot', 'IgnoreCase', true))
        idx = find(contains(col_names, 'vBot', 'IgnoreCase', true), 1);
        balance.vBot = T{:, idx};
    end
    
    if any(contains(col_names, 'Volume', 'IgnoreCase', true))
        idx = find(contains(col_names, 'Volume', 'IgnoreCase', true), 1);
        balance.WatVolume = T{:, idx};
    end
    
    % Si no encuentra por nombre, usar posiciones típicas
    if width(T) >= 8 && ~isfield(balance, 'vTop')
        balance.vTopR = T{:, 2};   % Tasa
        balance.vRootR = T{:, 3};
        balance.vBotR = T{:, 4};
        balance.vTop = T{:, 5};    % Acumulado
        balance.vRoot = T{:, 6};
        balance.vBot = T{:, 7};
        balance.WatVolume = T{:, 8};
        if width(T) >= 9
            balance.Sum = T{:, 9};
        end
    end
    
    fprintf(fid_log, '✓ BALANCE.OUT leído: %d pasos temporales\n', length(balance.time));

catch ME
    error('Error leyendo BALANCE.OUT: %s', ME.message);
end

% Cierre del balance de agua, que la lectura por tabla de arriba no captura:
% Balance.out no es una tabla sino bloques por instante, y las lineas de cierre
% solo aparecen desde el segundo bloque (el primero no tiene con que comparar).
%   .WatBalT     error absoluto del balance por paso [cm]
%   .WatBalR     el mismo error en % del flujo acumulado
%   .*_end       valor del ultimo paso, que es el cierre del dia
% Se exponen para poder comprobar el criterio de cierre desde el pipeline en vez
% de leyendo el fichero a mano. Ojo: el error relativo se infla en dias de flujo
% bajo, porque su denominador es el flujo acumulado; el criterio que se sostiene
% es el absoluto (ver la verificacion de la plataforma).
txt = fileread(filepath);
balance.WatBalT = local_scan_balance(txt, 'WatBalT');
balance.WatBalR = local_scan_balance(txt, 'WatBalR');
balance.WatBalT_end = local_last_or_nan(balance.WatBalT);
balance.WatBalR_end = local_last_or_nan(balance.WatBalR);

end


function v = local_scan_balance(txt, clave)
%LOCAL_SCAN_BALANCE Extrae la columna numerica de las lineas "<clave> [u] valor".
tok = regexp(txt, [clave '\s+\[[^\]]*\]\s+(\S+)'], 'tokens');
if isempty(tok)
    v = [];
else
    v = cellfun(@(c) str2double(c{1}), tok(:));
end
end


function x = local_last_or_nan(v)
if isempty(v); x = NaN; else; x = v(end); end
end
