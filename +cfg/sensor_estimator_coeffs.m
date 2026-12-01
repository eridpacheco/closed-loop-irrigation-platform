function S = sensor_estimator_coeffs()
%SENSOR_ESTIMATOR_COEFFS Biblioteca de coeficientes (AUTO-GENERADO).
%  Generado por calibrate_sensor_estimator.m el 2026-10-28. NO editar a mano.
%  Cada elemento de S es una calibracion completa, identificada por cultivo
%  y mes de siembra. La seleccion la hace cfg.pick_estimator_coeffs: los
%  coeficientes NO son transferibles entre regimenes de riego.
%  a, b (M1) y zr5 (M5) se ajustan a pares de fin de dia: el controlador
%  decide una vez al dia sobre la reserva de fin de dia.
S = {};

% --- lechuga 01-04-2023 (mes 4) ---
s = struct();
s.season = 'lechuga 01-04-2023';
s.generated = '2026-10-28';
s.location = "sevilla_bioalverde";
s.crop = "lechuga";
s.planting_date = "01-04-2023";
s.planting_month = 4;
s.sensor_id = "S_{est}";
s.sensor_depth_cm = 15;
s.sensor_range_cm = 7;
s.a = 0.9676278;
s.b = 0.0045091035;
s.N = 75;
s.R2 = 0.78721672;
s.RMSE_theta = 0.0099100723;
s.RMSE_R_mm = 2.0081954;
s.daily.a = 0.9676278;
s.daily.b = 0.0045091035;
s.daily.N = 75;
s.daily.R2 = 0.78721672;
s.daily.RMSE_theta = 0.0099100723;
s.daily.RMSE_R_mm = 2.0081954;
s.zr5.a = 0.95115289;
s.zr5.b = 0.0065570707;
s.zr5.c = 0.032024632;
s.zr5.N = 75;
s.zr5.R2 = 0.7876305;
s.zr5.RMSE_R_mm = 2.0103054;
S{end+1} = s;

% --- lechuga 01-11-2022 (mes 11) ---
s = struct();
s.season = 'lechuga 01-11-2022';
s.generated = '2026-10-28';
s.location = "sevilla_bioalverde";
s.crop = "lechuga";
s.planting_date = "01-11-2022";
s.planting_month = 11;
s.sensor_id = "S_{est}";
s.sensor_depth_cm = 15;
s.sensor_range_cm = 7;
s.a = 1.0002699;
s.b = -0.0033897478;
s.N = 105;
s.R2 = 0.91937622;
s.RMSE_theta = 0.010024995;
s.RMSE_R_mm = 1.7334681;
s.daily.a = 1.0002699;
s.daily.b = -0.0033897478;
s.daily.N = 105;
s.daily.R2 = 0.91937622;
s.daily.RMSE_theta = 0.010024995;
s.daily.RMSE_R_mm = 1.7334681;
s.zr5.a = 0.99178307;
s.zr5.b = -0.0091115481;
s.zr5.c = 0.13955421;
s.zr5.N = 105;
s.zr5.R2 = 0.92262184;
s.zr5.RMSE_R_mm = 1.6749815;
S{end+1} = s;

end
