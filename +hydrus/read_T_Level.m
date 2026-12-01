function tl = read_T_Level(work_dir)
% READ_T_LEVEL  Reads T_Level.out and returns the day's actual hourly ET.
%
% Input:
%   work_dir  folder holding the HYDRUS output files
%
% Output:
%   tl - struct with:
%       .time            times [fractional days]
%       .vTop            actual surface flux rate [cm/day]
%       .vRoot           actual root uptake rate [cm/day]
%       .sum_vRoot       cumulative root uptake [cm]
%       .sum_Evap        cumulative evaporation [cm]
%       .sum_vBot        cumulative flux through the lower boundary [cm]
%                        (negative = downwards = deep drainage)
%       .sum_RunOff      cumulative surface runoff [cm]
%       .E_act_hourly    actual hourly evaporation [mm/h], 24x1
%       .T_act_hourly    actual hourly transpiration [mm/h], 24x1
%       .ETc_act_hourly  actual hourly ET [mm/h], 24x1
%
% Notes:
%   - The sum(vRoot) and sum(Evap) columns of T_Level.out are cumulative [cm].
%     They are interpolated onto the 24 hourly marks and differenced to give
%     mean rates per hour, then converted to mm/h.
%   - sum(Evap) separates evaporation from infiltration, unlike sum(vTop),
%     which mixes the two.
%
%   See also hydrus.read_BALANCE_OUT, sim.run_plant, sim.compute_metrics.

filepath = fullfile(work_dir, 'T_Level.out');
if ~exist(filepath, 'file')
    error('read_T_Level:fileNotFound', 'Archivo no encontrado: %s', filepath);
end

%% 1) Leer archivo completo como texto
fid = fopen(filepath, 'r');
raw = textscan(fid, '%s', 'Delimiter', '\n', 'Whitespace', '');
fclose(fid);
lines = raw{1};

%% 2) Localizar inicio de datos (primera línea con valor numérico al inicio)
data_start = 0;
for i = 1:length(lines)
    tokens = strsplit(strtrim(lines{i}));
    if ~isempty(tokens) && ~isempty(tokens{1})
        val = str2double(tokens{1});
        if ~isnan(val) && val >= 0 && val <= 1.0
            data_start = i;
            break;
        end
    end
end

if data_start == 0
    error('read_T_Level:parseError', 'No se encontraron datos numéricos en %s', filepath);
end

%% 3) Parsear filas de datos
%  Columnas: Time rTop rRoot vTop vRoot vBot sum(rTop) sum(rRoot)
%            sum(vTop) sum(vRoot) sum(vBot) hTop hRoot hBot
%            RunOff sum(RunOff) Volume sum(Infil) sum(Evap) TLevel
%            Cum(WTrans) SnowLayer
n_lines = length(lines);
% Preallocar (sobreestimar)
max_rows = n_lines - data_start + 1;
time_raw       = NaN(max_rows, 1);
sum_vRoot_raw  = NaN(max_rows, 1);
sum_Evap_raw   = NaN(max_rows, 1);
vTop_raw       = NaN(max_rows, 1);
vRoot_raw      = NaN(max_rows, 1);
sum_vBot_raw   = NaN(max_rows, 1);
sum_RunOff_raw = NaN(max_rows, 1);

row = 0;
for i = data_start:n_lines
    line = strtrim(lines{i});
    if isempty(line) || strcmpi(line, 'end')
        continue;
    end
    tokens = strsplit(line);
    n_tok = length(tokens);
    if n_tok < 19
        continue;  % línea incompleta o no-datos
    end
    
    t_val = str2double(tokens{1});
    if isnan(t_val)
        continue;
    end
    
    row = row + 1;
    time_raw(row)       = t_val;
    vTop_raw(row)       = str2double(tokens{4});
    vRoot_raw(row)      = str2double(tokens{5});
    sum_vRoot_raw(row)  = str2double(tokens{10});
    sum_vBot_raw(row)   = str2double(tokens{11});
    sum_RunOff_raw(row) = str2double(tokens{16});
    sum_Evap_raw(row)   = str2double(tokens{19});
end

% Recortar
time_raw       = time_raw(1:row);
vTop_raw       = vTop_raw(1:row);
vRoot_raw      = vRoot_raw(1:row);
sum_vRoot_raw  = sum_vRoot_raw(1:row);
sum_vBot_raw   = sum_vBot_raw(1:row);
sum_RunOff_raw = sum_RunOff_raw(1:row);
sum_Evap_raw   = sum_Evap_raw(1:row);

%% 4) Guardar datos crudos
tl.time       = time_raw;
tl.vTop       = vTop_raw;
tl.vRoot      = vRoot_raw;
tl.sum_vRoot  = sum_vRoot_raw;
tl.sum_Evap   = sum_Evap_raw;
tl.sum_vBot   = sum_vBot_raw;
tl.sum_RunOff = sum_RunOff_raw;

%% 5) Interpolar acumulados a marcas horarias y diferenciar
%  Marcas horarias: t = 1/24, 2/24, ..., 24/24 (fin de cada hora)
t_hourly = (1:24)' / 24;

% Interpolar acumulados a marcas horarias
%  Añadir t=0 con acumulado=0 para la primera diferencia
t_aug      = [0; time_raw];
svRoot_aug = [0; sum_vRoot_raw];
sEvap_aug  = [0; sum_Evap_raw];

% Eliminar tiempos duplicados (HYDRUS puede repetir un tiempo al cambiar
% condiciones de contorno). Se conserva el último registro de cada tiempo.
[t_aug, ia] = unique(t_aug, 'last');
svRoot_aug  = svRoot_aug(ia);
sEvap_aug   = sEvap_aug(ia);

svRoot_h = interp1(t_aug, svRoot_aug, t_hourly, 'linear', 'extrap');
sEvap_h  = interp1(t_aug, sEvap_aug,  t_hourly, 'linear', 'extrap');

% Diferenciar: incremento por hora [cm]
%  hora 1: acum(1/24) - acum(0)
%  hora h: acum(h/24) - acum((h-1)/24)
svRoot_h0 = [0; svRoot_h(1:end-1)];
sEvap_h0  = [0; sEvap_h(1:end-1)];

delta_T_cm = svRoot_h - svRoot_h0;  % transpiración real por hora [cm]
delta_E_cm = sEvap_h  - sEvap_h0;   % evaporación real por hora [cm]

% Convertir cm → mm (×10) ; resultado ya es "por hora" (periodo = 1h)
tl.T_act_hourly   = delta_T_cm * 10;     % [mm/h]
tl.E_act_hourly   = delta_E_cm * 10;     % [mm/h]
tl.ETc_act_hourly = tl.T_act_hourly + tl.E_act_hourly;  % [mm/h]

end
