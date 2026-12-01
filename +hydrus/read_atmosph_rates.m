function [Tp, Pin, tAtm] = read_atmosph_rates(dd)
% READ_ATMOSPH_RATES  Potential transpiration and surface input HYDRUS received, per record.
%   [Tp, Pin, tAtm] = hydrus.read_atmosph_rates(dd)
%
%   Reads ATMOSPH.IN in folder dd. Per atmospheric record:
%     Tp    column rRoot, potential transpiration rate [cm/d]
%     Pin   column Prec, rainfall AND drip irrigation [cm/d]
%     tAtm  end time of the record [d]; each rate holds over the interval
%           that PRECEDES tAtm
%
%   See also hydrus.write_ATMOSPH_IN, hydrus.split_uptake_deficit.

L  = readlines(fullfile(dd, 'ATMOSPH.IN'));
n  = sscanf(L(find(contains(L, 'MaxAL'), 1) + 1), '%d', 1);
i0 = find(contains(L, 'tAtm'), 1);
Tp = zeros(n, 1);   Pin = zeros(n, 1);   tAtm = zeros(n, 1);
for k = 1:n
    v = sscanf(L(i0+k), '%f');
    tAtm(k) = v(1);   Pin(k) = v(2);   Tp(k) = v(4);
end
end
