%% T1_MODELOS_MEDICION
%  Measurement models of the virtual sensors on a synthetic profile, and the
%  window model against a reference implementation kept as a fixture
%  (fixture_window_sensors.m). No HYDRUS.
%
%  Checks: the window average of a linear profile is its value at the centre;
%  the point model interpolates between nodes and needs no range; a pressure
%  probe reads the pressure-head matrix and defaults to the point model; a
%  pressure probe without that matrix reads NaN; a point outside the profile
%  reads NaN; unknown Type or Model is an error. Finally, on 50 random 24-hour
%  profiles over the case's HYDRUS mesh, the default sensors give exactly what
%  the reference implementation gives.

t1_root = fileparts(fileparts(mfilename('fullpath')));
addpath(t1_root);
global fid_log %#ok<GVMIS>
fid_log = 1;

z  = -(0:0.5:50)';                         % nodos cada 0,5 cm, negativos hacia abajo
nt = 3;
theta = repmat(0.10 + 0.004*(-z), 1, nt);  % lineal en profundidad
theta(:,2) = theta(:,2) + 0.01;            % cada hora distinta
h = repmat(-100 + 2*(-z), 1, nt);          % lineal: -100 cm en superficie

Cs = struct();
Cs.sensors = struct('ID', {"W12", "P12", "Q12", "Hw12", "Fuera"}, ...
    'Depth_cm', {12, 12.25, 12, 12, 80}, 'Range_cm', {4, [], 4, 4, []}, ...
    'Type', {[], "h", "theta", "h", "theta"}, ...
    'Model', {[], [], "point", "window", "point"});
s = hydrus.calc_virtual_sensors(Cs, theta, z, h);

assert(max(abs(s(1).values - (theta(1,:) + 0.004*12))) < 1e-12, 'sim_riego:test', ...
    'La media en ventana de un perfil lineal no es su valor en el centro.');
assert(max(abs(s(2).values - (-100 + 2*12.25))) < 1e-12, 'sim_riego:test', ...
    'La sonda de presion puntual no interpola h entre nodos.');
assert(max(abs(s(3).values - (theta(1,:) + 0.004*12))) < 1e-12, 'sim_riego:test', ...
    'El modelo puntual sobre theta no da el valor del nodo.');
assert(max(abs(s(4).values - (-100 + 2*12))) < 1e-12, 'sim_riego:test', ...
    'La ventana sobre h no da la media de un perfil lineal.');
assert(all(isnan(s(5).values)), 'sim_riego:test', 'Un punto fuera del perfil no da NaN.');

s2 = hydrus.calc_virtual_sensors(Cs, theta, z);          % sin matriz de h
assert(all(isnan(s2(2).values)) && all(isnan(s2(4).values)), 'sim_riego:test', ...
    'Una sonda de presion sin matriz de h no da NaN.');
assert(isequal(s2(1).values, s(1).values), 'sim_riego:test', ...
    'Las sondas de theta dependen de que llegue h.');

local_espera_error(@() hydrus.calc_virtual_sensors(local_con(Cs, 1, 'Type', "psi"), theta, z, h));
local_espera_error(@() hydrus.calc_virtual_sensors(local_con(Cs, 1, 'Model', "gauss"), theta, z, h));

% --- rama window frente a la implementacion de referencia (fixture_window_sensors.m),
% con las sondas por defecto, sobre perfiles sinteticos en la malla de HYDRUS del
% caso (261 nodos: 0,2 cm hasta 10 cm, 0,5 cm hasta 30 cm, 1 cm hasta 200 cm)
addpath(fileparts(mfilename('fullpath')));
zm = -[0:0.2:10, 10.5:0.5:30, 31:1:200]';
assert(numel(zm) == 261, 'sim_riego:test', 'La malla sintetica no tiene 261 nodos.');
Cd = cfg.config_sensores(struct());
rng(1);
n_perf = 50;
for k = 1:n_perf
    th = 0.10 + 0.25*rand(numel(zm), 24);          % 24 horas, valores entre 0,10 y 0,35
    a = fixture_window_sensors(Cd, th, zm);
    b = hydrus.calc_virtual_sensors(Cd, th, zm);
    assert(isequaln({a.values}, {b.values}) && isequal({a.ID}, {b.ID}), 'sim_riego:test', ...
        'Perfil %d: la rama window no reproduce la implementacion de referencia bit a bit.', k);
end
fprintf('t1_modelos_medicion: PASA (%d perfiles sinteticos de 24 h identicos bit a bit)\n', n_perf);


function Cs = local_con(Cs, i, campo, valor)
Cs.sensors(i).(campo) = valor;
end

function local_espera_error(f)
try
    f();
catch err
    assert(strcmp(err.identifier, 'sim_riego:sensores'), 'sim_riego:test', ...
        'Error con identificador inesperado: %s', err.identifier);
    return;
end
error('sim_riego:test', 'Se esperaba un error sim_riego:sensores.');
end
