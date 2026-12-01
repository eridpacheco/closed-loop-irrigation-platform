#!/usr/bin/env python3
"""
tigge_download.py — Descarga ensemble ECMWF desde TIGGE y genera CSV
legibles por clima.load_forecast_tigge.

Uso desde línea de comandos:
    python tigge_download.py --lat 37.388 --lon -5.982 \
        --start 2022-01-01 --end 2024-12-31 \
        --location sevilla_bioalverde

Uso desde MATLAB:
    utils.download_tigge(37.388, -5.982, 'sevilla_bioalverde', ...
        '2022-01-01', '2024-12-31')

Genera un CSV por año en data/clima/<location>/:
    tigge_ensemble_YYYY.csv

Con --forecast-type cf se descarga SOLO el miembro de control (member=0). Son
unas 50 veces menos campos, y por tanto la diferencia entre horas y semanas de
cola. El CSV conserva el nombre tigge_ensemble_YYYY.csv pero contiene solo
member=0; pedir otro miembro a clima.load_forecast_tigge dara un error
explicito, no un silencio.

Formato CSV (long):
    latitude,37.388000
    longitude,-5.982000
    elevation,NaN
    timezone,UTC
    origin,ecmf

    time,as_of,lead_hours,member,temperature_2m,dewpoint_2m,wind_u_10m,wind_v_10m,ssr_Wm2,str_Wm2,surface_pressure,precipitation
    2022-01-01T06:00,2022-01-01,6,0,12.3,5.1,...

Variables y unidades:
    temperature_2m  — °C (convertido de K)
    dewpoint_2m     — °C (convertido de K)
    wind_u_10m      — m/s
    wind_v_10m      — m/s
    ssr_Wm2         — W/m² (Surface net solar radiation, 6h mean, de-accumulated)
    str_Wm2         — W/m² (Surface net thermal radiation, 6h mean, de-accumulated)
    surface_pressure — hPa (convertido de Pa)
    precipitation   — mm (6h total, de-accumulated, GRIB units: kg/m² = mm)

Notas para ET0 FAO-56:
    Rs  ≈ ssr_Wm2 / (1 - 0.23)      [radiación solar descendente]
    Rn  = ssr_Wm2 + str_Wm2          [radiación neta]
    ws2 = sqrt(u² + v²) × 4.87 / ln(67.8×10 - 5.42)  [viento a 2m]
    ea  = 0.6108 × exp(17.27×Td / (Td + 237.3))       [presión de vapor]

Acceso: ECMWF Data Store (ECDS), https://ecds.ecmwf.int.

Requiere:
    pip install "cdsapi>=0.7.7"
    ~/.cdsapirc con  url: https://ecds.ecmwf.int/api  y  key: <token>
    Licencia TIGGE aceptada en https://ecds.ecmwf.int/datasets/tigge-forecasts

Dependencias: cdsapi, eccodes, pandas, numpy
"""

import argparse
import os
import sys
import json
import time as time_mod
from datetime import datetime, timedelta
from pathlib import Path
from collections import defaultdict

import numpy as np
import pandas as pd

# ---------------------------------------------------------------------------
#  Constantes
# ---------------------------------------------------------------------------
DATASET = 'tigge-forecasts'

# Variables de ECDS, con su paramId al lado. Los nombres se tomaron del esquema
# que publica el propio servicio, no de las etiquetas de la web: allí se lee
# "10 m u-component of wind" pero la API espera 10_m_u_component_of_wind.
VARIABLES = [
    '2_m_temperature',                # 167
    '2_m_dewpoint_temperature',       # 168
    '10_m_u_component_of_wind',       # 165
    '10_m_v_component_of_wind',       # 166
    'surface_net_solar_radiation',    # 176, acumulado
    'surface_net_thermal_radiation',  # 177, acumulado
    'surface_pressure',               # 134
    'total_precipitation',            # 228228, acumulado
]

# Plazos: 6h a 240h (10 días) en pasos de 6h = 40 pasos
LEADTIMES = [str(s) for s in range(6, 241, 6)]

# Params que son acumulados (necesitan de-acumulación)
ACCUM_PARAMS = {176, 177, 228228}

# Conversiones de unidades
KELVIN_OFFSET = 273.15     # K -> °C
PA_TO_HPA = 0.01           # Pa -> hPa
# TP en TIGGE GRIB2 usa unidades kg/m² = mm (NO metros). No requiere conversión.
JM2_TO_WM2_6H = 1.0 / (6 * 3600)  # J/m² acum 6h -> W/m² medio

# Mapeo paramId -> nombre columna CSV
PARAM_NAMES = {
    167: 'temperature_2m',
    168: 'dewpoint_2m',
    165: 'wind_u_10m',
    166: 'wind_v_10m',
    176: 'ssr_Wm2',
    177: 'str_Wm2',
    134: 'surface_pressure',
    228228: 'precipitation',
}

# Orden de columnas en CSV
COL_ORDER = [
    'temperature_2m', 'dewpoint_2m', 'wind_u_10m', 'wind_v_10m',
    'ssr_Wm2', 'str_Wm2', 'surface_pressure', 'precipitation'
]

# Tamaño de lote: días por petición.
#
# NO subirlo razonando que "la cola domina y el volumen es despreciable": esa
# medida (35 s a 10 min) vale DENTRO de esta clase de peticion, no entre
# tamaños. Un lote de 30 dias -- 30 dias x 50 miembros perturbados x 40 plazos
# x 8 variables, unos 480.000 campos -- puede quedarse en `running` en ECDS mas
# de 7 h sin terminar; a 5 dias avanza. El coste de recuperacion en cinta escala
# con el numero de campos, no solo con la posicion en cola.
#
# Si una descarga parece colgada, consultar el trabajo en el servidor antes de
# suponer que es la cola: cdsapi.Client() expone el cliente subyacente, cuyo
# get_jobs() da el estado real de cada peticion.
#
# Y MATAR EL CLIENTE NO CANCELA EL TRABAJO. El proceso local desaparece pero la
# peticion sigue `running` en ECDS y retiene la cuota de concurrencia, asi que
# la siguiente se queda en `accepted` sin arrancar y parece que el problema no
# se arreglo. Se cancela con inner.delete(request_id), que la deja `dismissed`.
BATCH_DAYS = 5


# ---------------------------------------------------------------------------
#  Funciones de descarga
# ---------------------------------------------------------------------------
def months_in_range(start_dt, end_dt):
    """Lista de (year, month, [dias]) cubriendo [start, end] mes a mes."""
    out, cur = [], start_dt.replace(day=1)
    while cur <= end_dt:
        if cur.month == 12:
            nxt = cur.replace(year=cur.year + 1, month=1)
        else:
            nxt = cur.replace(month=cur.month + 1)
        lo, hi = max(cur, start_dt), min(nxt - timedelta(days=1), end_dt)
        out.append((cur.year, cur.month,
                    [f'{d:02d}' for d in range(lo.day, hi.day + 1)]))
        cur = nxt
    return out


def download_batch(client, batch_start, batch_end, lat, lon, fc_type,
                   grib_dir, n_members=50):
    """Descarga un lote de fechas de TIGGE desde el ECMWF Data Store (ECDS).

    fc_type: 'pf' (perturbed) o 'cf' (control). ECDS entrega TODOS los miembros
    perturbados en 'perturbed_forecast', asi que n_members no selecciona un
    subconjunto; se conserva en la firma para no romper a los llamadores.

    ECDS toma la fecha como listas year/month/day, de modo que un lote que cruza
    el cambio de mes se pide en dos peticiones y los GRIB se concatenan: un
    fichero GRIB es una secuencia de mensajes y unirlos es unir sus bytes. Se
    escribe primero a un .part y se renombra al final, para que una descarga
    interrumpida no deje un GRIB incompleto que el salto por existencia daria
    por bueno.

    Retorna la ruta al archivo GRIB.
    """
    tag = f"{fc_type}_{batch_start.strftime('%Y%m%d')}_{batch_end.strftime('%Y%m%d')}"
    grib_path = os.path.join(grib_dir, f'{tag}.grib')

    # Resume: skip si ya existe y tiene tamaño > 0
    if os.path.exists(grib_path) and os.path.getsize(grib_path) > 0:
        return grib_path

    forecast_type = 'control_forecast' if fc_type == 'cf' else 'perturbed_forecast'
    tmp_path = grib_path + '.part'
    if os.path.exists(tmp_path):
        os.remove(tmp_path)

    for year, month, days in months_in_range(batch_start, batch_end):
        request = {
            'origin': 'ecmwf',
            'year': str(year),
            'month': f'{month:02d}',
            'day': days,
            'time': '00:00',
            'level_type': 'single_level',
            'variable': VARIABLES,
            'forecast_type': forecast_type,
            'leadtime_hour': LEADTIMES,
            # Caja de 1° para incluir el punto de grid 0.5° más cercano
            'area': [lat + 0.5, lon - 0.5, lat - 0.5, lon + 0.5],
            'data_format': 'grib',
        }
        part_path = f'{grib_path}.{year}{month:02d}'
        client.retrieve(DATASET, request, part_path)
        with open(tmp_path, 'ab') as out, open(part_path, 'rb') as src:
            out.write(src.read())
        os.remove(part_path)

    os.replace(tmp_path, grib_path)
    return grib_path


def generate_batches(start_dt, end_dt, batch_days=BATCH_DAYS):
    """Genera lista de (batch_start, batch_end) tuplas."""
    batches = []
    current = start_dt
    while current <= end_dt:
        batch_end = min(current + timedelta(days=batch_days - 1), end_dt)
        batches.append((current, batch_end))
        current = batch_end + timedelta(days=1)
    return batches


# ---------------------------------------------------------------------------
#  Funciones de procesamiento GRIB
# ---------------------------------------------------------------------------
def read_grib_files(grib_dir, fc_type, target_lat, target_lon):
    """Lee todos los GRIB de un tipo (pf/cf) y retorna datos en diccionario.

    Extrae el valor del punto de grid más cercano a (target_lat, target_lon).
    Retorna: dict[(date_str, step, member, paramId)] = value (float, nearest point)
    """
    import eccodes

    data = {}
    pattern = f'{fc_type}_'
    nearest_idx = None  # se calcula una sola vez

    files = sorted(Path(grib_dir).glob(f'{pattern}*.grib'))
    for fpath in files:
        with open(fpath, 'rb') as f:
            while True:
                msgid = eccodes.codes_grib_new_from_file(f)
                if msgid is None:
                    break
                try:
                    param = eccodes.codes_get(msgid, 'paramId')
                    step = eccodes.codes_get(msgid, 'endStep')  # endStep, no forecastTime (acumulados usan forecastTime=0)
                    date_val = eccodes.codes_get(msgid, 'dataDate')  # YYYYMMDD int
                    date_str = str(date_val)

                    # Member: 0 para cf, 1-50 para pf
                    if fc_type == 'cf':
                        member = 0
                    else:
                        member = eccodes.codes_get(msgid, 'number')

                    vals = eccodes.codes_get_values(msgid)

                    # Encontrar índice del punto más cercano (solo 1 vez)
                    if nearest_idx is None:
                        lats = eccodes.codes_get_array(msgid, 'latitudes')
                        lons = eccodes.codes_get_array(msgid, 'longitudes')
                        # GRIB usa lon 0-360; convertir target_lon si es negativo
                        tlon = target_lon % 360
                        dists = (lats - target_lat)**2 + (lons - tlon)**2
                        nearest_idx = int(np.argmin(dists))
                        print(f'    Punto grid más cercano: lat={lats[nearest_idx]:.2f}, '
                              f'lon={lons[nearest_idx] - 360 if lons[nearest_idx] > 180 else lons[nearest_idx]:.2f} '
                              f'(idx={nearest_idx}/{len(lats)} pts)')

                    value = float(vals[nearest_idx])

                    data[(date_str, step, member, param)] = value
                finally:
                    eccodes.codes_release(msgid)

    return data


def deaccumulate_and_convert(data_pf, data_cf):
    """De-acumula campos acumulados y convierte unidades.

    Retorna: lista de dicts, cada uno es una fila del CSV.
    """
    # Combinar PF y CF en un solo dict
    all_data = {}
    all_data.update(data_cf)
    all_data.update(data_pf)

    # Obtener conjunto de (date, member)
    keys = set()
    for (date_str, step, member, param) in all_data:
        keys.add((date_str, member))

    steps = sorted(range(6, 241, 6))
    rows = []

    for (date_str, member) in sorted(keys):
        # Organizar datos por step y param
        for i, step in enumerate(steps):
            row = {
                'date': date_str,
                'step': step,
                'member': member,
            }
            for param_id, col_name in PARAM_NAMES.items():
                key = (date_str, step, member, param_id)
                val = all_data.get(key, np.nan)

                if param_id in ACCUM_PARAMS:
                    # De-acumular: val(step) - val(step-6)
                    if i == 0:
                        # Primer paso: acumulado desde step 0 (= 0)
                        deacc = val
                    else:
                        prev_key = (date_str, steps[i - 1], member, param_id)
                        prev_val = all_data.get(prev_key, 0.0)
                        deacc = val - prev_val if not (np.isnan(val) or np.isnan(prev_val)) else np.nan

                    # Convertir unidades
                    if param_id in (176, 177):
                        # J/m² -> W/m² (media sobre 6h)
                        val = deacc * JM2_TO_WM2_6H if not np.isnan(deacc) else np.nan
                        # SSR no puede ser negativa (artefacto numérico)
                        if param_id == 176 and not np.isnan(val) and val < 0:
                            val = 0.0
                    elif param_id == 228228:
                        # kg/m² = mm; no requiere conversión de unidades, solo clampear a 0
                        val = deacc if not np.isnan(deacc) else np.nan
                        if not np.isnan(val) and val < 0:
                            val = 0.0
                else:
                    # Conversiones de unidades para campos instantáneos
                    if param_id in (167, 168):
                        # K -> °C
                        val = val - KELVIN_OFFSET if not np.isnan(val) else np.nan
                    elif param_id == 134:
                        # Pa -> hPa
                        val = val * PA_TO_HPA if not np.isnan(val) else np.nan

                row[col_name] = val

            rows.append(row)

    return rows


def rows_to_dataframe(rows):
    """Convierte lista de dicts a DataFrame con columnas time, as_of, lead_hours, member."""
    df = pd.DataFrame(rows)

    # Generar columnas temporales
    df['as_of'] = pd.to_datetime(df['date'], format='%Y%m%d')
    df['lead_hours'] = df['step']
    df['time'] = df['as_of'] + pd.to_timedelta(df['step'], unit='h')

    # Formatear
    df['time'] = df['time'].dt.strftime('%Y-%m-%dT%H:%M')
    df['as_of'] = df['as_of'].dt.strftime('%Y-%m-%d')

    # Seleccionar y ordenar columnas
    meta_cols = ['time', 'as_of', 'lead_hours', 'member']
    df = df[meta_cols + COL_ORDER]
    df = df.sort_values(['as_of', 'member', 'lead_hours']).reset_index(drop=True)

    return df


# ---------------------------------------------------------------------------
#  Escritura CSV
# ---------------------------------------------------------------------------
def write_csv(filepath, df, lat, lon):
    """Escribe CSV con cabecera de metadatos."""
    with open(filepath, 'w', newline='') as f:
        f.write(f'latitude,{lat:.6f}\n')
        f.write(f'longitude,{lon:.6f}\n')
        f.write(f'elevation,NaN\n')
        f.write(f'timezone,UTC\n')
        f.write(f'origin,ecmf\n')
        f.write(f'\n')

        # Datos
        df.to_csv(f, index=False, float_format='%.4f')

    print(f'    -> {os.path.basename(filepath)}  ({len(df)} filas)')


# ---------------------------------------------------------------------------
#  Progress tracking
# ---------------------------------------------------------------------------
def load_progress(progress_file):
    """Carga el archivo de progreso (set de lotes completados)."""
    if os.path.exists(progress_file):
        with open(progress_file, 'r') as f:
            return set(json.load(f))
    return set()


def save_progress(progress_file, completed):
    """Guarda el archivo de progreso."""
    with open(progress_file, 'w') as f:
        json.dump(sorted(completed), f)


# ---------------------------------------------------------------------------
#  Main
# ---------------------------------------------------------------------------
def main():
    parser = argparse.ArgumentParser(
        description='Descarga previsiones ECMWF TIGGE legibles por clima.load_forecast_tigge')
    parser.add_argument('--lat', type=float, required=True, help='Latitud')
    parser.add_argument('--lon', type=float, required=True, help='Longitud')
    parser.add_argument('--location', type=str, required=True,
                        help='Nombre de ubicación (subcarpeta)')
    parser.add_argument('--start', type=str, required=True,
                        help='Fecha inicio YYYY-MM-DD')
    parser.add_argument('--end', type=str, required=True,
                        help='Fecha fin YYYY-MM-DD')
    parser.add_argument('--output-dir', type=str, default='',
                        help='Directorio raíz del proyecto')
    parser.add_argument('--members', type=int, default=50,
                        help='Número de miembros ensemble (default: 50)')
    parser.add_argument('--batch-days', type=int, default=BATCH_DAYS,
                        help=f'Días por petición (default: {BATCH_DAYS}; '
                             'no subirlo, ver la nota en BATCH_DAYS)')
    parser.add_argument('--skip-download', action='store_true',
                        help='Solo procesar GRIB existentes (no descargar)')
    parser.add_argument('--forecast-type', choices=['both', 'cf', 'pf'], default='both',
                        help=('Que descargar: both = control + 50 perturbados (por '
                              'defecto), cf = solo el miembro de control, pf = solo los '
                              'perturbados. forecast_rh lee solo el miembro de control, asi que '
                              '"cf" basta para el y pide unas 50 veces menos campos.'))
    args = parser.parse_args()

    start_dt = datetime.strptime(args.start, '%Y-%m-%d')
    end_dt = datetime.strptime(args.end, '%Y-%m-%d')

    # Directorio de salida
    if args.output_dir:
        project_root = args.output_dir
    else:
        # Detectar automáticamente (script está en +utils/)
        script_dir = os.path.dirname(os.path.abspath(__file__))
        project_root = os.path.dirname(script_dir)

    out_dir = os.path.join(project_root, 'data', 'clima', args.location)
    grib_dir = os.path.join(out_dir, 'tigge_grib')
    os.makedirs(grib_dir, exist_ok=True)

    progress_file = os.path.join(grib_dir, 'progress.json')

    print(f'[tigge_download] Inicio: {args.start} -> {args.end}')
    print(f'[tigge_download] Ubicación: {args.lat:.4f}, {args.lon:.4f}')
    print(f'[tigge_download] Destino: {out_dir}')
    print(f'[tigge_download] GRIB cache: {grib_dir}')
    # El log es evidencia archivada: tiene que decir lo que se baja de verdad.
    # ECDS entrega TODOS los miembros perturbados, asi que --members no
    # selecciona un subconjunto (ver el docstring de download_batch).
    _miembros = {'cf': 'solo el de control (member=0)',
                 'pf': 'solo los perturbados (member>=1)',
                 'both': 'control + todos los perturbados que sirva ECDS'}
    print(f'[tigge_download] Miembros: {_miembros[args.forecast_type]}')
    print()

    # ------------------------------------------------------------------
    #  Fase 1: Descarga GRIB
    # ------------------------------------------------------------------
    if not args.skip_download:
        import cdsapi
        server = cdsapi.Client()

        batches = generate_batches(start_dt, end_dt, args.batch_days)
        completed = load_progress(progress_file)

        fc_types = ['pf', 'cf'] if args.forecast_type == 'both' else [args.forecast_type]

        total_batches = len(batches) * len(fc_types)
        done_count = len(completed)

        print(f'[Fase 1] Descarga GRIB: {len(batches)} lotes × {len(fc_types)} '
              f'({"+".join(t.upper() for t in fc_types)}) = {total_batches} peticiones')
        print(f'         Ya completadas: {done_count}')
        print()

        for batch_idx, (b_start, b_end) in enumerate(batches):
            for fc_type in fc_types:
                tag = f"{fc_type}_{b_start.strftime('%Y%m%d')}_{b_end.strftime('%Y%m%d')}"

                if tag in completed:
                    continue

                n_days = (b_end - b_start).days + 1
                done_count += 1
                print(f'  [{done_count}/{total_batches}] {tag} '
                      f'({n_days}d, {fc_type.upper()}) ...', flush=True)

                t0 = time_mod.time()
                try:
                    download_batch(server, b_start, b_end, args.lat, args.lon,
                                   fc_type, grib_dir, args.members)
                    elapsed = time_mod.time() - t0
                    print(f'    OK ({elapsed:.0f}s)')
                    completed.add(tag)
                    save_progress(progress_file, completed)
                except Exception as e:
                    elapsed = time_mod.time() - t0
                    print(f'    ERROR ({elapsed:.0f}s): {e}')
                    # No añadir a completed — se reintentará

        print(f'\n[Fase 1] Descarga completada: {len(completed)} lotes.\n')

    # ------------------------------------------------------------------
    #  Fase 2: Procesar GRIB -> CSV
    # ------------------------------------------------------------------
    print('[Fase 2] Procesando GRIB -> CSV ...')

    # Leer todos los GRIB
    print('  Leyendo GRIB PF (perturbed) ...')
    data_pf = read_grib_files(grib_dir, 'pf', args.lat, args.lon)
    print(f'    {len(data_pf)} campos leídos')

    print('  Leyendo GRIB CF (control) ...')
    data_cf = read_grib_files(grib_dir, 'cf', args.lat, args.lon)
    print(f'    {len(data_cf)} campos leídos')

    # De-acumular y convertir
    print('  De-acumulando y convirtiendo unidades ...')
    rows = deaccumulate_and_convert(data_pf, data_cf)
    print(f'    {len(rows)} filas generadas')

    # Crear DataFrame
    df = rows_to_dataframe(rows)

    # Dividir por año y escribir CSV
    df['year'] = pd.to_datetime(df['as_of']).dt.year

    for year, df_year in df.groupby('year'):
        df_out = df_year.drop(columns=['year'])
        fname = f'tigge_ensemble_{year}.csv'
        fpath = os.path.join(out_dir, fname)
        write_csv(fpath, df_out, args.lat, args.lon)

    print(f'\n[tigge_download] Completado -> {out_dir}')


if __name__ == '__main__':
    main()
