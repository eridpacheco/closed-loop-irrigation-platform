function t1_continuidad()
%T1_CONTINUIDAD  Continuidad del clima horario.
%
%  El bucle diario lee el clima horario por numero de fila, asi que
%  clima.load_timeseries exige una ventana exacta: de la siembra a la
%  medianoche del ultimo dia, pasos de 1 h, sin duplicados, y sin vacios en la
%  ET0 ni en la lluvia. Esta prueba fija que:
%    1. el fichero real de Sevilla pasa, con las 75*24+1 horas de la temporada;
%    2. una hora que falta, una hora repetida o un fichero que no llega al final
%       de la temporada paran la carga con el identificador sim_riego:clima;
%    3. un vacio en la ET0 o en la lluvia la para;
%    4. un vacio en la temperatura solo avisa.
%
%  No simula: copia un tramo del CSV real a una carpeta temporal, lo estropea
%  de una manera cada vez y apunta Cs.paths.root_dir a esa carpeta.
%
%  Ejecutar desde la raiz:  addpath(pwd); run('test_clima/t1_continuidad')
%  (es una funcion y no un script porque usa funciones anidadas)

global fid_log %#ok<GVMIS>
fid_log = 1;
raiz = fileparts(fileparts(mfilename('fullpath')));
addpath(raiz);

[Cs, ~, Cf] = cfg.config("sevilla_bioalverde", "lechuga", "01-04-2022", "pulse");
n_esperado = 75*24 + 1;

% --- tramo del CSV real ----------------------------------------------------------
L = readlines(fullfile(raiz, 'data', 'clima', 'sevilla_bioalverde', ...
                       'historico_horario_20220101_20241231.csv'));
L = L(strlength(L) > 0 | (1:numel(L))' < 10);          % sin lineas vacias al final
i_hdr  = find(startsWith(L, "time,"), 1);
cab    = L(1:i_hdr);
datos  = L(i_hdr+1:end);
datos  = datos(strlength(datos) > 0);
t_fila = extractBefore(datos, ",");
sel    = t_fila >= "2022-03-31T00:00" & t_fila <= "2022-06-16T23:00";
datos  = datos(sel);  t_fila = t_fila(sel);
cols   = split(cab(end), ",");
i_et0  = find(cols == "et0_fao_evapotranspiration");
i_tmp  = find(cols == "temperature_2m");
assert(~isempty(i_et0) && ~isempty(i_tmp), 'El CSV no tiene las columnas esperadas.');

tmp = tempname;
c = onCleanup(@() rmdir(tmp, 's'));
Cs.paths.root_dir = tmp;
Cs.crop.location  = "sitio_prueba";
carpeta = fullfile(tmp, 'data', 'clima', 'sitio_prueba');
mkdir(carpeta);

    function cl = cargar(filas)
        writelines([cab; filas], fullfile(carpeta, 'historico_horario_prueba.csv'));
        cl = clima.load_timeseries(Cs, Cf);
    end

    function falla(filas, que)
        try
            cargar(filas);
        catch err
            assert(err.identifier == "sim_riego:clima", ...
                '%s: fallo con otro identificador (%s): %s', que, err.identifier, err.message);
            fprintf('  ok, %s: %s\n', que, err.message);
            return;
        end
        error('%s: la carga deberia haber fallado y no fallo.', que);
    end

    function f = vaciar(filas, t, col)
        f = filas;
        j = find(t_fila == t, 1);
        campos = split(f(j), ",");
        campos(col) = "";
        f(j) = join(campos, ",");
    end

% --- 1. el fichero intacto pasa ---------------------------------------------------
cl = cargar(datos);
assert(height(cl.hourly) == n_esperado, 'Se esperaban %d horas y hay %d.', ...
       n_esperado, height(cl.hourly));
fprintf('(1) intacto: %d horas\n', height(cl.hourly));

% --- 2. huecos, duplicados y cobertura --------------------------------------------
fprintf('(2)\n');
falla(datos(t_fila ~= "2022-05-01T10:00"), 'hora que falta');
j = find(t_fila == "2022-05-01T10:00");
falla([datos(1:j); datos(j:end)], 'hora repetida');
falla(datos(t_fila <= "2022-06-14T23:00"), 'fichero corto');

% --- 3. vacios en ET0 y lluvia ------------------------------------------------------
fprintf('(3)\n');
falla(vaciar(datos, "2022-05-01T10:00", i_et0), 'ET0 vacia');
i_pre = find(cols == "precipitation");
if ~isempty(i_pre)
    falla(vaciar(datos, "2022-05-01T10:00", i_pre), 'lluvia vacia');
end

% --- 4. un vacio en la temperatura solo avisa ---------------------------------------
lastwarn('');
cl = cargar(vaciar(datos, "2022-05-01T10:00", i_tmp));
[~, id] = lastwarn;
assert(height(cl.hourly) == n_esperado && id == "sim_riego:clima", ...
       'Un vacio en la temperatura deberia avisar (sim_riego:clima) sin parar la carga.');
fprintf('(4) temperatura vacia: aviso, carga completa\n');

fprintf('\nT1 OK.\n');
end
