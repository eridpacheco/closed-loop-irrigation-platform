%% T1 - La banda de extraccion radicular sigue a Zr
%
%  Regresion de la extraccion radicular. La distribucion radicular llega al
%  solver por la columna Beta de PROFILE.DAT, la que HYDRUS lee con lRoot
%  desactivado. Con lRoot activo, HYDRUS usa su propia distribucion radicular
%  con la Zr que le llega por ATMOSPH.IN y no lee Beta; con esa configuracion
%  se midio la extraccion SOLO entre -0,2 y -19,5 cm durante toda una
%  temporada, fuera cual fuera la Zr configurada, y por que la banda quedo en
%  19,5 cm no esta establecido. Con la lechuga de abril, cuya Zr cruza esa
%  profundidad, unos dias la planta extraeria por DEBAJO de sus raices y otros
%  la franja inferior no extraeria.
%
%  Por eso la comprobacion es por los DOS lados: la extraccion debe llegar al
%  menos al 85 % de Zr y no debe pasar de Zr. Con la lechuga, cuya Zr empieza
%  por debajo de 19,5 cm, la primera condicion sola no detectaria el fallo.
%  Ademas, la columna Beta de PROFILE.DAT tiene que ser positiva exactamente en
%  los nodos por encima de Zr (los modelos de distribucion se anulan en Zr).
%
%  35 dias para que Zr pase de 19,5 cm (la lechuga de abril empieza a crecer en
%  el dia 21; con Zr_max = 0,30 m su Zr es 19,7 cm el dia 30 y 22,2 cm el dia
%  35): con Zr por debajo de esa profundidad no se ejercitaria la cota
%  inferior, y un fallo que truncara la banda en 19,5 cm pasaria la prueba. La
%  comprobacion de abajo falla si la Zr maxima de la prueba no pasa de 20,5 cm.
%
%  test_mode a proposito: el clima sintetico no invalida NADA aqui, porque lo
%  que se comprueba es que la distribucion radicular llegue al solver, y eso no
%  depende del tiempo que haga. Ninguna cifra de esta prueba es reportable.
%
%  Ejecutar desde la raiz del repositorio:  run('test_root_uptake/t1_banda_sigue_zr')

clear; clc;
global fid_log %#ok<GVMIS>

TOL_FRAC = 0.15;   % la banda debe llegar al 85 % de Zr, al menos
TOL_SUP  = 1e-6;   % y no pasar de Zr [cm]

[Cs, Ch, Cf] = cfg.config("sevilla_bioalverde","lechuga","01-04-2022","pulse", ...
                          "forcing_mode","climate","feedback_mode","hydrus_state", ...
                          "test_mode", true, "test_days", 35);

[run_id, run_dir, hydrus_work] = sim.setup_environment(Cs, Ch, Cf);
[cl, n_days]      = sim.load_and_prepare_climate(Cs, Cf);
[crop_curves, Cf] = sim.compute_crop_curves(Cs, Cf, Ch, cl, n_days);
results = sim.init_results(Cs, Ch, cl, n_days, run_id, crop_curves);
state   = sim.init_state(Cs, Ch, Cf, crop_curves, n_days);
state   = sim.run_spinup(Cs, Ch, Cf, cl, crop_curves, hydrus_work, state);

Zr_cm = nan(n_days,1);
for k = 1:n_days
    [day, state] = sim.prepare_daily_forcing(k, n_days, Cs, Ch, Cf, cl, crop_curves, state);
    Zr_cm(k) = day.Zr_k_cm;
    day = sim.run_controller(k, Cs, Cf, day, state);
    [day, state, results] = sim.run_plant(k, Cs, Ch, Cf, day, hydrus_work, state, results);
    assert(state.simulation_ok, 'HYDRUS fallo el dia %d', k);
    [state, results] = sim.run_sensing(k, Cs, day, state, results);
    [day, state, results] = sim.run_reserve_model(k, Cs, Cf, day, state, results); %#ok<ASGLU>
end
if fid_log > 2; fclose(fid_log); end; fid_log = 1;

fprintf('\n=== T1: la banda de extraccion sigue a Zr ===\n');
fprintf('%5s %10s %14s %12s %10s\n','dia','Zr[cm]','sink hasta','Beta > 0','veredicto');

fallos = 0;
for k = 1:n_days
    dd = fullfile(run_dir,'daily_outputs',sprintf('day_%03d',k));
    f  = fullfile(dd,'Nod_Inf.out');
    if ~isfile(f); continue; end
    nod = hydrus.read_Nod_Inf(f);
    z = nod.z(:);
    b = hydrus.read_profile_beta(dd, z);
    [~, it] = max(sum(abs(nod.sink),1));
    idx = find(abs(nod.sink(:,it)) > 1e-12);
    assert(~isempty(idx), ['Dia %d: extraccion nula en todo el perfil y en todo ' ...
        'el dia. Con lSink activo eso no puede pasar.'], k);
    z_hasta = abs(z(idx(end)));
    beta_bien = isequal(b > 0, abs(z) < Zr_cm(k) - TOL_SUP);
    ok = beta_bien && z_hasta >= (1 - TOL_FRAC) * Zr_cm(k) && z_hasta <= Zr_cm(k) + TOL_SUP;
    if ~ok; fallos = fallos + 1; end
    if ok; veredicto = "OK"; else; veredicto = "FALLA"; end
    fprintf('%5d %10.1f %14.1f %12d %10s\n', k, Zr_cm(k), -z_hasta, nnz(b > 0), veredicto);
end

assert(max(Zr_cm) > 19.5 + 1, ['La prueba no llega a una Zr mayor que 19,5 cm ' ...
    '(maxima %.1f cm): no ejercita el caso que la motiva.'], max(Zr_cm));
assert(fallos == 0, ['sim_riego:raices -- la extraccion no sigue a la zona ' ...
    'radicular en %d de %d dias. Comprobar que hydrus.write_PROFILE_DAT recibe ' ...
    'root_data y escribe la columna Beta, y que Ch.selector_in.A.lRoot sigue en false.'], ...
    fallos, n_days);

fprintf('\nT1 OK: la extraccion alcanza la zona radicular configurada y no pasa de ella.\n');
fprintf('Corrida: %s\n', run_dir);
