function [cl, n_days] = load_and_prepare_climate(Cs, Cf)
%LOAD_AND_PREPARE_CLIMATE  Loads the climate series and settles the season length.
%
%   [cl, n_days] = sim.load_and_prepare_climate(Cs, Cf)
%
%   Calls clima.load_timeseries and then decides how many days are actually
%   simulated. The base is the full crop cycle, which cl.daily always covers so
%   that fao.kcb_curve can index it; test mode caps it at Cs.test_mode.days and
%   custom forcing at cl.n_sim_days. The result is the smallest applicable
%   limit.
%
%   With the custom controller it asserts that the prescribed irrigation
%   vectors cover n_days, rather than letting the loop run into an index error
%   partway through a season.
%
%   With a forecast controller (control.usa_prevision) it also loads the
%   TIGGE archive into cl.forecast, unless the controller runs on the oracle
%   (control.fuente_prevision), which reads the observed series instead. The
%   coverage check lives in the loader and aborts here, before anything is
%   simulated; the window length and the source of the daily extremes are
%   checked here too.
%
%   See also clima.load_timeseries, clima.load_forecast_tigge,
%   sim.compute_crop_curves.

global fid_log
logf = @(varargin) fprintf(fid_log, varargin{:});

logf('\n[2] Cargando datos climáticos...\n');

cl = clima.load_timeseries(Cs, Cf);

% Jerarquia para determinar n_days (numero de dias simulados):
%   Base:     ciclo completo del cultivo (Dtot dias), cubierto por cl.daily
%   Limite 1: test_mode.days   (si test_mode.enabled = true)
%   Limite 2: cl.n_sim_days    (si forcing_mode = "custom")
% El valor final es el minimo de todos los limites aplicables.
n_days = height(cl.daily);

% En modo test, cl.daily cubre Dtot (ciclo completo) para kcb_curve,
% pero solo se simulan test_mode.days días.
if isfield(Cs, 'test_mode') && isfield(Cs.test_mode, 'enabled') && Cs.test_mode.enabled
    n_days = min(Cs.test_mode.days, n_days);
end

% En modo custom forcing, limitar a los dias del vector
if isfield(cl, 'n_sim_days')
    n_days = min(cl.n_sim_days, n_days);
end

% Validacion: los vectores del controlador custom deben cubrir n_days
if lower(string(Cs.controlador.tipo)) == "custom"
    if Cs.controlador.custom.resolution == "daily"
        n_ctrl = length(Cs.controlador.custom.riego_mm);
    else
        n_ctrl = size(Cs.controlador.custom.riego_mm, 1);
    end
    assert(n_ctrl >= n_days, ...
        'sim_riego:dim_mismatch', ...
        ['El controlador custom tiene %d dias definidos pero se intentan ' ...
         'simular %d dias. Ajuste los vectores en config_controlador.m ' ...
         'o reduzca el numero de dias.'], n_ctrl, n_days);
end

logf('   ✓ Periodo: %s → %s\n', ...
    datestr(cl.daily.Time(1)), datestr(cl.daily.Time(min(n_days, height(cl.daily)))));
logf('   ✓ Duración: %d días\n', n_days);
logf('   ✓ Datos horarios: %d horas (%d días × 24)\n', ...
    height(cl.hourly), n_days);

% Previsiones: solo si el controlador las usa. La cobertura la valida el
% cargador, que aborta aqui, antes de simular nada. Con el oraculo no se lee
% el archivo: sim.prepare_daily_forcing monta la ventana con la serie observada.
if control.usa_prevision(Cs)
    Hc = Cs.controlador.horizonte_dias;
    assert(isnumeric(Hc) && isscalar(Hc) && Hc >= 1 && Hc == round(Hc), ...
        'sim_riego:controlador', ...
        'horizonte_dias debe ser un entero mayor o igual que 1; vale %s.', mat2str(Hc));
    if control.fuente_prevision(Cs) == "oraculo"
        logf('   ✓ Previsiones: ORACULO, la serie observada servida como prevision perfecta\n');
    else
        % cfg.config solo resuelve la ruta bajo "tigge": si la fuente se cambio
        % despues, llega vacia y el cargador diria que no existe un fichero sin
        % nombre.
        assert(strlength(string(Cs.controlador.fichero_prevision)) > 0, 'sim_riego:controlador', ...
            ['fichero_prevision esta vacio. cfg.config lo resuelve solo cuando ' ...
             'fuente_prevision vale "tigge" al configurar; si se cambio despues, ' ...
             'indique la ruta del CSV de previsiones.']);
        cl.forecast = clima.load_forecast_tigge(Cs.controlador.fichero_prevision, ...
                                                cl.daily.Time(1:n_days), ...
                                                Cs.controlador.miembro);
        assert(Hc <= cl.forecast.H_max, 'sim_riego:controlador', ...
            ['horizonte_dias = %d pide mas dias de los que trae el archivo de ' ...
             'previsiones (%d).'], Hc, cl.forecast.H_max);
        % El cargador deja NaN en un tramo sin datos. Una lluvia NaN atravesaria
        % el modelo interno y pararia lejos, con un mensaje que no apunta aqui.
        % Solo cuentan los tramos que la ventana puede pedir.
        huecos = ~isfinite(cl.forecast.P_mm(:, 1:Hc)) | ~isfinite(cl.forecast.ET0_mm(:, 1:Hc)) | ...
                 ~isfinite(cl.forecast.u2(:, 1:Hc))   | ~isfinite(cl.forecast.RHmin(:, 1:Hc));
        if any(huecos, 'all')
            [i_h, j_h] = find(huecos, 1);
            error('sim_riego:controlador', ...
                ['El archivo de previsiones tiene %d tramo(s) sin datos dentro de la ' ...
                 'ventana de %d dias (primero: emision %s, tramo %d).'], ...
                nnz(huecos), Hc, string(cl.forecast.fecha(i_h), 'dd-MMM-yyyy'), j_h);
        end
        % La humedad minima prevista sale de la temperatura maxima diaria, y las
        % instantaneas no capturan el pico de la tarde: la RHmin saldria inflada
        % y la ET0 sesgada a la baja, las dos empujando a regar de menos.
        assert(cl.forecast.fuente_extremas == "tigge_6h", 'sim_riego:controlador', ...
            ['El controlador con prevision necesita las extremas de 6 h ' ...
             '(tigge_extremes_AAAA.csv); el archivo solo trae instantaneas.']);
        logf('   ✓ Previsiones: %d emisiones, miembro %d, extremas de %s\n', ...
            numel(cl.forecast.fecha), cl.forecast.miembro, cl.forecast.fuente_extremas);
    end
end

end
