%% T1 - tau desde Ksat (AquaCrop 7.1, Ec. 3.7b)
%
%  Comprueba, sin simular, que:
%    1. el suelo del caso de referencia (sandy_clay_loam, Ksat = 31,44 cm/dia)
%       da tau = 0,0866 * 314,4^0,35 = 0,648;
%    2. un Ksat alto (arena, 712,8 cm/dia) queda acotado a 1, y Ksat = 0 da 0;
%    3. un Ksat negativo o no finito es un error;
%    4. cfg.config aplica la regla por defecto y deja la fuente en Cf.tau_fuente.
%
%  Ejecutar desde la raiz:  addpath(pwd); run('test_fao/t1_tau_ksat')

clear; clc;
global fid_log %#ok<GVMIS>
fid_log = 1;

% --- 1 y 2 -------------------------------------------------------------------------
assert(abs(fao.drainage_tau(31.44) - 0.0866 * 314.4^0.35) < 1e-12, 't1a: formula');
assert(abs(fao.drainage_tau(31.44) - 0.648) < 5e-4, 't1b: tau del caso = %.4f', fao.drainage_tau(31.44));
assert(fao.drainage_tau(712.8) == 1, 't1c: el Ksat de la arena deberia acotarse a 1');
assert(fao.drainage_tau(0) == 0, 't1d: Ksat = 0 deberia dar 0');
fprintf('(1-2) tau(31,44) = %.4f, tau(712,8) = 1, tau(0) = 0\n', fao.drainage_tau(31.44));

% --- 3 -----------------------------------------------------------------------------
for malo = {-1, NaN, Inf}
    try
        fao.drainage_tau(malo{1});
        error('t1e: Ksat = %g deberia ser un error', malo{1});
    catch err
        assert(err.identifier == "sim_riego:drainage_tau", 't1e: %s', err.message);
    end
end
fprintf('(3) Ksat negativo o no finito: error\n');

% --- 4 -----------------------------------------------------------------------------
[~, ~, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "pulse");
assert(Cf.tau_mode == "ksat" && abs(Cf.tau - fao.drainage_tau(Cf.soil.K_sat)) < 1e-15, ...
    't1f: cfg.config no aplico la regla por defecto');
assert(contains(string(Cf.tau_fuente), "3.7b"), 't1g: falta la fuente de tau');
fprintf('(4) cfg.config: tau = %.4f (%s)\n', Cf.tau, Cf.tau_fuente);

fprintf('\nT1 OK.\n');
