function g = git_commit(root)
%GIT_COMMIT  The simulator commit a run was made with, and whether the tree was clean.
%
%   g = utils.git_commit(root)
%
%   Asks git for the commit checked out in root and for the state of the working
%   tree, so that a run can carry the code that produced it.
%
%   Output g (scalar struct):
%     .commit  full hash of HEAD, or "desconocido" when git cannot be asked
%     .corto   short hash, the first seven characters
%     .sucio   true when a TRACKED file differs from HEAD: then the hash alone
%              does not identify the code that ran. Also true when git status
%              cannot be asked, since then cleanliness is unknown
%     .estado  the output of `git status --porcelain`, untracked files included,
%              so that an uncommitted driver shows up even though it does not
%              make .sucio true
%     .fecha   when it was asked
%
%   Untracked files do not set .sucio on purpose: the repository almost always
%   holds some (notes, reports) and a flag that is always raised says nothing.
%   They are still listed in .estado.
%
%   Never fails: a run is not stopped for want of git. When git is missing,
%   .commit is "desconocido" and the run says so wherever it records g.
%
%   See also sim.setup_environment, measure_control_effect.

g = struct('commit', "desconocido", 'corto', "desconocido", 'sucio', false, ...
           'estado', "", 'fecha', string(datestr(now, 'yyyy-mm-dd HH:MM:SS')));

% Sin la salida de error: un aviso de git mezclado con --porcelain contaria
% como un fichero modificado.
if ispc; sin_err = ' 2>NUL'; else; sin_err = ' 2>/dev/null'; end
[st, out] = system(sprintf('git -C "%s" rev-parse HEAD%s', root, sin_err));
if st ~= 0; return; end
g.commit = string(strtrim(out));
g.corto  = extractBefore(g.commit, min(8, strlength(g.commit) + 1));

[st, out] = system(sprintf('git -C "%s" status --porcelain%s', root, sin_err));
if st ~= 0
    % No se sabe si el arbol esta limpio: se declara sucio, que es el error inocuo.
    g.sucio  = true;
    g.estado = "git status fallo: no se sabe si el arbol estaba limpio";
    return;
end
g.estado = string(strtrim(out));
lineas = splitlines(g.estado);
lineas = lineas(strlength(lineas) > 0);
g.sucio = any(~startsWith(lineas, "??"));
end
