#!/usr/bin/env bash
# =============================================================================
# correr_puente.sh - Prueba del puente: los PC solo anotan en su bandeja (en una
#                    carpeta compartida) y un unico programa las envia.
#
#   correr_puente.sh <carpeta> [base_de_prueba]
#
# Antes hay que correr preparar_prueba.sh con la misma carpeta y base.
#   <carpeta>/datos     MAEPERPL.DBF compartido por los "PC" (copia)
#   <carpeta>/bandejas  una bandeja por PC (CAJA1.DBF, XP01.DBF)
#   <carpeta>/servidor  donde corre el puente, con la conexion a la base
# =============================================================================
set -euo pipefail
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CARPETA="$(cd "$1" && pwd)"
BASE="${2:-higuera_prueba}"
PRUEBA="$CARPETA/prueba"
PUENTE="$CARPETA/puente"
SQL=(psql -X -q -d "$BASE" -P pager=off)
paso() { printf '\n==== %s\n' "$*"; }
operarios() {
  "${SQL[@]}" -c "SELECT codoperario AS cod, nombres, apellidos, puntaje FROM operarios_planta
                  WHERE codoperario IN ($1) ORDER BY 1"
}
# pc <EQUIPO> <con_conexion S/N> <argumentos de prueba...>: graba como si fuera ese PC
pc() {
  local equipo="$1" directo="$2"; shift 2
  {
    printf 'ACTIVO=S\nBANDEJA=../bandejas/%%EQUIPO%%.DBF\nEQUIPO=%s\n' "$equipo"
    [[ "$directo" == "S" ]] && printf 'CONEXION=dbname=%s connect_timeout=2\n' "$BASE"
  } > "$CARPETA/datos/HIGUERA.INI"
  (cd "$CARPETA/datos" && "$PRUEBA" "$@" > /dev/null)
}
printf 'ACTIVO=S\nCONEXION=dbname=%s connect_timeout=2 application_name=PUENTE\nREINTENTO=5\n' "$BASE" \
  > "$CARPETA/servidor/HIGUERA.INI"
INICIO="$("${SQL[@]}" -Atc "SELECT coalesce(max(idevento), 0) FROM legado.bitacora")"

paso "1. Dos PC graban sin conexion a la base: solo anotan en su bandeja"
pc CAJA1 N alta 60 6060606060 "PUENTE" "UNO" 3006060 70
pc XP01  N alta 61 6161616161 "PUENTE" "DOS" 3006161 70
pc XP01  N cambio 61 61 "PUENTE DOS B" 72
ls "$CARPETA/bandejas"
operarios 60,61

paso "2. Una pasada del puente"
(cd "$CARPETA/servidor" && "$PUENTE" "$CARPETA/bandejas" 0)
operarios 60,61

paso "3. Puente continuo (cada segundo) mientras los dos PC graban 25 cambios cada uno"
rm -f "$CARPETA/servidor/PUENTE.ALTO"
(cd "$CARPETA/servidor" && "$PUENTE" "$CARPETA/bandejas" 1 > puente.log 2>&1) &
PID=$!
for i in $(seq 1 25); do
  pc CAJA1 N cambio 60 60 "PUENTE UNO $i" 70
  pc XP01  N cambio 61 61 "PUENTE DOS $i" 72
done
sleep 3
touch "$CARPETA/servidor/PUENTE.ALTO"
wait "$PID"
tail -4 "$CARPETA/servidor/puente.log"
operarios 60,61

paso "4. Un PC que tambien envia directo, con el puente andando al mismo tiempo (20 cambios)"
rm -f "$CARPETA/servidor/PUENTE.ALTO"
(cd "$CARPETA/servidor" && "$PUENTE" "$CARPETA/bandejas" 1 >> puente.log 2>&1) &
PID=$!
for i in $(seq 1 20); do
  pc CAJA1 S cambio 60 60 "DIRECTO $i" 70
done
sleep 3
touch "$CARPETA/servidor/PUENTE.ALTO"
wait "$PID"
operarios 60

paso "Comprobaciones"
"${SQL[@]}" -c "SELECT equipo, estado, count(*) AS envios, count(DISTINCT idlocal) AS distintos
                FROM legado.bitacora WHERE idevento > $INICIO GROUP BY 1, 2 ORDER BY 1, 2"
"${SQL[@]}" -c "SELECT round(avg(extract(epoch FROM recibido - grabado))::numeric, 2) AS segundos_promedio,
                       round(max(extract(epoch FROM recibido - grabado))::numeric, 2) AS segundos_maximo
                FROM legado.bitacora WHERE idevento > $INICIO AND equipo = 'XP01'"
echo "Pendientes en las bandejas (deben ser 0):"
python3 -I - "$CARPETA/bandejas" <<'PY'
import struct, sys, pathlib
for f in sorted(pathlib.Path(sys.argv[1]).glob('*.DBF')):
    d = f.read_bytes(); n = struct.unpack('<I', d[4:8])[0]; h = struct.unpack('<H', d[8:10])[0]
    r = struct.unpack('<H', d[10:12])[0]; campos, p, off = [], 32, 1
    while d[p] != 0x0D:
        campos.append((d[p:p+11].split(b'\0')[0].decode(), d[p+16])); p += 32
    pos = {}
    for nombre, largo in campos:
        pos[nombre] = (off, largo); off += largo
    o, l = pos['ESTADO']
    estados = [d[h+i*r+o:h+i*r+o+l].decode() for i in range(n)]
    print(f'  {f.name}: {n} anotados, {estados.count("P")} pendientes, {estados.count("E")} enviados, {estados.count("X")} con error')
PY

paso "Paridad final MAEPERPL.DBF / operarios_planta"
python3 -I "$AQUI/paridad.py" MAEPERPL "$CARPETA/datos/MAEPERPL.DBF" "$BASE" || true
