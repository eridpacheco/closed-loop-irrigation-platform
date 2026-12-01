function varargout = compare_runs(dir_a, dir_b, brazo_a, brazo_b)
%COMPARE_RUNS  Compares two archived runs field by field.
%
%   compare_runs(dir_a, dir_b)
%   compare_runs(ce_dir_a, ce_dir_b, arm_a, arm_b)
%   e = compare_runs(...)
%
%   With an output it also returns the tally it prints, so that a driver can
%   act on it: e.n numeric fields compared, e.iguales identical, e.distintos
%   different, e.peor the largest difference and e.campo_peor where it is.
%
%   Loads results_complete.mat from each folder and walks the whole structure,
%   comparing everything numeric at ZERO tolerance. Tables and timetables (the
%   climate, cl.daily and cl.hourly) are walked too: same variables and rows,
%   the row times of a timetable as one field, each numeric variable as a field. It exists to show that a
%   behaviour-preserving refactor changed no result: if the two runs share a
%   configuration, any non-zero difference is a regression.
%
%   With four arguments it compares ONE ARM of two control-effect measurements
%   instead: results/control_effect_<id>/control_effect.mat from each folder,
%   the arm named arm_a in the first against the one named arm_b in the second
%   (arm_b defaults to arm_a). measure_control_effect.m does not write
%   results_complete.mat, so this is how one of its arms is shown to reproduce.
%   Only the fields of the FIRST arm are walked, so pass the archived run first:
%   fields added to the metrics later then exist only in the second and are
%   not reported as differences.
%
%   Metadata fields that change between runs by construction - the run
%   identifier, the paths, the decision time a controller records
%   (t_decision_s) and, for an arm, its runtime, both wall-clock - are
%   skipped. A field whose container changes type between the two runs (a
%   cell or a struct in one, anything else in the other) counts as a
%   difference: skipping it would hide every number inside it.
%
%   See also utils.compare_results, sim.finalize, measure_control_effect.

if nargin >= 3
    if nargin < 4; brazo_b = brazo_a; end
    A = struct('brazo', local_brazo(dir_a, brazo_a));
    B = struct('brazo', local_brazo(dir_b, brazo_b));
    % runtime y t_decision_s son tiempo de reloj: cambian en cada corrida.
    ignorar = {'run_id', 'run_dir', 'meta', 'runtime', 't_decision_s'};
else
    A = load(fullfile(dir_a, 'results_complete.mat'));
    B = load(fullfile(dir_b, 'results_complete.mat'));
    % t_decision_s es tiempo de reloj del controlador con prevision (results.plan).
    ignorar = {'run_id', 'run_dir', 'meta', 't_decision_s'};
end

fa = fieldnames(A); fb = fieldnames(B);
assert(isequal(sort(fa), sort(fb)), 'Los .mat no tienen las mismas variables');

estado = struct('n', 0, 'iguales', 0, 'distintos', 0, 'peor', 0, 'campo_peor', "");
for i = 1:numel(fa)
    estado = local_walk(A.(fa{i}), B.(fa{i}), fa{i}, ignorar, estado);
end

fprintf('\n================ COMPARACION ================\n');
fprintf('  campos numericos comparados : %d\n', estado.n);
fprintf('  identicos bit a bit         : %d\n', estado.iguales);
fprintf('  distintos                   : %d\n', estado.distintos);
if estado.distintos > 0
    fprintf('  mayor diferencia            : %.6e  (%s)\n', estado.peor, estado.campo_peor);
    fprintf('  >>> HAY REGRESION\n');
else
    fprintf('  >>> IDENTICAS: el refactor no cambio ningun resultado\n');
end
fprintf('=============================================\n');

if nargout > 0; varargout{1} = estado; end

end


function estado = local_walk(a, b, ruta, ignorar, estado)
%LOCAL_WALK Recorre structs/celdas y compara las hojas numericas.

nombre = regexp(ruta, '[^.]+$', 'match', 'once');
if any(strcmp(nombre, ignorar)); return; end

if (isstruct(a) || iscell(a) || istable(a) || istimetable(a) || isnumeric(a) || islogical(a)) && ...
        ~(isstruct(a) && isstruct(b)) && ~(iscell(a) && iscell(b)) && ...
        ~(istable(a) && istable(b)) && ~(istimetable(a) && istimetable(b)) && ...
        ~((isnumeric(a) || islogical(a)) && (isnumeric(b) || islogical(b)))
    % Cambio de contenedor: lo que habia dentro ya no se puede comparar.
    estado.n = estado.n + 1;
    estado = local_marcar(estado, ruta, Inf); return;
end

if isstruct(a) && isstruct(b)
    if numel(a) ~= numel(b)
        estado = local_marcar(estado, ruta, Inf); return;
    end
    f = fieldnames(a);
    for j = 1:numel(a)
        for i = 1:numel(f)
            if ~isfield(b(j), f{i}); estado = local_marcar(estado, ruta, Inf); continue; end
            estado = local_walk(a(j).(f{i}), b(j).(f{i}), [ruta '.' f{i}], ignorar, estado);
        end
    end

elseif (istable(a) && istable(b)) || (istimetable(a) && istimetable(b))
    % Tablas (el clima, cl.daily y cl.hourly, son timetables): mismas
    % variables y mismas filas; los instantes de un timetable cuentan como un
    % campo, y cada variable se recorre como un campo mas.
    va = a.Properties.VariableNames;
    if ~isequal(va, b.Properties.VariableNames) || height(a) ~= height(b)
        estado.n = estado.n + 1;
        estado = local_marcar(estado, ruta, Inf); return;
    end
    if istimetable(a)
        estado.n = estado.n + 1;
        if isequaln(a.Properties.RowTimes, b.Properties.RowTimes)
            estado.iguales = estado.iguales + 1;
        else
            estado = local_marcar(estado, [ruta '.RowTimes'], Inf);
        end
    end
    for i = 1:numel(va)
        estado = local_walk(a.(va{i}), b.(va{i}), [ruta '.' va{i}], ignorar, estado);
    end

elseif iscell(a) && iscell(b)
    if numel(a) ~= numel(b); estado = local_marcar(estado, ruta, Inf); return; end
    for i = 1:numel(a)
        estado = local_walk(a{i}, b{i}, sprintf('%s{%d}', ruta, i), ignorar, estado);
    end

elseif isnumeric(a) || islogical(a)
    estado.n = estado.n + 1;
    if ~isequal(size(a), size(b))
        estado = local_marcar(estado, ruta, Inf); return;
    end
    % isequaln trata NaN==NaN como igual, que es lo que queremos: los NaN de
    % relleno deben seguir donde estaban.
    if isequaln(a, b)
        estado.iguales = estado.iguales + 1;
    else
        d = max(abs(double(a(:)) - double(b(:))), [], 'omitnan');
        if isempty(d); d = Inf; end
        estado = local_marcar(estado, ruta, d);
    end
end
% Strings, char y datetime sueltos no se comparan: no son resultados numericos
% (los instantes de un timetable si, arriba).

end


function S = local_brazo(ce_dir, nombre)
%LOCAL_BRAZO Las metricas del brazo `nombre` de un control_effect.mat.
d = load(fullfile(ce_dir, 'control_effect.mat'));
M = d.control_effect.metricas;
nom = cellfun(@(x) string(x.nombre), M);
i = find(nom == string(nombre));
assert(numel(i) == 1, 'compare_runs:brazo', ...
    'El brazo "%s" aparece %d veces en %s. Brazos: %s', nombre, numel(i), ...
    ce_dir, strjoin(nom, ' | '));
S = M{i};
end


function estado = local_marcar(estado, ruta, d)
estado.distintos = estado.distintos + 1;
if d > estado.peor
    estado.peor = d;
    estado.campo_peor = string(ruta);
end
fprintf('  DIFIERE %-50s  max|d| = %.6e\n', ruta, d);
end
