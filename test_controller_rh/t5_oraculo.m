%% T5 - El oraculo sirve exactamente lo que la planta vera
%
%  El brazo oraculo (Cs.controlador.fuente_prevision = "oraculo") acota el valor
%  de la informacion de prevision. La diferencia con el brazo TIGGE solo se lee
%  asi si el oraculo es perfecto EN LO QUE EL CONTROLADOR CONSUME. Se comprueba
%  componente a componente, sin simular:
%
%    1. El tramo 1 de la ventana es el dia de hoy tal como lo ve la planta:
%       lluvia y ET0 iguales, bit a bit, a day.P_mm y day.ET0_k.
%    2. Con el u2 y la RHmin del oraculo, fao.kcb_climate_adjust devuelve el Kcb
%       y el Kcmax de la planta (crop_curves) en TODA la ventana, y fao.calc_fc
%       su cobertura, llamados dia a dia como los llama el controlador.
%    3. Dos emisiones consecutivas dicen lo mismo del mismo dia: una prevision
%       perfecta no se revisa. Caza un error de indice en la ventana.
%    4. Bajo "tigge" la ventana SI difiere de la observada.
%    5. Con el oraculo no se carga el archivo; un valor desconocido de
%       fuente_prevision es un error.
%
%  Clima real y temporada entera a proposito: no se simula nada, y con
%  test_mode las series sinteticas constantes harian trivial la prueba 3.
%
%  Ejecutar desde la raiz:  run('test_controller_rh/t5_oraculo')

root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
global fid_log %#ok<GVMIS>
log_tmp = [tempname '.log'];
fid_log = fopen(log_tmp, 'w');

opts = {"forcing_mode", "climate", "feedback_mode", "open_loop"};
[Cs, Ch, Cf0] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "forecast_rh", opts{:});
Cs.controlador.fuente_prevision = "oraculo";

[cl, n_days] = sim.load_and_prepare_climate(Cs, Cf0);
assert(~isfield(cl, 'forecast'), 't5(5): con el oraculo no deberia cargarse el archivo TIGGE.');
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf0, Ch, cl, n_days);
state             = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);

W = cell(n_days, 1);
n_comp = 0;
for k = 1:n_days
    [d, ~] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
    f  = d.ctx.forecast;
    fe = d.ctx.feno;

    % 1. el tramo 1 es el dia de la planta
    assert(isequal(f.P_mm(1), d.P_mm) && isequal(f.ET0_mm(1), d.ET0_k), ...
        ['t5(1): dia %d: el tramo 1 del oraculo no es el dia de la planta ' ...
         '(P %.6g frente a %.6g, ET0 %.6g frente a %.6g).'], ...
        k, f.P_mm(1), d.P_mm, f.ET0_mm(1), d.ET0_k);

    % 2. Kcb, Kcmax y fc de la planta en toda la ventana
    for j = 1:f.H
        dd = k + j - 1;
        [Kcb_o, Kcmax_o] = fao.kcb_climate_adjust(fe.Kcb_tab(j), fe.h_m(j), ...
            f.u2(j), f.RHmin(j), fe.aplicar_ec70(j));
        fc_o = fao.calc_fc(Kcb_o, Kcmax_o, fe.h_m(j), 'dry');
        assert(isequal(Kcb_o, crop_curves.Kcb_day(dd)) && ...
               isequal(Kcmax_o, crop_curves.Kcmax_day(dd)) && ...
               isequal(fc_o, crop_curves.fc_vec(dd)), ...
            ['t5(2): emision %d, dia %d: el oraculo no reproduce la planta ' ...
             '(Kcb %.17g/%.17g, Kcmax %.17g/%.17g, fc %.17g/%.17g).'], k, dd, ...
            Kcb_o, crop_curves.Kcb_day(dd), Kcmax_o, crop_curves.Kcmax_day(dd), ...
            fc_o, crop_curves.fc_vec(dd));
        n_comp = n_comp + 1;
    end
    W{k} = [f.P_mm(:), f.ET0_mm(:), f.u2(:), f.RHmin(:)];
end
fprintf('(1) tramo 1 = dia de la planta, bit a bit, en los %d dias\n', n_days);
fprintf('(2) Kcb, Kcmax y fc de la planta reproducidos en %d pares emision-dia\n', n_comp);

% 3. una prevision perfecta no se revisa
for k = 1:n_days-1
    m = min(size(W{k}, 1) - 1, size(W{k+1}, 1));
    assert(isequal(W{k}(2:m+1, :), W{k+1}(1:m, :)), ...
        't5(3): las emisiones %d y %d no coinciden sobre los mismos dias.', k, k+1);
end
fprintf('(3) emisiones consecutivas identicas sobre los mismos dias\n');

% 4. bajo "tigge" la ventana difiere
Cs_t = Cs;
Cs_t.controlador.fuente_prevision = "tigge";
Cs_t.controlador.fichero_prevision = fullfile(root, 'data', 'clima', 'sevilla_bioalverde', ...
                                              'tigge_ensemble_2022.csv');
[cl_t, ~] = sim.load_and_prepare_climate(Cs_t, Cf0);
n_dif = 0;
for k = 1:n_days
    [d, ~] = sim.prepare_daily_forcing(k, n_days, Cs_t, Ch, Cf, cl_t, crop_curves, state);
    f = d.ctx.forecast;
    n_dif = n_dif + ~isequal([f.P_mm(:), f.ET0_mm(:), f.u2(:), f.RHmin(:)], W{k});
end
fprintf('(4) bajo "tigge" la ventana difiere de la observada en %d de %d emisiones\n', n_dif, n_days);
assert(n_dif > 0, 't5(4): la ventana TIGGE es identica a la observada.');

% 5. un valor desconocido es un error
Cs_x = Cs;
Cs_x.controlador.fuente_prevision = "perfecta";
fallo = false;
try
    control.fuente_prevision(Cs_x);
catch err
    fallo = err.identifier == "sim_riego:controlador";
end
assert(fallo, 't5(5): fuente_prevision = "perfecta" deberia ser un error.');

fclose(fid_log);  fid_log = 1;
delete(log_tmp);
fprintf('\nT5 PASS: el oraculo sirve exactamente lo que la planta vera.\n');
