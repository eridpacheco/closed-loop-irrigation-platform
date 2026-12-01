function L = control_metrics_table(M, ambito, con_rango)
%CONTROL_METRICS_TABLE  The two tables of control metrics, one row per run or arm.
%
%   L = utils.control_metrics_table(M)
%   L = utils.control_metrics_table(M, ambito)
%   L = utils.control_metrics_table(M, ambito, con_rango)
%
%   M is a cell array of metrics structs, each as sim.control_metrics returns
%   it plus the label nombre (an arm of control_effect.mat, or a run of
%   utils.tabulate_runs). Returns the lines of the two tables with their
%   legends, as a string column: water applied and events, drainage below the
%   root zone, actual transpiration, the transpiration deficit and its wet and
%   dry sides, days under stress and the error of the controlled variable;
%   then the efficiency ratios, days below the set-point, the passive
%   soft-sensor error and the flux through the column base. With con_rango
%   true (the default) the legend adds the range of that flux across the rows
%   against the range of the root-zone drainage, with its reading: the only
%   lines computed between rows. ambito names what the rows are in that
%   sentence: "configurations this season" by default, the arms of one
%   measurement. utils.tabulate_runs passes con_rango = false: a table of
%   archived runs computes nothing between runs and only defines drainBot.
%
%   It is the single composer behind utils.report_control_effect, which puts
%   the case header of a control-effect measurement above it, and
%   utils.tabulate_runs, which puts the identity of each archived run above
%   it, so that the two texts cannot drift apart. The wet and dry sides are
%   printed only when utils.deficit_split_readable allows it.
%
%   See also utils.report_control_effect, utils.tabulate_runs,
%   sim.control_metrics, utils.deficit_split_readable.

if nargin < 2 || strlength(string(ambito)) == 0; ambito = "configurations this season"; end
if nargin < 3 || isempty(con_rango); con_rango = true; end

L = strings(0,1);

enc = sprintf("%-22s %8s %7s %8s %8s %8s %8s %8s %8s %8s", ...
              "configuration", "irrig", "event", "drainRZ", "T_act", "defT", "defW", "defD", ...
              "d_str", "RMSEctl");
L(end+1) = enc;
L(end+1) = string(repmat('-', 1, strlength(enc)));
for i = 1:numel(M)
    S = M{i};
    L(end+1) = sprintf("%-22s %8.1f %7d %8.1f %8.1f %8.4f %8.4f %8.4f %8d %8.3f", ...
        S.nombre, S.riego_mm, S.n_eventos, S.DP_rz_mm, S.T_act_mm, ...
        S.deficit_T, local_reparto(S, 'deficit_humedo'), local_reparto(S, 'deficit_seco'), ...
        S.dias_estres, S.RMSE_ctrl); %#ok<AGROW>
end
L(end+1) = "";
L(end+1) = "  irrig/drainRZ/T_act in seasonal mm; drainRZ = water crossing the base";
L(end+1) = "  of the root zone; defT = 1 - T_act/T_pot;";
L(end+1) = "  defW/defD = defT split into the WET side of the Feddes curve (h above";
L(end+1) = "  POpt: too much water) and the DRY side (h below h3: too little), from";
L(end+1) = "  the hourly HYDRUS profiles (hydrus.split_uptake_deficit), scaled to";
L(end+1) = "  defT; NaN in an archive without the split, and in an arm whose";
L(end+1) = "  reconstruction closes more than 10 % away from T_Level.out or leaves";
L(end+1) = "  days out: a split that does not close is not to be read (the values";
L(end+1) = "  stay in the archive, fields deficit_humedo and deficit_seco).";
cierres = cellfun(@(S) local_campo(S, 'cierre_feddes'), M);
if any(isfinite(cierres))
    L(end+1) = sprintf("  Closure of that reconstruction against T_Level.out: %.3f-%.3f.", ...
                       min(cierres), max(cierres));
end
% Un dia sin salidas completas se salta en el reparto pero no en defT: si hay
% alguno, defW/defD cubren menos horas que defT, y eso tiene que verse aqui.
for i = 1:numel(M)
    if isfield(M{i}, 'saltados_feddes') && ~isempty(M{i}.saltados_feddes)
        L(end+1) = sprintf("  WARNING %s: %d day(s) left out of defW/defD for incomplete HYDRUS outputs: %s", ...
                           M{i}.nombre, numel(M{i}.saltados_feddes), mat2str(M{i}.saltados_feddes)); %#ok<AGROW>
    end
end
L(end+1) = "  d_str = days with T_act/T_pot < 0.99; RMSEctl = error [mm] of the";
L(end+1) = "  variable the controller consumes when deciding.";
L(end+1) = "";
L(end+1) = "  WARNING on RMSEctl: each mode irrigates differently, so each error is";
L(end+1) = "  measured on ITS OWN trajectory. This is not a controlled comparison of";
L(end+1) = "  reconstruction error; for that, evaluate the mappings passively on a";
L(end+1) = "  single trajectory (evaluate_sensor_estimator.m).";
L(end+1) = "";

enc2 = sprintf("%-22s %8s %8s %8s %8s %8s %8s", ...
               "configuration", "fracDrn", "ratioT", "irrig/T", "d<RAW", "RMSErec", "drainBot");
L(end+1) = enc2;
L(end+1) = string(repmat('-', 1, strlength(enc2)));
for i = 1:numel(M)
    S = M{i};
    L(end+1) = sprintf("%-22s %8.4f %8.4f %8.4f %8d %8.3f %8.2f", ...
        S.nombre, S.frac_drenaje, S.ratio_T, S.riego_por_T, ...
        S.dias_bajo_RAW, S.RMSE_rec, S.DP_mm); %#ok<AGROW>
end
L(end+1) = "";
L(end+1) = "  fracDrn = drainRZ/(irrig+rainfall); ratioT = T_act/(irrig+rainfall);";
L(end+1) = "  d<RAW = days with the reference reserve below the set-point (it measures";
L(end+1) = "  adherence to the model set-point, not crop damage: stress is given by";
L(end+1) = "  defD, lack of water, and defW, excess, in the table above);";
L(end+1) = "  RMSErec = sensor reconstruction error (passive, computed the same way in";
L(end+1) = "  every mode although only sensor_estimator feeds it back).";
L(end+1) = "";
% El poder discriminante del drenaje de fondo se REPORTA, no se afirma: depende
% del regimen. En una temporada corta con goteo el frente de mojado no llega a
% 2 m y sale plano; con lluvia abundante y 105 dias si responde, con retardo.
% Solo en el informe de una medida (con_rango): una tabla de corridas archivadas
% no calcula nada entre filas y se limita a definir la columna.
if con_rango
    rz  = cellfun(@(S) S.DP_rz_mm, M);
    fdo = cellfun(@(S) S.DP_mm,    M);
    L(end+1) = "  drainBot = flux through the BASE of the column (2 m). Range measured";
    L(end+1) = sprintf("  across %s: %.2f-%.2f mm (%.0f%% spread),", ...
                       ambito, min(fdo), max(fdo), 100*(max(fdo)-min(fdo))/min(fdo));
    L(end+1) = sprintf("  against %.1f-%.1f mm (%.0f%%) for drainage below the root zone. The", ...
                       min(rz), max(rz), 100*(max(rz)-min(rz))/min(rz));
    L(end+1) = "  flatter the base flux, the less it says about the controller: it mixes";
    L(end+1) = "  that effect with the draining of the deep profile and lags by weeks.";
else
    L(end+1) = "  drainBot = flux through the BASE of the column (2 m).";
end
L(end+1) = "";
L = L(:);

end


function v = local_campo(S, nombre)
%LOCAL_CAMPO  Un campo de las metricas, o NaN si el archivo no lo trae.
if isfield(S, nombre); v = S.(nombre); else; v = NaN; end
end

function v = local_reparto(S, nombre)
%LOCAL_REPARTO  Un lado del reparto del deficit, o NaN si no se debe leer: la
%   regla (cierre a mas del 10 % de T_Level.out, o dias fuera) vive en
%   utils.deficit_split_readable, la misma que aplica metrics.txt.
v = local_campo(S, nombre);
if ~utils.deficit_split_readable(S)
    v = NaN;
end
end
