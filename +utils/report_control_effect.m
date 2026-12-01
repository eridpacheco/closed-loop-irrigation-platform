function txt = report_control_effect(control_effect)
%REPORT_CONTROL_EFFECT  Writes the report of one control-effect measurement.
%
%   txt = utils.report_control_effect(control_effect)
%
%   control_effect is the struct that measure_control_effect.m archives in
%   results/control_effect_<id>/control_effect.mat. Because the report is
%   composed from that struct and not from loose variables, it can be redone
%   without repeating the simulations:
%
%       d = load('results/control_effect_<id>/control_effect.mat');
%       txt = utils.report_control_effect(d.control_effect);
%
%   That matters because the wording of a report changes - a badly qualified
%   caption gets corrected - while the numbers do not: a season costs minutes
%   per configuration, and there is no sense in running it again to rewrite a
%   table footnote. Keeping it in a single function also stops the script's
%   text and the regenerated text from drifting apart.
%
%   A run made in test mode is labelled a SMOKE RUN in the report, with its
%   numbers marked as not reportable.
%
%   The two tables and their legends are composed by
%   utils.control_metrics_table, shared with utils.tabulate_runs, which puts
%   archived runs side by side from their own folders; this function adds the
%   header of the measurement (case, coefficients, commit, days, rainfall).
%
%   See also measure_control_effect, utils.control_metrics_table,
%   utils.tabulate_runs, sim.control_metrics, sim.compute_metrics,
%   utils.deficit_split_readable.

caso    = control_effect.caso;
meta    = control_effect.calibration_meta;
M       = control_effect.metricas;
if isfield(control_effect, 'smoke')
    smoke = control_effect.smoke;
else
    smoke = false;
end

% El controlador del caso puede no ser el de todos los brazos: el tipo con que
% corrio cada brazo esta en su meta. Un archivo sin ese campo conserva la
% cabecera del caso.
ctrl = string(caso.controlador);
tipos = cellfun(@(S) local_tipo(S, ctrl), M);
if any(tipos ~= ctrl)
    ctrl = "set per arm (" + strjoin(unique(tipos, 'stable'), ", ") + ")";
end

L = strings(0,1);
L(end+1) = "Effect of feedback on control";
if isfield(control_effect, 'etiqueta')
    L(end+1) = sprintf("block: %s", control_effect.etiqueta);
end
L(end+1) = sprintf("case: %s | %s | sowing %s | controller %s", ...
                   caso.ubicacion, caso.cultivo, caso.siembra, ctrl);
L(end+1) = sprintf("coefficients calibrated on: %s", string(meta.season));
% Un archivo sin el campo git no registra el commit.
if isfield(control_effect, 'git')
    g = control_effect.git;
    if g.sucio; marca = " (UNCOMMITTED CHANGES in tracked files)"; else; marca = ""; end
    L(end+1) = sprintf("simulator commit: %s%s", g.commit, marca);
else
    L(end+1) = "simulator commit: not recorded in this archive";
end
if smoke
    L(end+1) = "SMOKE RUN (test_mode): synthetic weather, numbers NOT reportable";
end
L(end+1) = sprintf("days: %d", M{1}.n_dias);
L(end+1) = sprintf("rainfall: %.1f mm", M{1}.lluvia_mm);
L(end+1) = "";

% Las dos tablas y sus leyendas: el mismo compositor que utils.tabulate_runs,
% para que un informe y una tabla de corridas archivadas no se separen.
L = [L(:); utils.control_metrics_table(M)];

txt = char(strjoin(L, newline) + newline);

end


function t = local_tipo(S, por_defecto)
%LOCAL_TIPO  El controlador con que corrio el brazo, o el del caso si el archivo
%   no lo guarda.
if isfield(S, 'meta') && isfield(S.meta, 'controlador') && isfield(S.meta.controlador, 'tipo')
    t = string(S.meta.controlador.tipo);
else
    t = por_defecto;
end
end
