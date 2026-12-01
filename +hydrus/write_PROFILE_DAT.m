function write_PROFILE_DAT(Ch, file_path, theta_fc_default, theta_init, conc_init, h_init, root_data)
% WRITE_PROFILE_DAT  Writes PROFILE.DAT for HYDRUS-1D, in PRESSURE HEAD [cm].
%
% Writes:
%   - the profile geometry (x)
%   - the initial state as pressure head h
%   - material, layer and the scaling factors, fixed
%   - temperature, constant
%   - the initial solute concentrations, inert while lChem is false
%   - the observation nodes, from Ch.profile_dat.observation_nodes_cm
%
% The file is used with InitCond = f in SELECTOR.IN, so that HYDRUS reads the
% second column as pressure head rather than water content.
%
% Usage:
%   hydrus.write_PROFILE_DAT(Ch, file_path, theta_fc_default)
%   hydrus.write_PROFILE_DAT(Ch, file_path, theta_fc_default, theta_init)
%   hydrus.write_PROFILE_DAT(Ch, file_path, theta_fc_default, theta_init, ...
%                            conc_init)
%   hydrus.write_PROFILE_DAT(Ch, file_path, theta_fc_default, theta_init, ...
%                            conc_init, h_init)
%   hydrus.write_PROFILE_DAT(Ch, file_path, theta_fc_default, theta_init, ...
%                            conc_init, h_init, root_data)
%
% Inputs:
%   Ch                HYDRUS configuration
%   file_path         full path of the PROFILE.DAT to write
%   theta_fc_default  field capacity used as the last-resort uniform profile;
%                     must be passed explicitly, from Cf.theta_fc
%   theta_init        [Nnodes x 1] initial water content [m3/m3], inverted to
%                     pressure head through the van Genuchten curve
%   conc_init         [Nnodes x NS] initial concentrations; inert here
%   h_init            [Nnodes x 1] initial pressure head [cm], written as given
%   root_data         root distribution for the Beta column, as taken by
%                     hydrus.root_beta (.z_nodes, .Zr, .model, .z_star_frac).
%                     OMITTING IT WRITES Beta = 0, WHICH MEANS NO ROOTS: pass
%                     it whenever root water uptake is on.
%
% With root growth off (lRoot = false), Beta is the column HYDRUS-1D reads for
% the root distribution; ROOTDIST.IN is not among its input files.
%
% The initial condition is resolved in this order: h_init when supplied, since
% it needs no conversion and loses nothing; then theta_init; then
% Ch.profile_dat.theta_init; and finally a uniform theta_fc_default. In the
% daily loop the first branch is the one that runs, carrying the previous day's
% heads straight through.
%
%   See also hydrus.prepare_next_day, hydrus.vg_theta_to_h, sim.run_plant.


    % ---------------- Parámetros de malla ----------------
    if nargin < 3 || isempty(theta_fc_default)
        error('write_PROFILE_DAT:theta_fc_default', ...
            'theta_fc_default debe pasarse explicitamente desde Cf.theta_fc.');
    end

    Nnodes = Ch.perfil.n_nodes;
    z_nodes_cm = Ch.perfil.z_nodes(:);  % Malla definida en config (puede ser no-uniforme)

    % ---------------- Estado inicial de h (presión) ----------------
    NS = Ch.selector_in.F.NS;  % número de solutos

    % 1. Si se proporciona h_init directamente, usarlo tal cual
    if nargin >= 6 && ~isempty(h_init) && length(h_init) == Nnodes
        h_write = h_init(:);
    else
        % 2. Si no hay h_init, calcular h a partir de theta via VG inversa
        if nargin < 4 || isempty(theta_init)
            if isfield(Ch, 'profile_dat') && isfield(Ch.profile_dat, 'theta_init') && ~isempty(Ch.profile_dat.theta_init)
                theta_init = Ch.profile_dat.theta_init;
            else
                theta_init = theta_fc_default * ones(Nnodes,1);
            end
            theta_init = theta_init(:);
            if isscalar(theta_init)
                theta_init = repmat(theta_init, Nnodes, 1);
            end
        end
        
        % Asegurar tamaño correcto si cambia la malla entre simulaciones
        if length(theta_init) ~= Nnodes
            theta_init = theta_fc_default * ones(Nnodes,1);
        end

        % Convertir θ → h via VG inversa
        h_write = hydrus.vg_theta_to_h(theta_init, ...
            Ch.selector_in.B.soil.theta_r, Ch.selector_in.B.soil.theta_s, ...
            Ch.selector_in.B.soil.alpha, Ch.selector_in.B.soil.n);
    end

    % ---------------- Concentraciones iniciales ---------- 
    if nargin < 5 || isempty(conc_init)
        conc_init = zeros(Nnodes, NS);
        % Concentración de fondo base (opcional, ej. 0.0)
        
        % Nodo superficial: usar Ch.profile_dat.Conc_n
        if isfield(Ch,'profile_dat') && isfield(Ch.profile_dat,'Conc_n')
            ctop = Ch.profile_dat.Conc_n(:).';
            % Ajustar dimensiones si NS cambió
            if length(ctop) < NS, ctop(end+1:NS) = 0; end
            if length(ctop) > NS, ctop = ctop(1:NS); end
            conc_init(1,:) = ctop;
        end
    else
        % Validación de tamaño
        if size(conc_init,1) ~= Nnodes || size(conc_init,2) ~= NS
             % Si no cuadra, reseteamos a ceros para evitar crash
             conc_init = zeros(Nnodes, NS);
        end
    end

    % ---------------- Nodos de observación ----------------
    if isfield(Ch, 'profile_dat') && isfield(Ch.profile_dat, 'observation_nodes_cm')
        z_obs = Ch.profile_dat.observation_nodes_cm(:);
        % Buscar índices más cercanos
        idx_obs = zeros(size(z_obs));
        for i = 1:length(z_obs)
            [~, idx_obs(i)] = min(abs(z_nodes_cm - z_obs(i)));
        end
        idx_obs = unique(idx_obs); % Evitar duplicados
    else
        idx_obs = round(linspace(1, Nnodes, 5)); % Fallback genérico
    end
    Nobs = numel(idx_obs);

    % ---------------- Escribir archivo ----------------------
    fid = fopen(file_path, 'w');
    if fid == -1, error('No se pudo abrir %s', file_path); end
    cleaner = onCleanup(@() fclose(fid));

    fprintf(fid, 'Pcp_File_Version=4\n');
    fprintf(fid, '    2\n');
    % Geometría simplificada (1D vertical)
    fprintf(fid, '    1  %e  1.000000e+000  1.000000e+000\n', z_nodes_cm(1));
    fprintf(fid, '    2  %e  1.000000e+000  1.000000e+000\n', z_nodes_cm(end));

    fprintf(fid, '%5d    1%5d    1 x         h      Mat  Lay      Beta           Axz            Bxz            Dxz          Temp          Conc \n', ...
            Nnodes, NS);

    Mat  = 1; Lay  = 1; Axz  = 1.0; Bxz  = 1.0; Dxz  = 1.0; Temp = 20;

    % Distribucion radicular. Es la que el solver lee: sin ella no hay raices.
    if nargin >= 7 && ~isempty(root_data)
        beta_nodes = hydrus.root_beta(root_data);
        assert(numel(beta_nodes) == Nnodes, 'sim_riego:profile_dat', ...
            ['root_data.z_nodes tiene %d nodos y el perfil %d. La columna Beta ' ...
             'quedaria desalineada con la malla.'], numel(beta_nodes), Nnodes);
    else
        beta_nodes = zeros(Nnodes, 1);
    end

    for k = 1:Nnodes
        fprintf(fid, '%5d %12.6e %12.6e %4d %4d %12.6e %12.6e %12.6e %12.6e %12.6e %12.6e', ...
            k, z_nodes_cm(k), h_write(k), Mat, Lay, beta_nodes(k), Axz, Bxz, Dxz, Temp);
         
        for s = 1:NS
            fprintf(fid, ' %12.6e', conc_init(k,s));
        end
        fprintf(fid, '\n');
    end

    fprintf(fid, '%5d\n', Nobs);
    for i = 1:Nobs
        fprintf(fid, '%5d', idx_obs(i));
    end
    fprintf(fid, '\n');
end
