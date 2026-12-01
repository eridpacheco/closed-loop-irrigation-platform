#!/usr/bin/env python3
"""
download_tigge_extremes.py — Descarga de TIGGE las temperaturas maxima y minima
a 2 m en las ultimas 6 horas (mx2t6/mn2t6), que tigge_download.py no descarga.

Motivo: derivar Tmax y Tmin diarias de las cuatro instantaneas de 06/12/18/24 UTC
pierde el pico termico de la tarde y subestima la ET0 de FAO-56 (Ec. 12). Con los
campos de extremas el sesgo de muestreo desaparece en origen, sin parametros
ajustados. Ver docs/forecast_rh_controller.md, Seccion 9.

Acceso: ECMWF Data Store (ECDS) via cdsapi.

Requiere:
    pip install "cdsapi>=0.7.7"
    ~/.cdsapirc con  url: https://ecds.ecmwf.int/api  y  key: <token>
    Licencia TIGGE aceptada en https://ecds.ecmwf.int/datasets/tigge-forecasts

Uso:
    python download_tigge_extremes.py --lat 37.331132 --lon -5.937751 \
        --location sevilla_bioalverde --start 2022-04-01 --end 2022-06-14

Genera data/clima/<location>/tigge_extremes_<year>.csv con columnas
    as_of,lead_hours,member,mx2t6_C,mn2t6_C

Reanudable: cada mes se descarga a su propio GRIB y los que ya existen se saltan,
asi que relanzar el comando continua donde lo dejo.
"""

import argparse
import os
import sys
from datetime import datetime, timedelta
from pathlib import Path

import numpy as np
import pandas as pd

DATASET = 'tigge-forecasts'
LEADTIMES = [str(s) for s in range(6, 241, 6)]
KELVIN_OFFSET = 273.15
PARAM_COL = {121: 'mx2t6_C', 122: 'mn2t6_C'}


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


def download_month(client, year, month, days, lat, lon, grib_dir, members):
    """Descarga un mes. Devuelve la ruta del GRIB; lo salta si ya existe."""
    tag = 'cf' if members == 'control_forecast' else 'pf'
    path = os.path.join(grib_dir, f'ecds_extremes_{tag}_{year}{month:02d}.grib')
    if os.path.exists(path) and os.path.getsize(path) > 0:
        print(f'  {year}-{month:02d}: ya descargado, se salta')
        return path

    request = {
        'origin': 'ecmwf',
        'year': str(year), 'month': f'{month:02d}', 'day': days,
        'time': '00:00',
        'level_type': 'single_level',
        'variable': ['maximum_2_m_temperature_in_the_last_6_hours',
                     'minimum_2_m_temperature_in_the_last_6_hours'],
        'forecast_type': members,
        'leadtime_hour': LEADTIMES,
        'area': [lat + 0.5, lon - 0.5, lat - 0.5, lon + 0.5],
        'data_format': 'grib',
    }
    print(f'  {year}-{month:02d}: {len(days)} dias -> solicitando...')
    client.retrieve(DATASET, request, path)
    print(f'  {year}-{month:02d}: {os.path.getsize(path)} bytes')
    return path


def read_gribs(grib_dir, lat, lon):
    """Extrae el punto de grid mas cercano de todos los GRIB de extremas."""
    import eccodes

    rows, nearest = {}, None
    for fpath in sorted(Path(grib_dir).glob('ecds_extremes_*.grib')):
        with open(fpath, 'rb') as f:
            while True:
                msgid = eccodes.codes_grib_new_from_file(f)
                if msgid is None:
                    break
                try:
                    param = eccodes.codes_get(msgid, 'paramId')
                    if param not in PARAM_COL:
                        continue
                    step = eccodes.codes_get(msgid, 'endStep')
                    date_str = str(eccodes.codes_get(msgid, 'dataDate'))
                    try:
                        member = eccodes.codes_get(msgid, 'number')
                    except Exception:
                        member = 0

                    vals = eccodes.codes_get_values(msgid)
                    if nearest is None:
                        lats = eccodes.codes_get_array(msgid, 'latitudes')
                        lons = eccodes.codes_get_array(msgid, 'longitudes')
                        tlon = lon % 360
                        nearest = int(np.argmin((lats - lat) ** 2 + (lons - tlon) ** 2))
                        shown = lons[nearest] - 360 if lons[nearest] > 180 else lons[nearest]
                        print(f'  Punto de grid mas cercano: '
                              f'lat={lats[nearest]:.2f}, lon={shown:.2f}')

                    key = (date_str, step, member)
                    rows.setdefault(key, {})[PARAM_COL[param]] = \
                        float(vals[nearest]) - KELVIN_OFFSET
                finally:
                    eccodes.codes_release(msgid)
    return rows


def write_csv(path, df, lat, lon):
    """Escribe el CSV con la misma cabecera de 5 lineas que el archivo principal."""
    with open(path, 'w', encoding='utf-8', newline='') as f:
        f.write(f'latitude,{lat:.6f}\n')
        f.write(f'longitude,{lon:.6f}\n')
        f.write('elevation,NaN\n')
        f.write('timezone,UTC\n')
        f.write('origin,ecmf\n')
        f.write('\n')
        df.to_csv(f, index=False)


def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--lat', type=float, required=True)
    p.add_argument('--lon', type=float, required=True)
    p.add_argument('--location', type=str, required=True)
    p.add_argument('--start', type=str, required=True, help='YYYY-MM-DD')
    p.add_argument('--end', type=str, required=True, help='YYYY-MM-DD')
    p.add_argument('--perturbed', action='store_true',
                   help='descargar los 50 miembros perturbados en vez del control')
    p.add_argument('--output-dir', type=str, default='')
    args = p.parse_args()

    start_dt = datetime.strptime(args.start, '%Y-%m-%d')
    end_dt = datetime.strptime(args.end, '%Y-%m-%d')
    members = 'perturbed_forecast' if args.perturbed else 'control_forecast'

    root = Path(args.output_dir) if args.output_dir else Path(__file__).resolve().parents[1]
    out_dir = root / 'data' / 'clima' / args.location
    grib_dir = out_dir / 'tigge_grib'
    grib_dir.mkdir(parents=True, exist_ok=True)

    import cdsapi
    client = cdsapi.Client()

    print(f'Descargando extremas de 6 h ({members}) para {args.location}')
    for year, month, days in months_in_range(start_dt, end_dt):
        download_month(client, year, month, days, args.lat, args.lon,
                       str(grib_dir), members)

    print('Leyendo GRIB...')
    rows = read_gribs(str(grib_dir), args.lat, args.lon)
    if not rows:
        print('ERROR: ningun mensaje GRIB de extremas leido', file=sys.stderr)
        return 1

    recs = []
    for (date_str, step, member), vals in rows.items():
        recs.append({'as_of': f'{date_str[:4]}-{date_str[4:6]}-{date_str[6:]}',
                     'lead_hours': step, 'member': member,
                     'mx2t6_C': vals.get('mx2t6_C'), 'mn2t6_C': vals.get('mn2t6_C')})
    df = pd.DataFrame(recs).sort_values(['as_of', 'lead_hours', 'member'])

    # UN FICHERO POR ANIO, no uno nombrado por el anio de inicio.
    #
    # clima.load_forecast_tigge deriva la ruta de las extremas del anio de la
    # temporada: tigge_extremes_<anio>.csv. Con un unico fichero llamado por el
    # anio de INICIO, cualquier temporada de los anios siguientes no lo
    # encontraria, caeria al respaldo de las instantaneas y reintroduciria el
    # sesgo de -4,5 a -6,8 % en la ET0 que estos campos existen para eliminar.
    df['_anio'] = pd.to_datetime(df['as_of']).dt.year
    for year, df_year in df.groupby('_anio'):
        df_out = df_year.drop(columns=['_anio'])
        csv_path = out_dir / f'tigge_extremes_{year}.csv'
        write_csv(csv_path, df_out, args.lat, args.lon)
        print(f'Escrito {csv_path} ({len(df_out)} filas, '
              f'{df_out.as_of.nunique()} emisiones, '
              f'{df_out.member.nunique()} miembro(s))')
    return 0


if __name__ == '__main__':
    sys.exit(main())
