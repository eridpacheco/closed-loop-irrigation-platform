function [ok, motivo] = deficit_split_readable(S)
%DEFICIT_SPLIT_READABLE  Whether the wet/dry split of a run or arm may be read.
%
%   [ok, motivo] = utils.deficit_split_readable(S)
%
%   S is a metrics struct with cierre_feddes and saltados_feddes
%   (sim.control_metrics, or an arm of control_effect.mat); a field that is
%   absent counts as NaN or empty. The rule, in one place for every reader:
%   the split is read only when the reconstruction of
%   hydrus.split_uptake_deficit closes within 10 % of the actual deficit and
%   left no day out. Otherwise ok is false and motivo says why, in words a
%   report can print. A split that does not close is not to be read; its
%   values stay in the archive.
%
%   See also sim.control_metrics, utils.report_control_effect, sim.compute_metrics.

c = NaN;
if isfield(S, 'cierre_feddes'); c = S.cierre_feddes; end
saltados = [];
if isfield(S, 'saltados_feddes'); saltados = S.saltados_feddes; end

razones = strings(0, 1);
if ~(abs(c - 1) <= 0.10)
    razones(end+1) = sprintf("closes at %.3f against T_Level.out, more than 10 %% away", c);
end
if ~isempty(saltados)
    razones(end+1) = sprintf("%d day(s) left out: %s", numel(saltados), mat2str(saltados));
end
ok = isempty(razones);
motivo = char(strjoin(razones, "; "));

end
