function report = compare_results(file_a, file_b, fields_to_check)
%COMPARE_RESULTS  Compares two results_complete.mat field by field.
%
%   report = utils.compare_results(file_a, file_b)
%   report = utils.compare_results(file_a, file_b, fields_to_check)
%
%   Loads `results` from each file and compares the requested fields, printing
%   and returning the maximum absolute and relative error of each. It is the
%   regression check behind any change that should NOT alter the numbers.
%
%   fields_to_check is a cell array of "a.b.c" paths inside results. Omitted,
%   it uses the baseline list: the forcing, the plant-model outputs and the
%   reference-plant coupling and actual ET.
%
%   Output:
%     report.max_abs    largest absolute error over all fields
%     report.max_rel    largest relative error over all fields
%     report.per_field  per-field errors
%     report.missing    paths absent from one of the two files
%
%   See also sim.finalize, sim.compute_metrics.

if nargin < 3 || isempty(fields_to_check)
    fields_to_check = { ...
        'forcing.ET0_mm', 'forcing.Prec_mm', 'forcing.Ie_mm', ...
        'forcing.T_pot_mm', 'forcing.E_pot_mm', ...
        'forcing.Kcb', 'forcing.Zr_cm', 'forcing.fc', ...
        'FAO56.R_mm', 'FAO56.Rsl_mm', ...
        'FAO56.T_actual_h', 'FAO56.E_actual_h', ...
        'FAO56.ETc_h', 'FAO56.DP_h', ...
        'FAO56.R_daily', 'FAO56.Dr_prev', 'FAO56.De_prev', ...
        'hydrus.coupling.Dr_mm', 'hydrus.coupling.De_mm', ...
        'hydrus.coupling.R_mm', 'hydrus.coupling.theta_mean', ...
        'hydrus.ET.E_act_h', 'hydrus.ET.T_act_h', 'hydrus.ET.ETc_act_h' ...
    };
end

A = load(file_a, 'results'); ra = A.results;
B = load(file_b, 'results'); rb = B.results;

report.max_abs = 0;
report.max_rel = 0;
report.per_field = struct();
report.missing = {};

fprintf('\n=== compare_results ===\n');
fprintf('A: %s\n', file_a);
fprintf('B: %s\n', file_b);
fprintf('%-40s %15s %15s\n', 'field', 'max_abs', 'max_rel');
fprintf('%s\n', repmat('-', 1, 72));

for i = 1:numel(fields_to_check)
    fp = fields_to_check{i};
    [va, oka] = local_get(ra, fp);
    [vb, okb] = local_get(rb, fp);
    if ~oka || ~okb
        report.missing{end+1} = fp;
        fprintf('%-40s %15s %15s\n', fp, '<missing>', '<missing>');
        continue;
    end
    if ~isequal(size(va), size(vb))
        report.missing{end+1} = sprintf('%s [size mismatch]', fp);
        fprintf('%-40s %15s %15s\n', fp, '<size mismatch>', '');
        continue;
    end
    diff_abs = abs(va - vb);
    abs_max = max(diff_abs(:));
    denom = max(abs(va(:)), abs(vb(:)));
    denom(denom == 0) = 1;
    rel_max = max(diff_abs(:) ./ denom);
    safe_field = strrep(fp, '.', '_');
    report.per_field.(safe_field) = struct('max_abs', abs_max, 'max_rel', rel_max);
    if abs_max > report.max_abs, report.max_abs = abs_max; end
    if rel_max > report.max_rel, report.max_rel = rel_max; end
    fprintf('%-40s %15.6e %15.6e\n', fp, abs_max, rel_max);
end

fprintf('%s\n', repmat('-', 1, 72));
fprintf('GLOBAL                                    max_abs=%.6e  max_rel=%.6e\n', ...
        report.max_abs, report.max_rel);
if ~isempty(report.missing)
    fprintf('\nCampos faltantes / mismatch:\n');
    for i = 1:numel(report.missing)
        fprintf('  - %s\n', report.missing{i});
    end
end
fprintf('=========================\n');

end

function [val, ok] = local_get(s, path)
parts = strsplit(path, '.');
val = s; ok = true;
for k = 1:numel(parts)
    if isstruct(val) && isfield(val, parts{k})
        val = val.(parts{k});
    else
        val = []; ok = false; return;
    end
end
end
