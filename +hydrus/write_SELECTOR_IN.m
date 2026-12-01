function write_SELECTOR_IN(Ch, file_path)
% WRITE_SELECTOR_IN  Writes SELECTOR.IN from the HYDRUS configuration.
%
%   hydrus.write_SELECTOR_IN(Ch, file_path)
%
% Inputs:
%   Ch         HYDRUS configuration; the blocks written come from
%              Ch.selector_in.A (units and process flags), .B (water flow,
%              tolerances, soil hydraulic parameters and the bottom boundary
%              condition), .C (time stepping and print times), .F (bulk
%              density, dispersivity and the number of solutes) and .G (Feddes
%              root water uptake)
%   file_path  full path of the SELECTOR.IN to write
%
% The solute blocks are written only when there are solutes to write;
% cfg.config_hydrus sets Ch.selector_in.F.NS to zero and
% Ch.selector_in.A.lChem to false, so the branches are inert.
%
% sim.setup_environment calls this ONCE per run, when staging the working
% folder. Unlike ATMOSPH.IN, PROFILE.DAT and ROOTDIST.IN, SELECTOR.IN does not
% change from day to day.
%
%   See also cfg.config_hydrus, sim.setup_environment, hydrus.run_hydrus.
    A  = Ch.selector_in.A;
    B  = Ch.selector_in.B;
    Ct = Ch.selector_in.C;
    F  = Ch.selector_in.F;
    G  = Ch.selector_in.G;

    fid = fopen(file_path, 'w');
    if fid == -1
        error('No se pudo abrir el archivo SELECTOR.IN para escritura: %s', file_path);
    end

    tf = @(b) ternary_tf(b);

    % --- BLOCK A: BASIC INFORMATION ---
    fprintf(fid, 'Pcp_File_Version=4\n');
    fprintf(fid, '*** BLOCK A: BASIC INFORMATION *****************************************\n');
    fprintf(fid, 'Heading\n');
    fprintf(fid, 'Welcome to HYDRUS-1D\n');
    fprintf(fid, 'LUnit  TUnit  MUnit  (indicated units are obligatory for all input data)\n');
    fprintf(fid, '%s\n', A.units.L);
    fprintf(fid, '%s\n', A.units.T);
    fprintf(fid, '%s\n', A.units.M);

    fprintf(fid, 'lWat   lChem lTemp  lSink lRoot lShort lWDep lScreen lVariabBC lEquil lInverse\n');
    fprintf(fid, ' %c     %c     %c      %c     %c     f      f     t       t         t         f\n', ...
        tf(A.lWat), tf(A.lChem), tf(A.lTemp), ...
        tf(A.lSink), tf(A.lRoot));

    fprintf(fid, 'lSnow  lHP1   lMeteo  lVapor lActiveU lFluxes lIrrig  lDummy  lDummy  lDummy\n');
    fprintf(fid, ' f       f       %c       f       f       %c       f       f       f       f\n', ...
        tf(A.lMeteo), tf(A.lFluxes));

    fprintf(fid, 'NMat    NLay  CosAlpha\n');
    fprintf(fid, '  1       1       1\n');

    % --- BLOCK B: WATER FLOW INFORMATION ---
    fprintf(fid, '*** BLOCK B: WATER FLOW INFORMATION ************************************\n');
    fprintf(fid, 'MaxIt   TolTh   TolH       (maximum number of iterations and tolerances)\n');
    fprintf(fid, '%4d%9.4g%7.4g\n', B.maxIt, B.TolTh, B.TolH);

    fprintf(fid, 'TopInf WLayer KodTop InitCond\n');
    fprintf(fid, ' t     f      -1       f\n');

    fprintf(fid, 'BotInf qGWLF FreeD SeepF KodBot DrainF  hSeep\n');
    if strcmpi(B.bottom_BC.mode, 'free_drainage')
        fprintf(fid, ' f     f     t     f     -1      f      0\n');
    else
        fprintf(fid, ' f     f     f     f     -1      f      0\n');
    end

    fprintf(fid, '    hTab1   hTabN\n');
    fprintf(fid, '    1e-006   10000\n');
    fprintf(fid, '    Model   Hysteresis\n');
    fprintf(fid, '      0          0\n'); 

    fprintf(fid, '   thr     ths    Alfa      n         Ks       l\n');
    fprintf(fid, '    %.3g    %.3g   %.4g    %.3g      %.2f     %.3g \n', ...
        B.soil.theta_r, B.soil.theta_s, B.soil.alpha, B.soil.n, B.soil.K_sat, B.soil.l);

    % --- BLOCK C: TIME INFORMATION ---
    fprintf(fid, '*** BLOCK C: TIME INFORMATION ******************************************\n');
    fprintf(fid, '        dt       dtMin       dtMax     DMul    DMul2  ItMin ItMax  MPL\n');
    fprintf(fid, '%11.4g%12.4g%12.4g%8.1f%8.1f%6d%6d%6d\n', ...
        Ct.dt_days, Ct.dtMin_days, Ct.dtMax_days, ...
        Ct.DMul, Ct.DMul2, Ct.ItMin, Ct.ItMax, Ct.MPL);

    fprintf(fid, '      tInit        tMax\n');
    fprintf(fid, '%11.4g%12.4g\n', Ct.tInit_days, Ct.tMax_days);

    fprintf(fid, '  lPrintD  nPrintSteps tPrintInterval lEnter\n');
    fprintf(fid, '     %c%12d%14.4g       f\n', ...
        tf(Ct.lPrintD), Ct.nPrintSteps, Ct.tPrintInterval);

    fprintf(fid, 'TPrint(1),TPrint(2),...,TPrint(MPL)\n');
    fprintf(fid, '%11.4g \n', Ct.TPrint_days);
    
    % --- BLOCK D: ROOT GROWTH INFORMATION ---
    if A.lRoot
        fprintf(fid, '*** BLOCK D: ROOT GROWTH INFORMATION ***********************************\n');
        fprintf(fid, 'iRootDepthEntry\n');
        fprintf(fid, '        0\n'); 
    end

    % --- BLOCK F: SOLUTE TRANSPORT INFORMATION ---
    if A.lChem
        NS = F.NS;
        fprintf(fid, '*** BLOCK F: SOLUTE TRANSPORT INFORMATION *****************************************************\n');
        fprintf(fid, ' Epsi  lUpW  lArtD lTDep    cTolA    cTolR   MaxItC    PeCr  No.Solutes  lTort   iBacter   lFiltr  nChPar\n');
        fprintf(fid, '  0.5     f     f     t         0         0     1        2%9d       t       0        f       16\n', NS);

        fprintf(fid, 'iNonEqul lWatDep lDualNEq lInitM  lInitEq lTort lDummy  lDummy  lDummy  lDummy  lCFTr\n');
        fprintf(fid, '   0       t       f       f       f       f       t       f       f       f       f\n');

        % --- ESTA SECCIÓN VA FUERA DEL BUCLE ---
        % Propiedades del material (Bulk Density y Dispersividad)
        % Se definen una vez para los NMat materiales (aquí NMat=1)
        BulkD = F.BulkD;    % Densidad aparente desde configuración
        DispL = F.DisperL;  % Dispersividad longitudinal desde configuración
        
        fprintf(fid, '     Bulk.d.     DisperL.      Frac      Mobile WC (1..NMat)\n');
        fprintf(fid, '      %.2f         %.2f           1           0 \n', BulkD, DispL);
        % ----------------------------------------------------

        % --- BUCLE PARA PROPIEDADES ESPECÍFICAS DE CADA SOLUTO ---
        for i = 1:NS
            if isfield(F, 'solutes') && length(F.solutes) >= i
                S = F.solutes(i);
            else
                % Fallback de seguridad
                warning('Falta configuración para soluto %d, usando defaults cero.', i);
                S = struct('DifW',0,'DifG',0,'Ks',0,'Nu',0,'Beta',1,'Henry',0,...
                           'SnkL1',0,'SnkS1',0,'SnkG1',0,'SnkL1p',0,'SnkS1p',0,'SnkG1p',0,...
                           'SnkL0',0,'SnkS0',0,'SnkG0',0,'Alfa',0);
            end

            % 1. Difusión
            fprintf(fid, '         DifW       DifG                n-th solute\n');
            fprintf(fid, '       %.4f           %.4f \n', S.DifW, S.DifG);

            % 2. Reacción (Sink terms)
            fprintf(fid, '         Ks          Nu        Beta       Henry       SnkL1       SnkS1       SnkG1       SnkL1''      SnkS1''      SnkG1''      SnkL0       SnkS0       SnkG0        Alfa\n');
            fprintf(fid, '       %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g      %.4g \n', ...
                S.Ks, S.Nu, S.Beta, S.Henry, ...
                S.SnkL1, S.SnkS1, S.SnkG1, ...
                S.SnkL1p, S.SnkS1p, S.SnkG1p, ...
                S.SnkL0, S.SnkS0, S.SnkG0, S.Alfa);
        end

        % Sección de dependencia de temperatura
        fprintf(fid, 'Temperature Dependence\n');
        for i = 1:NS
             fprintf(fid, '         DifW       DifG                n-th solute\n');
             fprintf(fid, '          0           0 \n');
             fprintf(fid, '         Ks          Nu        Beta       Henry       SnkL1       SnkS1       SnkG1       SnkL1''      SnkS1''      SnkG1''      SnkL0       SnkS0       SnkG0        Alfa\n');
             fprintf(fid, '          0           0           0           0           0           0           0           0           0           0           0           0           0           0 \n');
        end
        
        % Sección de dependencia de contenido de agua
        fprintf(fid, 'Water Content Dependence\n');
        fprintf(fid, 'Number of Parameters\n');
        fprintf(fid, '          9\n');
        for i = 1:NS
             fprintf(fid, '      SnkL1       SnkS1       SnkG1       SnkL1''      SnkS1''      SnkG1''      SnkL0       SnkS0       SnkG0\n');
             fprintf(fid, '        0.7           0           0         0.7           0           0           0           0           0 \n');
             fprintf(fid, '        -89           0           0         -89           0           0           0           0           0 \n');
        end

        % Boundary Conditions para Solutos
        fprintf(fid, '      kTopSolute  SolTop    kBotSolute  SolBot\n');
        fmt = ['         -1' repmat('           0', 1, 2*NS+1) '\n']; 
        fprintf(fid, fmt);

        fprintf(fid, '      tPulse\n');
        fprintf(fid, '%11.4g\n', Ct.dt_days);
    end

    % --- BLOCK G: ROOT WATER UPTAKE INFORMATION ---
    fprintf(fid, '*** BLOCK G: ROOT WATER UPTAKE INFORMATION *****************************\n');
    fprintf(fid, '     Model  (0 - Feddes, 1 - S shape)  cRootMax    OmegaC\n');
    fprintf(fid, '        0                                1000        1000        1000           1\n');

    fprintf(fid, '       P0       P2H       P2L       P3          r2H        r2L\n');
    fprintf(fid, '%9d%10d%10d%10d%12.1f%12.1f\n', ...
        G.Feddes.P0, G.Feddes.P2H, G.Feddes.P2L, ...
        G.Feddes.P3, G.Feddes.r2H, G.Feddes.r2L);

    fprintf(fid, 'POptm(1),POptm(2),...,POptm(NMat)\n');
    fprintf(fid, '%8.3g \n', G.Feddes.POpt);

    fprintf(fid, '     Solute Reduction\n');
    fprintf(fid, '        f\n');
    fprintf(fid, '*** END OF INPUT FILE ''SELECTOR.IN'' ************************************\n');

    fclose(fid);
end

function c = ternary_tf(b)
    if islogical(b), c = 't'; if ~b, c = 'f'; end
    else, c = 'f'; if b ~= 0, c = 't'; end; end
end
