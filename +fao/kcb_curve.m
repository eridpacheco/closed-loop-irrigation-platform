function [Kcb_step, Kcb_tab_day, Kcb_day, Kcmax_day, h_day, meta] = kcb_curve(Cf, cl, timebase)
% KCB_CURVE  FAO-56 basal crop coefficient curve, with climate adjustment and Kcmax.
%
%   [Kcb_step, Kcb_tab_day, Kcb_day, Kcmax_day, h_day, meta] = ...
%       fao.kcb_curve(Cf, cl, timebase)
%
% Inputs:
%   Cf        FAO-56 configuration, with Cf.crop.stage, the tabulated Kcb
%             values and the crop heights h_min_m and h_max_m
%   cl        climate struct from clima.load_timeseries
%   timebase  "hour" or "day" (default "day"), the axis Kcb_step comes out on
%
% Outputs:
%   Kcb_step     adjusted Kcb on the timebase of cl.t (hours or days)
%   Kcb_tab_day  tabulated Kcb, unadjusted, per day (the FAO trapezoid)
%   Kcb_day      climate-adjusted Kcb per day
%   Kcmax_day    daily upper limit on Kc (FAO-56 Eq. 72)
%   h_day        daily crop height [m]
%   meta         struct with u2_day, RHmin_day, t_daily and the stage indices
%
% FAO-56 references:
% - Climatic adjustment of Kcb from u2, RHmin and h: Eq. 70 (Chapter 7)
% - Kcmax limit: Eq. 72  ->  Kcmax = max( 1.2 + adj , Kcb + 0.05 )
%   Both are computed by fao.kcb_climate_adjust, the one implementation of the
%   two equations. meta.aplicar_ec70 records on which days Eq. 70 applies.
% - Wind from z m down to 2 m: Eq. 47, the logarithmic profile (Chapter 3)
% - Building the daily Kcb across stages: Eq. 66 (Chapter 6)
%
% What the adjustment is applied to. Kcb_ini is never adjusted, as FAO-56
% prescribes; Kcb_mid and Kcb_end are, each only when its tabulated value
% reaches 0.45, which is the FAO-56 rule for both.
%
% VALIDITY DOMAIN. u2, RHmin and h are clipped to the ranges FAO-56 gives for
% this regression -- 1 to 6 m/s, 20 to 80 %, 0.1 to 10 m -- before the
% adjustment is computed (see fao.kcb_climate_adjust for where the ranges are
% stated). meta.n_recortes_ec70 counts how many days were clipped, and the
% count also goes to the run log.
%
% Where the climate variables come from, in order of preference. Wind: the
% hourly U10_ms series averaged to daily; failing that the daily maximum
% U10max_ms halved, an ad-hoc compensation that warns, since using the daily
% maximum overestimates Kcb; failing that a flat 2.0 m/s, the FAO-56 fallback.
% Minimum relative humidity: RHmin or RHmin_pct from the daily table, else a
% flat 45 %, the neutral value at which the adjustment vanishes.
%
% h_day is constant at h_min through the initial stage, rises linearly to h_max
% across development, and stays at h_max through the mid and late stages.
%
%   See also fao.kcb_climate_adjust, fao.calc_fc, fao.root_depth, sim.compute_crop_curves,
%   cfg.config_crop.

global fid_log
if isempty(fid_log); fid_log = 1; end

if nargin < 3
    timebase = "day";
end
timebase = string(timebase);

% ---------- 1) Eje temporal diario del ciclo ----------
L = [Cf.crop.stage.initial_days, Cf.crop.stage.development_days, ...
     Cf.crop.stage.mid_days, Cf.crop.stage.late_days];
Dtot = sum(L);
day0 = dateshift(cl.t(1),'start','day');
t_daily = (day0 + days(0:Dtot-1)).';

% Índices de cada etapa (útiles para aplicar reglas FAO)
i_ini  =        1 : L(1);
i_des  = (L(1)+1) : (L(1)+L(2));
i_mid  = (L(1)+L(2)+1) : (L(1)+L(2)+L(3));
i_late = (L(1)+L(2)+L(3)+1) : Dtot;

% ---------- 2) Kcb tabulado por etapas (trapezoide FAO) ----------
Kcb_ini = Cf.crop.Kcb_initial;
Kcb_mid = Cf.crop.Kcb_mid;
Kcb_end = Cf.crop.Kcb_end;

Kcb_tab_day = zeros(Dtot,1) + Kcb_ini;
if ~isempty(i_des)
    % desarrollo: lineal desde Kcb_ini a Kcb_mid (Eq. 66)
    Kcb_tab_day(i_des) = linspace(Kcb_ini, Kcb_mid, numel(i_des));
end
if ~isempty(i_mid),  Kcb_tab_day(i_mid)  = Kcb_mid; end
if ~isempty(i_late)
    % final: lineal desde Kcb_mid a Kcb_end (Eq. 66)
    Kcb_tab_day(i_late) = linspace(Kcb_mid, Kcb_end, numel(i_late));
end

% ---------- 3) Altura diaria h_day (m) ----------
% Crece linealmente h_min -> h_max a lo largo de la etapa de desarrollo,
% y se mantiene en h_max durante media y final.
hmin = Cf.crop.h_min_m;
hmax = Cf.crop.h_max_m;
h_day = zeros(Dtot,1) + hmin;
if ~isempty(i_des)
    h_day(i_des) = linspace(hmin, hmax, numel(i_des));
end
if ~isempty(i_mid),  h_day(i_mid)  = hmax; end
if ~isempty(i_late), h_day(i_late) = hmax; end

% ---------- 4) Variables climáticas diarias: RHmin y u2 ----------
% Emparejamos cl.daily con t_daily
Td = cl.daily;              % timetable con variables diarias
Td = Td(t_daily,:);         % reindexar al eje del cultivo

% A. HUMEDAD RELATIVA MÍNIMA (RHmin)
if any(strcmpi('RHmin', Td.Properties.VariableNames))
    RHmin_day = Td.RHmin;
elseif any(strcmpi('RHmin_pct', Td.Properties.VariableNames))
    RHmin_day = Td.RHmin_pct;
else
    RHmin_day = 45 + 0*t_daily;    % valor neutro recomendado
end

% B. VIENTO A 2 METROS (u2_day)
% Intentamos calcular la MEDIA diaria desde los datos horarios (mucho más preciso)
if isfield(cl, 'hourly') && any(strcmpi('U10_ms', cl.hourly.Properties.VariableNames))
    % 1. Extraer viento horario a 10m
    u10_hourly = cl.hourly.U10_ms;
    
    % 2. Convertir horario a 2m (Factor ~0.748)
    % Eq. 47 FAO: u2 = u10 * 4.87 / ln(67.8*10 - 5.42)
    factor_wind = 4.87 / log(67.8*10 - 5.42);
    u2_hourly = u10_hourly * factor_wind;
    
    % 3. Calcular promedio diario usando retime de timetable
    % Creamos timetable temporal solo con viento 2m
    TT_wind = timetable(cl.hourly.Time, u2_hourly, 'VariableNames',{'u2'});
    TT_daily_mean = retime(TT_wind, 'daily', 'mean');
    
    % 4. Alinear con t_daily (el eje del cultivo)
    % Aseguramos que cubra las fechas del cultivo reindexando
    TT_aligned = retime(TT_daily_mean, t_daily, 'fillwithmissing'); 
    
    u2_day = TT_aligned.u2;
    
    % Rellenar posibles NaNs (si faltan horas) con valor por defecto
    u2_day(isnan(u2_day)) = 2.0;

elseif any(strcmpi('U10max_ms', Td.Properties.VariableNames))
    % FALLBACK: Si no hay horario, usamos el diario (aunque sea Max)
    % ADVERTENCIA: Usar U10_max sobreestima el Kcb. Se intenta compensar al 50%
    warning('Usando Viento Máximo diario para Kcb. Esto puede sobreestimar ETc.');
    u10_max = Td.U10max_ms;
    factor_wind = 4.87 / log(67.8*10 - 5.42);
    % Supuesto SIN fuente: el viento medio del dia es la mitad del maximo. Esta rama
    % solo corre cuando el fichero de clima no trae viento horario; con el horario
    % (Open-Meteo) no se usa.
    u2_day = (u10_max * 0.5) * factor_wind; 
else
    u2_day = 2.0 + 0*t_daily;      % recomendación FAO si no hay datos
end

% ---------- 5) Ajuste climático de Kcb (Eq. 70) ----------
% adj = [0.04 (u2 - 2) - 0.004 (RHmin - 45)] * (h/3)^0.3
%
% DOMINIO DE VALIDEZ. FAO-56 acota los tres argumentos de esta regresion:
% 1 <= u2 <= 6 m/s, 20 % <= HRmin <= 80 % y 0,1 m <= h <= 10 m (ver la cabecera
% de fao.kcb_climate_adjust). Es una regresion empirica, y fuera del dominio en
% que se ajusto no dice nada. Cuantos dias se recortan es una propiedad del
% clima y del cultivo del caso: va al log de la corrida y a meta.n_recortes_ec70.
u2_ec70 = min(max(u2_day,    1),  6);
HR_ec70 = min(max(RHmin_day, 20), 80);
h_ec70  = min(max(h_day,     0.1), 10);

n_recortes = struct('u2',   nnz(u2_day    ~= u2_ec70), ...
                    'RHmin',nnz(RHmin_day ~= HR_ec70), ...
                    'h',    nnz(h_day     ~= h_ec70));

% Ec. 70 y Ec. 72 en UNA sola implementacion, fao.kcb_climate_adjust: dos copias
% de la misma regresion acabarian divergiendo. FAO-56 aplica el ajuste de Kcb
% solo en las etapas media y final, y solo cuando el valor tabulado alcanza 0,45
% -el texto de la Ec. 70 lo dice de Kcb med Y de Kcb fin-; Kcmax usa el ajuste
% todos los dias. Que dias aplican se guarda en meta.aplicar_ec70, para que quien
% necesite la regla la lea de aqui y no la copie.
aplicar = false(size(Kcb_tab_day));
if ~isempty(i_mid)  && Kcb_mid >= 0.45, aplicar(i_mid)  = true; end
if ~isempty(i_late) && Kcb_end >= 0.45, aplicar(i_late) = true; end
[Kcb_day, Kcmax_day] = fao.kcb_climate_adjust(Kcb_tab_day, h_day, u2_day, RHmin_day, aplicar);

% ---------- 7) Expandir a la base temporal de la simulación ----------
if timebase == "hour"
    day_of_step = dateshift(cl.t,'start','day');
    [~,loc] = ismember(day_of_step, t_daily);
    loc(loc<1)=1; loc(loc>numel(Kcb_day))=numel(Kcb_day);
    Kcb_step = Kcb_day(loc);
else
    % base diaria: ya coincide
    Kcb_step = Kcb_day;
end

% ---------- 8) Meta/trazabilidad ----------
meta = struct( ...
    't_daily', t_daily, ...
    'idx_ini', i_ini, 'idx_des', i_des, 'idx_mid', i_mid, 'idx_late', i_late, ...
    'u2_day', u2_day, 'RHmin_day', RHmin_day, ...
    'u2_ec70', u2_ec70, 'RHmin_ec70', HR_ec70, 'h_ec70', h_ec70, ...
    'n_recortes_ec70', n_recortes, ...
    'Kcb_tab_day', Kcb_tab_day, 'Kcb_adj_day', Kcb_day, ...
    'aplicar_ec70', aplicar);

% Cuántos días hubo que recortar al dominio de la Ec. 70. Va al log de la
% corrida y no a un warning: en una temporada de 210 días un aviso se pierde,
% y esto es una propiedad del clima del caso que conviene poder auditar después.
if n_recortes.u2 + n_recortes.RHmin + n_recortes.h > 0
    fprintf(fid_log, ['   Ec. 70: recortados al dominio de validez -> ' ...
        'u2 %d dias, HRmin %d dias, h %d dias (de %d)\n'], ...
        n_recortes.u2, n_recortes.RHmin, n_recortes.h, Dtot);
end

end
