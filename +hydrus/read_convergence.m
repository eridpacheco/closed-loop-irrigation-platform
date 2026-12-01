function c = read_convergence(file)
%READ_CONVERGENCE  Counts the solver time steps of a Run_Inf.out and their convergence flag.
%
%   c = hydrus.read_convergence(file)
%
%   HYDRUS-1D writes one row of Run_Inf.out per time step (TLevel, Time, dt,
%   Iter, ItCum, KodT, KodB, Convergency); the last column is T when the step
%   converged and F when it did not.
%
%   Output:
%     c.n_steps             time steps in the file
%     c.n_converged         steps flagged T
%     c.n_not_converged     steps flagged F
%     c.t_not_converged     times of the steps flagged F [days]
%   When the file does not exist the three counts are NaN.
%
%   hydrus.run_hydrus calls it after every execution and warns when a step is
%   flagged F; materials/verification_s5.m counts the steps of a whole run.
%
%   See also hydrus.run_hydrus.

c = struct('n_steps', NaN, 'n_converged', NaN, 'n_not_converged', NaN, ...
           't_not_converged', zeros(0, 1));
if ~isfile(file); return; end
% [ \t], not \s: \s also matches the line break and would join the rows into one match.
tok = regexp(fileread(file), '^[ \t]*\d+[ \t]+(\S+)(?:[ \t]+\S+){2,}[ \t]+([TF])[ \t\r]*$', ...
             'tokens', 'lineanchors');
t    = cellfun(@(x) str2double(x{1}), tok(:));
flag = string(cellfun(@(x) x{2}, tok(:), 'UniformOutput', false));
c.n_steps         = numel(flag);
c.n_converged     = nnz(flag == "T");
c.n_not_converged = nnz(flag == "F");
c.t_not_converged = t(flag == "F");
end
