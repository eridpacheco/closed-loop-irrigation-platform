%% atmosph_forcing.m -- How HYDRUS-1D applies the hourly ATMOSPH.IN records, reference run (read-only)
% Checks, day by day on the reference run of Section 5, the two rules of the
% HYDRUS-1D 4.17 manual that the paper cites for the temporal alignment of the
% forcing (Architecture section, unit conversion and temporal alignment):
%   (a) a time level of the solver falls on every record time tAtm (Sect. 7.4.2,
%       rule a: the numerical time discretisation coincides with the times of
%       the boundary conditions);
%   (b) the values of a record hold over the interval that precedes its time
%       (Table 12.9, tAtm): every time level of T_Level.out carries, as potential
%       fluxes, rTop = rSoil - Prec (Sect. 10, Table 10.3) and rRoot of the record
%       whose interval (tAtm_{k-1}, tAtm_k] contains it.
% T_Level.out prints time with 4 decimals, ATMOSPH.IN writes tAtm with 4
% decimals and SELECTOR.IN writes the print times TPrint with 5 significant
% digits, so the level at tAtm and the level at TPrint can print alike (at 2/24,
% 0.0833 and 0.08333). Printed times are therefore matched, in order, to the
% sorted breakpoints tAtm U TPrint they stand for. Scope: the reference run
% only. Writes atmosph_forcing.txt to results/materials_<id>/.
here = fileparts(mfilename('fullpath'));
addpath(here);
if ~exist('s5_id', 'var'); s5_id = ''; end
if ~exist('humo', 'var'); humo = false; end
B = section5_sources(s5_id, humo);
here = B.out;

days = dir(fullfile(B.ref, 'daily_outputs', 'day_*'));
days = days([days.isdir]);
assert(~isempty(days), 'atmosph_forcing:nodays', 'No day_NNN folder under %s', B.ref);
tol = 6e-5;                     % half a unit of the 4th decimal, plus margin
n = struct('days', 0, 'records', 0, 'missing', 0, 'rows', 0, 'bad_top', 0, ...
           'bad_root', 0, 'shared', 0);
for d = 1:numel(days)
    p = fullfile(days(d).folder, days(d).name);
    % ATMOSPH.IN: the records after the column header, up to 'end'
    L = splitlines(string(fileread(fullfile(p, 'ATMOSPH.IN'))));
    i0 = find(startsWith(strtrim(L), "tAtm"), 1);
    rec = zeros(0, 4);
    for i = i0+1:numel(L)
        if startsWith(lower(strtrim(L(i))), "end"); break; end
        v = sscanf(L(i), '%f');
        if numel(v) >= 4; rec(end+1, :) = v(1:4)'; end %#ok<SAGROW>
    end
    % SELECTOR.IN: the print times after 'TPrint'
    S = splitlines(string(fileread(fullfile(p, 'SELECTOR.IN'))));
    j0 = find(startsWith(strtrim(S), "TPrint"), 1);
    tp = [];
    for j = j0+1:numel(S)
        v = sscanf(S(j), '%f');
        if isempty(v) || ~isempty(regexp(S(j), '[A-DF-Za-df-z*]', 'once')); break; end
        tp = [tp; v(:)]; %#ok<AGROW>
    end
    br = unique([rec(:, 1); tp]);
    % T_Level.out: numeric rows (time, rTop, rRoot are the first three columns)
    T = splitlines(string(fileread(fullfile(p, 'T_Level.out'))));
    T = T(~cellfun(@isempty, regexp(cellstr(T), '^\s*-?\d[\d.]*\s+-?\d\.\d+E', 'once')));
    rows = zeros(numel(T), 3);
    for r = 1:numel(T)
        v = sscanf(T(r), '%f', 3);
        rows(r, :) = v';
    end
    used = false(size(br));
    for r = 1:size(rows, 1)
        c = find(abs(br - rows(r, 1)) < tol & ~used, 1);   % br is sorted: first = smallest
        if ~isempty(c)
            if nnz(abs(br - rows(r, 1)) < tol) > 1; n.shared = n.shared + 1; end
            used(c) = true;
            rows(r, 1) = br(c);
        end
    end
    n.days = n.days + 1;
    n.records = n.records + size(rec, 1);
    n.missing = n.missing + nnz(~ismember(rec(:, 1), rows(:, 1)));
    for r = 1:size(rows, 1)
        k = find(rows(r, 1) <= rec(:, 1) + 1e-12, 1);
        if isempty(k); continue; end
        n.rows = n.rows + 1;
        top = rec(k, 3) - rec(k, 2);                       % rSoil - Prec
        n.bad_top  = n.bad_top  + (abs(rows(r, 2) - top)       > 1e-4 * max(1, abs(top)));
        n.bad_root = n.bad_root + (abs(rows(r, 3) - rec(k, 4)) > 1e-4 * max(1, abs(rec(k, 4))));
    end
end

[~, ref_name] = fileparts(B.ref);
fid = fopen(fullfile(here, 'atmosph_forcing.txt'), 'w');
fprintf(fid, 'HOURLY FORCING AS HYDRUS-1D APPLIES IT: reference run %s of %s (commit %s); generated %s by atmosph_forcing.m\n', ...
    ref_name, B.id, B.short, char(datetime('now')));
fprintf(fid, 'Source: daily_outputs/day_NNN/{ATMOSPH.IN, SELECTOR.IN, T_Level.out}, every day read.\n');
fprintf(fid, 'Rules checked: manual 4.17, Table 12.9 (tAtm) and Sect. 7.4.2 (time control, rule a).\n\n');
fprintf(fid, 'days read                                             %6d\n', n.days);
fprintf(fid, 'ATMOSPH.IN records                                    %6d\n', n.records);
fprintf(fid, '  records with no solver time level on them           %6d\n', n.missing);
fprintf(fid, 'T_Level.out time levels checked                       %6d\n', n.rows);
fprintf(fid, '  rTop  differing from rSoil - Prec of its interval   %6d\n', n.bad_top);
fprintf(fid, '  rRoot differing from rRoot of its interval          %6d\n', n.bad_root);
fprintf(fid, '  levels whose printed time matches two breakpoints   %6d\n', n.shared);
fprintf(fid, '\nTolerance: relative 1e-4 (absolute below 1) on the fluxes; %g d on the printed times.\n', tol);
fclose(fid);  type(fullfile(here, 'atmosph_forcing.txt'));
assert(n.missing == 0 && n.bad_top == 0 && n.bad_root == 0, 'atmosph_forcing:rule', ...
    'The forcing does not follow the rules of the manual on %s; see atmosph_forcing.txt.', ref_name);
