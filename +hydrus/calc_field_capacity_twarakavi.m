function [theta_fc, h_fc] = calc_field_capacity_twarakavi(theta_r, theta_s, alpha, n, Ks, l, q_fc, form)
% CALC_FIELD_CAPACITY_TWARAKAVI  theta_FC by the flux-based definition.
%
%   [theta_fc, h_fc] = hydrus.calc_field_capacity_twarakavi(theta_r, ...
%       theta_s, alpha, n, Ks, l, q_fc)
%   [theta_fc, h_fc] = hydrus.calc_field_capacity_twarakavi(..., form)
%
% Field capacity defined by the drainage flux rather than by a fixed pressure
% head: the water content at which a draining profile under unit gradient
% loses water at a negligible flux q_fc, so that the flux equals the
% van Genuchten-Mualem conductivity K(Se). Reference: Twarakavi, Sakai and
% Simunek (2009), Water Resour. Res. 45, W10410, Section 4.4.
%
% Two forms of that definition:
%
%   "eq5" (default)  the definition itself, Eq. 5 of Twarakavi et al. (2009),
%                       q_fc = Ks Se^l [1 - (1 - Se^(1/m))^m]^2,  m = 1 - 1/n,
%                    solved for Se by bisection on (0, 1). It uses the same
%                    conductivity function as HYDRUS, alpha excepted (alpha
%                    enters only through h_fc). Twarakavi et al. restrict it to
%                    uniform soils; for layered profiles or preferential flow
%                    it points to a numerical drainage simulation instead.
%   "eq7"            the empirical regression of Twarakavi et al. for q_fc = 0.01 cm/day,
%                       Se = n^(-0.60 (2 + log10(Ks))),  Ks in cm/day,
%                    which needs no root finding and no l. The authors built it
%                    to estimate field capacity straight from van Genuchten
%                    parameters, e.g. those predicted from texture by a
%                    pedotransfer function, and report an error below 0.04 in
%                    theta_fc. It is Eq. 6 of Twarakavi et al. with q_fc = 0.01, so it
%                    refuses any other q_fc.
%
% Inputs:
%   theta_r  residual water content [cm3/cm3]
%   theta_s  saturated water content [cm3/cm3]
%   alpha    van Genuchten alpha [1/cm]
%   n        van Genuchten n [-]
%   Ks       saturated hydraulic conductivity [cm/day]
%   l        Mualem pore-connectivity parameter [-] (not used by "eq7")
%   q_fc     negligible drainage flux [cm/day]; Twarakavi et al. recommend
%            0.01 cm/day
%   form     "eq5" or "eq7"; default "eq5"
%
% Outputs:
%   theta_fc  water content at field capacity [cm3/cm3]
%   h_fc      the matching pressure head [cm], from the inverse van Genuchten
%             curve; computed only when asked for
%
% Selected with Cf.fc_method = "twarakavi" (Eq. 5) or "twarakavi_eq7" in
% cfg.config_fao, with q_fc from Cf.q_fc_cm_d.
%
%   See also hydrus.calc_field_capacity_vg, cfg.config_fao.

if nargin < 8 || isempty(form)
    form = "eq5";
end
m = 1 - 1/n;

switch string(form)
    case "eq5"
        % Conductividad VGM relativa a Ks en funcion de Se (Ec. 5 de Twarakavi et al.)
        K = @(Se) Ks .* Se.^l .* (1 - (1 - Se.^(1/m)).^m).^2;
        lo = 0;  hi = 1;
        % K(0) = 0 < q_fc < K(1) = Ks: la raiz existe en (0, 1)
        if ~(Ks > q_fc && q_fc > 0)
            error('calc_field_capacity_twarakavi:q_fc', ...
                'q_fc (%g cm/dia) debe estar en (0, Ks = %g cm/dia).', q_fc, Ks);
        end
        % Biseccion hasta que el intervalo en Se no se pueda partir mas
        for it = 1:200
            mid = (lo + hi)/2;
            if mid <= lo || mid >= hi, break; end
            if K(mid) < q_fc
                lo = mid;
            else
                hi = mid;
            end
        end
        S_fc = (lo + hi)/2;
        % K no es monotona para cualquier l: comprobar que la raiz es buena
        if abs(K(S_fc) - q_fc) > 1e-6 * q_fc
            error('calc_field_capacity_twarakavi:raiz', ...
                'La biseccion no converge: K(Se) = %g frente a q_fc = %g (l = %g).', ...
                K(S_fc), q_fc, l);
        end
    case "eq7"
        if q_fc ~= 0.01
            error('calc_field_capacity_twarakavi:eq7', ...
                'La Ec. 7 solo vale para q_fc = 0.01 cm/dia; vale %g.', q_fc);
        end
        S_fc = n^(-0.60 * (2 + log10(Ks)));
    otherwise
        error('calc_field_capacity_twarakavi:form', ...
            'form no reconocido: "%s". Opciones: "eq5", "eq7".', form);
end

% Contenido volumetrico a capacidad de campo
theta_fc = theta_r + (theta_s - theta_r) * S_fc;

% h_fc correspondiente (inversa de van Genuchten)
if nargout > 1
    h_fc = -1/alpha * (S_fc^(-1/m) - 1)^(1/n);
end

end
