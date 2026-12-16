#!/usr/bin/env bash
# =============================================================================
# preparar_prueba.sh - Deja lista la prueba de concepto de la escritura doble.
#
#   preparar_prueba.sh <carpeta> [base_de_prueba] [carpeta_DBF] [base_origen]
#
#   <carpeta>/datos   copias de MAEPERPL.DBF y MAQUINAS.DBF + HIGUERA.INI (aqui graba la prueba)
#   <carpeta>/prueba  programa de prueba compilado con Harbour para Linux
#   base_de_prueba    (higuera_prueba) se borra y se vuelve a crear con una copia
#                     del esquema public de base_origen y con higuera/sql.
#                     Por seguridad tiene que llamarse higuera_prueba*.
#   carpeta_DBF       (~/Documents/DB_FASOR/PRO/Archivos DBF) de donde se copian
#                     MAEPERPL.DBF y MAQUINAS.DBF.  Los originales no se modifican.
#   base_origen       (produccion_migracion_prueba) solo se lee.
#
# Necesita: psql/pg_dump, libpq-dev, Harbour para Linux en
# ~/.cache/pro-harbour/hb-linux y sus fuentes en ~/.cache/pro-harbour/core
# (ver docs/COMO_SE_ARMO_HARBOUR.txt en la rama harbour).
# =============================================================================
set -euo pipefail
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HIGUERA="$(cd "$AQUI/.." && pwd)"
CARPETA="$1"
BASE="${2:-higuera_prueba}"
DBF="${3:-$HOME/Documents/DB_FASOR/PRO/Archivos DBF}"
ORIGEN="${4:-produccion_migracion_prueba}"
HB="$HOME/.cache/pro-harbour"

case "$BASE" in
  higuera_prueba*) ;;
  *) echo "La base de prueba tiene que llamarse higuera_prueba... (se borra y se vuelve a crear)" >&2; exit 2 ;;
esac

echo "== Base $BASE (copia de public de $ORIGEN + higuera/sql)"
dropdb --if-exists "$BASE"
createdb -E UTF8 "$BASE"
psql -X -q -d postgres -c "ALTER DATABASE \"$BASE\" SET timezone = 'America/Bogota'"
pg_dump -n public --no-owner --no-privileges "$ORIGEN" \
  | grep -v '^CREATE SCHEMA public;$' | grep -v '^COMMENT ON SCHEMA public' \
  | psql -X -q -v ON_ERROR_STOP=1 -d "$BASE" > /dev/null
for f in "$HIGUERA"/sql/[0-9]*.sql; do
  psql -X -q -v ON_ERROR_STOP=1 -d "$BASE" -f "$f" > /dev/null
done
# Los "PC" de la prueba son este equipo: su reloj esta en la zona local, no en la de Bogota.
ZONA="$(timedatectl show -p Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || echo America/Bogota)"
psql -X -q -d "$BASE" -c "UPDATE legado.parametros SET valor = '$ZONA' WHERE clave = 'zona_horaria'"

echo "== Carpeta de trabajo $CARPETA/datos (copias de MAEPERPL.DBF y MAQUINAS.DBF)"
mkdir -p "$CARPETA/datos"
rm -f "$CARPETA"/datos/*
cp "$DBF/MAEPERPL.DBF" "$DBF/MAQUINAS.DBF" "$CARPETA/datos/"
# La carpeta de datos no tiene MAQUINAS.DBT (el memo NOTAS): en la copia se dejan
# las notas vacias y se crea un .DBT vacio, para que el DBF se pueda abrir.
python3 -I - "$CARPETA/datos" <<'PY'
import struct, sys, pathlib
d = pathlib.Path(sys.argv[1])
dbf = bytearray((d / 'MAQUINAS.DBF').read_bytes())
n, h, r = struct.unpack('<I', dbf[4:8])[0], struct.unpack('<H', dbf[8:10])[0], struct.unpack('<H', dbf[10:12])[0]
pos, off, memo = 32, 1, None
while dbf[pos] != 0x0D:
    if chr(dbf[pos + 11]) == 'M':
        memo = (off, dbf[pos + 16])
    off += dbf[pos + 16]; pos += 32
for i in range(n):
    ini = h + i * r + memo[0]
    dbf[ini:ini + memo[1]] = b' ' * memo[1]
(d / 'MAQUINAS.DBF').write_bytes(bytes(dbf))
(d / 'MAQUINAS.DBT').write_bytes(struct.pack('<I', 1) + bytes(508))
PY

compilar() {   # compilar <salida> <programa.prg>
  env -u HB_PLATFORM -u HB_COMPILER -u HB_INSTALL_PREFIX "$HB/hb-linux/bin/hbmk2" \
    -gtcgi -w3 -es2 -q -o"$1" \
    -I"$HB/core/contrib/hbpgsql" -cflag=-I/usr/include/postgresql \
    "$HIGUERA/HIGUERA.PRG" "$2" "$HB/core/contrib/hbpgsql/postgres.c" -lpq \
    2>&1 | grep -v '^Harbour \|^Copyright' || true
  test -x "$1"
}
echo "== Programas $CARPETA/prueba y $CARPETA/puente"
rm -f "$CARPETA/prueba" "$CARPETA/puente"
compilar "$CARPETA/prueba" "$AQUI/PRUEBA.PRG"
compilar "$CARPETA/puente" "$HIGUERA/PUENTE.PRG"
rm -rf "$CARPETA/bandejas" "$CARPETA/servidor"
mkdir -p "$CARPETA/bandejas" "$CARPETA/servidor"

echo "== Paridad inicial"
python3 -I "$AQUI/paridad.py" MAEPERPL "$CARPETA/datos/MAEPERPL.DBF" "$BASE"
python3 -I "$AQUI/paridad.py" MAQUINAS "$CARPETA/datos/MAQUINAS.DBF" "$BASE"
