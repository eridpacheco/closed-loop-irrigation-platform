% t1_et0.m - the ET0 routine reproduces Example 18 of FAO-56
addpath(fileparts(fileparts(mfilename('fullpath'))));

% Ejemplo 18 (Uccle, Bruselas, 6 de julio; 50 48'N, 100 m). Valores tabulados
% en FAO-56: Tmax=21.5 C, Tmin=12.3 C, u2=2.078 m/s, P=100.1 kPa,
% ea=1.409 kPa, Rn=13.28 MJ/m2/dia, G=0  ->  ETo = 3.88 mm/dia.
ET0 = fao.et0_penman_monteith(21.5, 12.3, 1.409, 13.28, 2.078, 100.1);

assert(abs(ET0 - 3.88) < 0.05, ...
    't1a: ET0=%.3f, se esperaba 3.88 (Ejemplo 18 FAO-56)', ET0);

% Monotonia elemental: mas radiacion neta -> mas ET0
ET0_alta = fao.et0_penman_monteith(21.5, 12.3, 1.409, 20.0, 2.078, 100.1);
assert(ET0_alta > ET0, 't1b: mas Rn deberia dar mas ET0');

% Nunca negativa con radiacion neta negativa (noche larga, invierno)
ET0_neg = fao.et0_penman_monteith(2.0, -1.0, 0.5, -2.0, 1.0, 100.1);
assert(ET0_neg >= 0, 't1c: ET0 negativa (%.3f)', ET0_neg);

fprintf('T1 PASS (Ejemplo 18: ET0=%.3f mm/dia)\n', ET0);
