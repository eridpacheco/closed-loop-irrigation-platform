function [Zr, Zr_day] = root_depth(Cf, tvec, timebase)
% ROOT_DEPTH  Effective rooting depth Zr [cm] on the simulation time axis.
%
%   [Zr, Zr_day] = fao.root_depth(Cf, tvec, timebase)
%
% FAO-56 operational logic, by growth stage:
%  - initial_days:     Zr = Zr_min, constant
%  - development_days: Zr grows linearly from Zr_min to Zr_max
%  - mid_days:         Zr = Zr_max, constant
%  - late_days:        Zr = Zr_max, constant
%
% Inputs:
%   Cf        FAO-56 struct, with Cf.crop.stage and Cf.crop.Zr_min_m/Zr_max_m
%   tvec      datetime vector of the time steps (cl.t)
%   timebase  "hour" or "day" (default "day")
%
% Outputs:
%   Zr      rooting depth on the tvec axis [cm], same length as tvec
%   Zr_day  daily rooting depth over the whole cycle [cm], sum of the stage
%           lengths, useful for plotting and for indexing by day
%
% Notes:
%  - FAO-56 works in metres; the conversion to cm here matches HYDRUS.
%  - On the hourly timebase Zr is interpolated linearly on a fractional day
%    index, so it varies smoothly WITHIN the day and not only at midnight.
%  - tvec is assumed to start on the planting day and to cover exactly
%    initial + development + mid + late days. A daily tvec of another length is
%    trimmed or padded with a warning.
%  - Zr_max below Zr_min is swapped, with a warning.
%
%   See also fao.kcb_curve, sim.compute_crop_curves, cfg.config_crop.

% ------------------ 0) Comprobaciones y setup ------------------
assert(~isempty(tvec), 'root_depth: tvec no puede estar vacío.');
if nargin < 3
    timebase = "day";
end
timebase = string(timebase);

L = [Cf.crop.stage.initial_days, Cf.crop.stage.development_days, ...
     Cf.crop.stage.mid_days, Cf.crop.stage.late_days];
Dtot = sum(L);
assert(all(L >= 0) && Dtot > 0, 'Duraciones de etapas inválidas.');

% Punto de referencia diario: día de inicio de simulación (siembra)
day0 = dateshift(tvec(1), 'start', 'day');

% ------------------ 1) Parámetros de Zr (cm) -------------------
Zmin = Cf.crop.Zr_min_m * 100;          % m -> cm
Zmax = Cf.crop.Zr_max_m * 100;          % m -> cm
% Defensa: asegúrate de Zmax>=Zmin
if Zmax < Zmin
    warning('root_depth: Zr_max < Zr_min; se intercambian valores.');
    tmp = Zmax; Zmax = Zmin; Zmin = tmp;
end

% ------------------ 2) Construir Zr diario (Zr_day) -------------
% Índices diarios por etapa (1-based)
i_des = (L(1)+1) : (L(1)+L(2));
i_med = (L(1)+L(2)+1) : (L(1)+L(2)+L(3));
i_fin = (L(1)+L(2)+L(3)+1) : Dtot;

% Inicializa todo a Zmin
Zr_day = ones(Dtot,1) * Zmin;

% Desarrollo: crecimiento lineal Zmin -> Zmax a lo largo de L_des días.
% Si development_days==0 (caso raro), salta el crecimiento.
if ~isempty(i_des)
    % linspace con número de puntos = nº de días de la etapa de desarrollo
    Zr_day(i_des) = linspace(Zmin, Zmax, numel(i_des));
end

% Medio y fin: Zmax constante
if ~isempty(i_med), Zr_day(i_med) = Zmax; end
if ~isempty(i_fin), Zr_day(i_fin) = Zmax; end

% ------------------ 3) Expandir a la base temporal de tvec ------
if timebase == "hour"
    % Interpolación lineal para obtener transición suave intra-día
    % durante la etapa de desarrollo.
    frac_idx = days(tvec - day0) + 1;                  % índice fraccionario 1-based
    frac_idx = max(1, min(frac_idx, Dtot));             % acotar al rango válido
    Zr = interp1((1:Dtot)', Zr_day, frac_idx, 'linear');
else
    % Base diaria: asumimos tvec cubre exactamente Dtot días (o lo acotamos)
    if numel(tvec) ~= Dtot
        % Si hay desfase, recorta/replica con seguridad
        warning('root_depth: tvec diario (%d) difiere de Dtot (%d); se ajusta por corte.', numel(tvec), Dtot);
        n = min(numel(tvec), Dtot);
        Zr = Zr_day(1:n);
        if numel(tvec) > Dtot
            Zr = [Zr; repmat(Zr_day(end), numel(tvec)-Dtot, 1)];
        end
    else
        Zr = Zr_day;
    end
end

% (Opcional) garantiza columna
Zr = Zr(:);
Zr_day = Zr_day(:);
end
