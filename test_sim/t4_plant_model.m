%% T4_PLANT_MODEL
%  The plant-model slot is selected by configuration: cfg.config sets
%  Cs.plant_model = "fao56" by default, accepts it as a name-value option, and
%  refuses an unknown name before day 1, so that a misspelt model is not found
%  out after the spin-up. No HYDRUS.

t4_root = fileparts(fileparts(mfilename('fullpath')));
addpath(t4_root);
args = {"sevilla_bioalverde", "lechuga", "01-04-2022", "pulse"};

Cs = cfg.config(args{:});
assert(Cs.plant_model == "fao56", 'sim_riego:test', ...
    't4a: el modelo de planta por defecto es "%s", no "fao56".', Cs.plant_model);

Cs = cfg.config(args{:}, "plant_model", "fao56");
assert(Cs.plant_model == "fao56", 'sim_riego:test', 't4b: la opcion plant_model no se aplica.');

rechazado = false;
try
    cfg.config(args{:}, "plant_model", "no_existe");
catch err
    rechazado = strcmp(err.identifier, 'sim_riego:config');
    assert(rechazado, 'sim_riego:test', ...
        't4c: el rechazo llega con otro identificador: %s (%s).', err.identifier, err.message);
end
assert(rechazado, 'sim_riego:test', 't4c: cfg.config acepto un modelo de planta desconocido.');

fprintf('t4_plant_model: PASA (por defecto fao56, opcion aplicada, nombre desconocido rechazado)\n');
