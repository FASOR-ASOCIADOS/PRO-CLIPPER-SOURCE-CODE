#!/usr/bin/env python3
"""Compara un DBF del legado con su tabla en PostgreSQL.

Arma lo que deberia haber en la tabla segun el DBF, con las reglas de
MIGRACION/sql (y de higuera/sql), y lo compara con lo que hay.  Sale con 1 si
hay diferencias.

Uso: python3 -I paridad.py <MAEPERPL|MAQUINAS> <ruta_del_DBF> <base>

  MAEPERPL -> operarios_planta: ademas de los del DBF, cada codigo con pagos que
              ya no esta en el DBF debe estar como "retirado".
  MAQUINAS -> maquinas: una maquina que ya no esta en el DBF pero tiene pagos con
              contador se conserva; se informa aparte, no como diferencia.
"""
import struct
import subprocess
import sys


def leer_dbf(ruta):
    datos = open(ruta, 'rb').read()
    nreg = struct.unpack('<I', datos[4:8])[0]
    lcab = struct.unpack('<H', datos[8:10])[0]
    lreg = struct.unpack('<H', datos[10:12])[0]
    campos, pos = [], 32
    while datos[pos] != 0x0D:
        nombre = datos[pos:pos + 11].split(b'\0')[0].decode('ascii')
        campos.append((nombre, datos[pos + 16]))
        pos += 32
    filas = []
    for i in range(nreg):
        reg = datos[lcab + i * lreg: lcab + (i + 1) * lreg]
        if not reg or reg[0:1] == b'*':          # borrado
            continue
        fila, p = {}, 1
        for nombre, largo in campos:
            fila[nombre] = reg[p:p + largo].decode('cp850')
            p += largo
        filas.append(fila)
    return filas


def consultar(base, sql):
    salida = subprocess.run(['psql', '-X', '-At', '-F', '\t', '-d', base, '-c', sql],
                            check=True, capture_output=True, text=True).stdout
    return [linea.split('\t') for linea in salida.splitlines() if linea]


def numero(texto):
    texto = texto.strip()
    return int(float(texto)) if texto and '*' not in texto else 0


def fecha(texto):
    texto = texto.strip()
    return f'{texto[:4]}-{texto[4:6]}-{texto[6:]}' if texto else None


def operarios(ruta, base):
    esperado = {}
    for f in leer_dbf(ruta):
        cod = int(f['CODIGO'].strip())
        tels = [t.strip() for t in (f['TELEFONO_1'], f['TELEFONO_2']) if t.strip()]
        esperado[cod] = (f['CC'].strip() or f'SIN-DOCUMENTO-{cod}', f['NOM'].strip(), f['APE'].strip(),
                         f['DIRECCION'].strip(), ' / '.join(tels), numero(f['PUNTOS']))
    con_pagos = {int(r[0]) for r in consultar(base, 'SELECT DISTINCT codoperario FROM pagos_tareas')}
    for cod in con_pagos - set(esperado):
        esperado[cod] = (f'SIN-DOCUMENTO-{cod}', f'OPERARIO {cod}', '(RETIRADO, SIN DATOS EN EL LEGADO)', '', '', 0)
    actual = {int(r[0]): (r[1], r[2], r[3], r[4], r[5], int(r[6])) for r in consultar(
        base, 'SELECT codoperario, documentoidentidad, nombres, apellidos, direccion, contacto, puntaje '
              'FROM operarios_planta')}
    return esperado, actual, set()


def maquinas(ruta, base):
    esperado = {}
    for f in leer_dbf(ruta):
        cod = int(f['CODMAQ'].strip())
        partes = []
        if fecha(f['ULTMANT']):
            partes.append('Ultimo mantenimiento: ' + fecha(f['ULTMANT']))
        if fecha(f['ULTFALLO']):
            partes.append('Ultimo fallo: ' + fecha(f['ULTFALLO']))
        esperado[cod] = (f['NOMBRE'].strip(), '; '.join(partes), numero(f['CONTADOR']))
    actual = {int(r[0]): (r[1], r[2], int(r[3])) for r in consultar(
        base, 'SELECT codmaquina, nombre, detalles, contador FROM maquinas')}
    con_pagos = {int(r[0]) for r in consultar(base, 'SELECT DISTINCT codmaquina FROM pagos_tareas_maquinas')}
    conservadas = (set(actual) - set(esperado)) & con_pagos
    return esperado, actual, conservadas


def main():
    tabla, ruta, base = sys.argv[1].upper(), sys.argv[2], sys.argv[3]
    esperado, actual, conservadas = {'MAEPERPL': operarios, 'MAQUINAS': maquinas}[tabla](ruta, base)
    diferencias = 0
    for cod in sorted((set(esperado) | set(actual)) - conservadas):
        e, a = esperado.get(cod), actual.get(cod)
        if e != a:
            diferencias += 1
            print(f'  {tabla} {cod}:\n    DBF -> {e}\n    SQL -> {a}')
    extra = f', {len(conservadas)} conservadas por tener pagos ({sorted(conservadas)})' if conservadas else ''
    print(f'paridad {tabla}: {len(esperado)} esperados, {len(actual)} en SQL, {diferencias} diferencias{extra}')
    sys.exit(1 if diferencias else 0)


main()
