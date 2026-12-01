function s = estimator_scores(a, b, theta_s, theta_bar, Zr_m, msk, theta_wp)
%ESTIMATOR_SCORES  Scores of one coefficient set over a set of paired samples.
%
%   s = fao.estimator_scores(a, b, theta_s, theta_bar, Zr_m, msk, theta_wp)
%
%   Applies the affine map theta_bar_hat = a*theta_s + b and compares it with
%   the reference, both in water content and in reserve.
%
%   The reference reserve is built with the SAME rooting depth as the estimated
%   one, so that the error in R is attributable to the affine map alone and not
%   to a mismatch in rooting depth between the two sides.
%
%   Inputs:
%     a, b       coefficients of the representativeness map
%     theta_s    sensor readings [m3/m3]
%     theta_bar  reference, the reference plant's mean root-zone water content
%                [m3/m3]
%     Zr_m       matched rooting depth [m]
%     msk        logical mask of usable pairs
%     theta_wp   water content at wilting point [m3/m3]
%
%   Output (struct s): R2, RMSE_theta, bias_theta, RMSE_R, bias_R, N. Both
%   biases are signed estimate minus reference.
%
%   See also fao.estimate_reserve_from_sensors, sim.collect_estimator_pairs,
%   cfg.pick_estimator_coeffs.

theta_hat = a*theta_s + b;
R_hat     = 1000 * Zr_m .* (theta_hat - theta_wp);
R_ref     = 1000 * Zr_m .* (theta_bar - theta_wp);

res   = theta_bar(msk) - theta_hat(msk);
SStot = sum((theta_bar(msk) - mean(theta_bar(msk))).^2);

s.N          = nnz(msk);
s.R2         = 1 - sum(res.^2)/SStot;
s.RMSE_theta = sqrt(mean(res.^2));
s.bias_theta = mean(-res);
s.RMSE_R     = sqrt(mean((R_hat(msk) - R_ref(msk)).^2));
s.bias_R     = mean(R_hat(msk) - R_ref(msk));

end
