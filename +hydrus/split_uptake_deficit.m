function [H, D, meta] = split_uptake_deficit(run_dir, F, Cf)
% SPLIT_UPTAKE_DEFICIT  Transpiration deficit split into the wet and dry sides of Feddes, hour by hour.
%   [H, D, meta] = hydrus.split_uptake_deficit(run_dir, F, Cf)
%
%   From the HYDRUS profiles a run archived in results/<run>/daily_outputs/,
%   reconstructs each hour's root water uptake reduction and splits the lost
%   transpiration into the WET side of the Feddes curve (nodes with h above
%   POpt: too much water, lack of air) and the DRY side (h below h3: too
%   little water). Nothing is re-simulated.
%
%   Inputs:
%     run_dir  folder of the run
%     F        Ch.selector_in.G.Feddes the run used
%     Cf       FAO configuration, for theta_fc and theta_wp (relative reserve)
%
%   Outputs, one row per hour processed (column vectors, mm per hour unless noted):
%     H.dia, H.hora   day number and hour 1..24 (record i spans hour i-1 to i)
%     H.Tp            potential transpiration rate HYDRUS received [cm/d]
%     H.pot           potential transpiration of the hour
%     H.Ta            actual transpiration, from T_Level.out
%     H.real          actual deficit, pot - Ta
%     H.rec           deficit reconstructed with Feddes
%     H.hum, H.sec    the wet and the dry parts of H.rec (hum + sec = rec)
%     H.cap_h, H.cap_s  the same by layer, columns for meta.capas
%     H.Rrel          relative reserve R/TAW of the rooted zone at the start of the hour [-]
%     H.Pin_mm        surface input of the hour, rainfall plus drip
%     H.h_sup         mean head in the top 10 cm at the end of the hour [cm]
%     H.hum_z         depth range [cm] of rooted nodes wetter than POpt at the end of the hour
%   D.dia, D.Rrel0    per day: day number and R/TAW at midnight
%   meta.err_nodo     per checked hour, relative error node by node against the sink
%                     HYDRUS printed (see below)
%   meta.n_frontera   hours whose printed sink carries the NEXT record's rate
%   meta.saltados     days without complete outputs, or whose Beta column is all
%                     zero, not counted
%   meta.capas        layer limits [cm]
%
%   Method. Uptake is noncompensated (OmegaC = 1): the potential rate Tp is
%   spread with the normalized root distribution b(z) that HYDRUS reads (Beta
%   of PROFILE.DAT; manual Eq. 2.14-2.15) and each node keeps alpha(h)
%   (hydrus.feddes_alpha). Over one hour alpha is averaged between the profile
%   at its start and at its end.
%
%   Biases and checks. alpha is not linear in h, so the hourly average is
%   biased; the season total of H.rec against H.real (the "closure") measures
%   it. Its sign is not fixed by the method: measure it in each run rather
%   than assume it.
%   The closure does NOT validate the wet/dry split; the node-by-node check
%   does: every hour with Tp > r2L the sink HYDRUS printed at the end of the
%   hour must equal alpha(h) b Tp. At the print of hour 2 HYDRUS has been seen
%   to report the sink at the rate of the NEXT record (the ratio equals
%   Tp(i+1)/Tp(i)); hours that match the next rate are counted in
%   meta.n_frontera and kept out of the error. Why this happens is not
%   investigated. Node control volumes are not HYDRUS's finite-element
%   integration: small, no sign, covered by the same checks.
%
%   It explains the MODEL plant's deficit, not a real crop's. Days need the 25
%   hourly profiles Ch.selector_in.C.MPL = 24 prints and 24 records in
%   ATMOSPH.IN; others are skipped and listed in meta.saltados, and so are days
%   whose Beta column is all zero, where the solver does not see the root
%   distribution and the split cannot be computed. Callers must show
%   meta.saltados: a skipped day shortens the hours behind the split without
%   changing the deficit it is compared with.
%
%   See also analyze_root_uptake, hydrus.feddes_alpha.

dias  = dir(fullfile(run_dir, 'daily_outputs', 'day_*'));
capas = [0 -10 -20 -40 -Inf];   ncap = numel(capas) - 1;
N = numel(dias) * 24;
c1 = nan(N, 1);
H = struct('dia', c1, 'hora', c1, 'Tp', c1, 'pot', c1, 'Ta', c1, 'real', c1, ...
           'rec', c1, 'hum', c1, 'sec', c1, 'cap_h', nan(N, ncap), 'cap_s', nan(N, ncap), ...
           'Rrel', c1, 'Pin_mm', c1, 'h_sup', c1, 'hum_z', nan(N, 2));
D = struct('dia', nan(numel(dias), 1), 'Rrel0', nan(numel(dias), 1));
meta = struct('err_nodo', [], 'n_frontera', 0, 'saltados', [], 'capas', capas);

ih = 0;   jd = 0;
for id = 1:numel(dias)
    dd = fullfile(run_dir, 'daily_outputs', dias(id).name);
    d  = sscanf(dias(id).name, 'day_%d');
    if ~isfile(fullfile(dd,'Nod_Inf.out')) || ~isfile(fullfile(dd,'T_Level.out'))
        meta.saltados(end+1) = d;
        continue;
    end
    nod = hydrus.read_Nod_Inf(fullfile(dd, 'Nod_Inf.out'));
    [z, dz] = local_malla(nod);
    [Tp, Pin] = hydrus.read_atmosph_rates(dd);
    if numel(nod.t) ~= 25 || abs(nod.t(end) - 1) > 1e-6 || numel(Tp) ~= 24
        meta.saltados(end+1) = d;      % se esperaban t = 0 y uno por hora, y 24 registros
        continue;
    end
    b  = hydrus.read_profile_beta(dd, z);
    if ~any(b > 0)
        meta.saltados(end+1) = d;      % Beta nula: el solver no ve la distribucion
        continue;
    end
    w  = b .* dz;   w = w / sum(w);                     % Ec. 2.15 del manual
    bn = b / sum(b .* dz);
    tl = hydrus.read_T_Level(dd);
    zr  = b > 0;
    TAW = sum((Cf.theta_fc - Cf.theta_wp) * dz(zr)) * 10;
    for i = 1:24
        [fa0, fh0, fs0, ch0, cs0] = local_reduccion(nod.head(:,i),   w, z, capas, F, Tp(i));
        [fa1, fh1, fs1, ch1, cs1] = local_reduccion(nod.head(:,i+1), w, z, capas, F, Tp(i));
        pot = Tp(i) / 24 * 10;
        % Comprobacion nodo a nodo contra el sink impreso por HYDRUS (ver cabecera).
        if Tp(i) > F.r2L
            a_n   = hydrus.feddes_alpha(nod.head(:,i+1), F, Tp(i)) .* bn;
            S_hyd = abs(nod.sink(:,i+1));
            e_i   = sum(abs(S_hyd - a_n*Tp(i)) .* dz) / max(sum(S_hyd .* dz), eps);
            if e_i > 0.01 && i < 24 && ...
               sum(abs(S_hyd - a_n*Tp(i+1)) .* dz) / max(sum(S_hyd .* dz), eps) < 0.01
                meta.n_frontera = meta.n_frontera + 1;
            else
                meta.err_nodo(end+1) = e_i;
            end
        end
        hs = nod.head(:, i+1);
        hu = find(hs > F.POpt & b > 0);
        ih = ih + 1;
        H.dia(ih)  = d;              H.hora(ih) = i;
        H.Tp(ih)   = Tp(i);          H.pot(ih)  = pot;
        H.Ta(ih)   = tl.T_act_hourly(i);
        H.real(ih) = pot - tl.T_act_hourly(i);
        H.rec(ih)  = pot * (1 - 0.5*(fa0 + fa1));
        H.hum(ih)  = pot * 0.5*(fh0 + fh1);
        H.sec(ih)  = pot * 0.5*(fs0 + fs1);
        H.cap_h(ih,:) = pot * 0.5*(ch0 + ch1);
        H.cap_s(ih,:) = pot * 0.5*(cs0 + cs1);
        H.Rrel(ih)   = sum((nod.theta(zr,i) - Cf.theta_wp) .* dz(zr)) * 10 / TAW;
        H.Pin_mm(ih) = Pin(i) / 24 * 10;
        H.h_sup(ih)  = mean(hs(z > -10));
        if ~isempty(hu); H.hum_z(ih,:) = [z(hu(1)), z(hu(end))]; end
    end
    jd = jd + 1;
    D.dia(jd)   = d;
    D.Rrel0(jd) = sum((nod.theta(zr,1) - Cf.theta_wp) .* dz(zr)) * 10 / TAW;
end

for fn = string(fieldnames(H))'
    H.(fn) = H.(fn)(1:ih, :);
end
D.dia = D.dia(1:jd);   D.Rrel0 = D.Rrel0(1:jd);
end

function [z, dz] = local_malla(nod)
%LOCAL_MALLA Nodos y espesor del volumen de control de cada nodo [cm].
z  = nod.z(:);  n = numel(z);
dz = zeros(n,1);
dz(1)       = (z(1) - z(2))/2;
dz(end)     = (z(end-1) - z(end))/2;
dz(2:end-1) = (z(1:end-2) - z(3:end))/2;
dz = abs(dz);
end

function [fa, fh, fs, ch, cs] = local_reduccion(h, w, z, capas, F, Tp)
%LOCAL_REDUCCION Fraccion de la tasa potencial que se extrae (fa) y la que se
%   pierde por el lado humedo (fh, h > POpt) y por el seco (fs, h < h3), en
%   total y por capa. fh + fs = 1 - fa.
[a, h3] = hydrus.feddes_alpha(h, F, Tp);
p  = w .* (1 - a);
hu = h > F.POpt;   se = h < h3;
fa = sum(w .* a);  fh = sum(p(hu));  fs = sum(p(se));
nc = numel(capas) - 1;   ch = zeros(1,nc);   cs = zeros(1,nc);
for c = 1:nc
    m = z <= capas(c) & z > capas(c+1);
    ch(c) = sum(p(m & hu));   cs(c) = sum(p(m & se));
end
end
