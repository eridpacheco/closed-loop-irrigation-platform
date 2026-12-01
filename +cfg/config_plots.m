function Cs = config_plots(Cs)
%CONFIG_PLOTS  Figure flags and the depths drawn in the profile figures.
%
%   Cs = cfg.config_plots(Cs)
%
%   Sets Cs.plots.z_theta_cm, the depths drawn in the theta(t) and h(t)
%   figures, Cs.plots.depth_sensors_cm, the depths of the virtual sensors drawn
%   in their figure (the sensor the observer reads is always drawn), the master
%   switch Cs.plots.enabled and one flag per figure. The flags are read by
%   plots.generate_all, where a flag that is absent counts as enabled.
%
%   See also plots.generate_all, cfg.config.

%% Profundidades para graficos
Cs.plots.z_theta_cm = [-5, -10, -15, -20, -25];         % Profundidades para grafico theta(t) y h(t) [cm]
Cs.plots.depth_sensors_cm = [5, 10, 15, 20, 25];        % Sondas dibujadas en la figura de sensores [cm]

%% Banderas de graficos (true = generar, false = omitir)
Cs.plots.enabled = true;                   % Interruptor maestro (false = no genera ningun grafico)
Cs.plots.fig_depletions = true;           % Fig 1: Agotamientos Dr y De
Cs.plots.fig_surface_reserve = true;      % Fig 2: Reserva capa superficial Rsl
Cs.plots.fig_root_reserve = true;         % Fig 3: Reserva zona radicular R
Cs.plots.fig_et_components = true;        % Fig 4: Componentes ET horario
Cs.plots.fig_crop_params = true;          % Fig 5: Parametros del cultivo (Kcb, Zr, h)
Cs.plots.fig_theta_h_hourly = true;       % Fig 6: theta(t) y h(t) resolucion horaria
Cs.plots.fig_theta_profiles = true;       % Fig 7: Perfiles theta(z) interactivos
Cs.plots.fig_water_inputs = true;         % Fig 8: Precipitacion y riego horario
Cs.plots.fig_virtual_sensors = true;      % Fig 11: Sensores virtuales

end
