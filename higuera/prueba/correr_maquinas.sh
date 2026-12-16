#!/usr/bin/env bash
# =============================================================================
# correr_maquinas.sh - Escritura doble de MAQUINAS.DBF -> maquinas, con las
#                      grabaciones de MANMAQ (copia y reescritura completa: FOTO)
#                      y de GENPAGTA (contador de cada pago: CAMBIO).
#
#   correr_maquinas.sh <carpeta> [base_de_prueba]
#
# Antes hay que correr preparar_prueba.sh con la misma carpeta y base.
# =============================================================================
set -euo pipefail
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CARPETA="$(cd "$1" && pwd)"
BASE="${2:-higuera_prueba}"
PRUEBA="$CARPETA/prueba"
SQL=(psql -X -q -d "$BASE" -P pager=off)
cd "$CARPETA/datos"
printf 'ACTIVO=S\nCONEXION=dbname=%s connect_timeout=2 application_name=PRO-prueba\nBANDEJA=BANDEJA.DBF\n' "$BASE" > HIGUERA.INI

paso() { printf '\n==== %s\n' "$*"; }
maquinas() {
  "${SQL[@]}" -c "SELECT codmaquina AS cod, nombre, contador, detalles,
                         (SELECT count(*) FROM pagos_tareas_maquinas p WHERE p.codmaquina = m.codmaquina) AS pagos
                  FROM maquinas m WHERE codmaquina IN ($1) ORDER BY 1"
}
ultimo() {
  "${SQL[@]}" -c "SELECT rutina, accion, llave, estado, detalle FROM legado.bitacora
                  WHERE archivo = 'MAQUINAS' ORDER BY idevento DESC LIMIT ${1:-1}"
}

paso "1. MANMAQ crea la maquina 20 (ALTA y, al salir, FOTO)"
"$PRUEBA" maq_crea 20 "TROQUELADORA" 1000
maquinas 20; ultimo 2

paso "2. MANMAQ le cambia el nombre (reescribe al modificar y al salir: dos FOTO)"
"$PRUEBA" maq_modifica 20 20 "TROQUELADORA GRANDE"
maquinas 20; ultimo

paso "3. MANMAQ le cambia el codigo 20 -> 21 (sin pagos)"
"$PRUEBA" maq_modifica 20 21 "TROQUELADORA GRANDE"
maquinas 20,21; ultimo

paso "4. GENPAGTA registra un pago en la 21: contador 1500"
"$PRUEBA" contador 21 1500
maquinas 21; ultimo

paso "5. MANMAQ borra la 21"
"$PRUEBA" maq_borra 21
maquinas 21; ultimo

paso "6. MANMAQ borra la 1, que tiene pagos con contador"
"$PRUEBA" maq_borra 1
maquinas 1; ultimo

paso "7. Carrera: MANMAQ abierto mientras otro PC paga en la 5 (contador 800000)"
"$PRUEBA" maq_carrera 5 800000
maquinas 5; ultimo 2

paso "Paridad final"
python3 -I "$AQUI/paridad.py" MAQUINAS MAQUINAS.DBF "$BASE" || true
python3 -I "$AQUI/paridad.py" MAEPERPL MAEPERPL.DBF "$BASE" || true
"${SQL[@]}" -c "SELECT * FROM legado.resumen"
