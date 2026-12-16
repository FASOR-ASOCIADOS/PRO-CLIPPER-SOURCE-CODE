#!/usr/bin/env bash
# =============================================================================
# correr_prueba.sh - Prueba de concepto de la escritura doble DBF + PostgreSQL
#                    con el piloto de personal de planta.
#
#   correr_prueba.sh <carpeta> [base_de_prueba]
#
# Antes hay que correr preparar_prueba.sh con la misma carpeta y base: deja en
# <carpeta>/datos una COPIA de MAEPERPL.DBF y en <carpeta>/prueba el programa.
# Nunca se usa la base produccion ni los DBF reales.
# =============================================================================
set -euo pipefail
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TRABAJO="$1/datos"
BASE="${2:-higuera_prueba}"
PRUEBA="$1/prueba"
SQL=(psql -X -q -d "$BASE" -P pager=off)
cd "$TRABAJO"

conexion() {   # escribe HIGUERA.INI con el puerto pedido
  printf 'ACTIVO=S\nCONEXION=dbname=%s %s connect_timeout=2 application_name=PRO-prueba\nBANDEJA=BANDEJA.DBF\nREINTENTO=60\n' \
    "$BASE" "$1" > HIGUERA.INI
}
operarios() {
  "${SQL[@]}" -c "SELECT codoperario AS cod, documentoidentidad AS documento, nombres, apellidos, contacto, puntaje,
                         (SELECT count(*) FROM pagos_tareas p WHERE p.codoperario = o.codoperario) AS pagos
                  FROM operarios_planta o WHERE codoperario IN ($1) ORDER BY 1"
}
paso() { printf '\n==== %s\n' "$*"; }

conexion ""

paso "1. Alta del operario 50 (con tilde y enie)"
"$PRUEBA" alta 50 1098765432 "ANDRÉS" "PIÑEROS" 3001234 70
operarios 50

paso "2. Cambio de nombre y puntaje del 50"
"$PRUEBA" cambio 50 50 "ANDRÉS FELIPE" 75
operarios 50

paso "3. Cambio de codigo 50 -> 51 (sin pagos)"
"$PRUEBA" cambio 50 51 "ANDRÉS FELIPE" 75
operarios 50,51

paso "4. Borrado del 51 (sin pagos)"
"$PRUEBA" borra 51
operarios 51

paso "5. Cambio de codigo 72 -> 73 (el 72 tiene pagos)"
"$PRUEBA" cambio 72 73 "DAVID SANTIAGO" 60
operarios 72,73

paso "6. Borrado del 58 (tiene pagos)"
"$PRUEBA" borra 58
operarios 58

paso "7. Alta del 52 con el documento de otra operaria (el legado lo permite)"
"$PRUEBA" alta 52 1012400697 "REPETIDO" "DOCUMENTO" 3000000 50
operarios 52

paso "8. Servidor caido: el alta del 53 queda en la bandeja"
conexion "port=1"
"$PRUEBA" alta 53 53535353 "SIN" "RED" 3005353 65
operarios 53
"$PRUEBA" bandeja | tail -1
paso "8b. Vuelve el servidor: se reenvia lo pendiente"
conexion ""
"$PRUEBA" reenviar
operarios 53
"$PRUEBA" bandeja | tail -1

paso "9. El mismo envio llega dos veces"
"$PRUEBA" repetir
"$PRUEBA" reenviar
"$PRUEBA" bandeja | tail -1

paso "10. Llega tarde un cambio grabado antes, desde un PC sin red"
"$PRUEBA" atrasado 53 "NOMBRE VIEJO"
"$PRUEBA" reenviar
operarios 53

paso "11. Modo puente: sin CONEXION el PC solo anota; otro proceso envia despues"
printf 'ACTIVO=S\nBANDEJA=BANDEJA.DBF\n' > HIGUERA.INI
"$PRUEBA" alta 54 54545454 "SOLO" "BANDEJA" 3005454 60
operarios 54
"$PRUEBA" bandeja | tail -1
conexion ""
"$PRUEBA" reenviar
operarios 54

paso "Bandeja del PC"
"$PRUEBA" bandeja

paso "Bitacora en PostgreSQL"
"${SQL[@]}" -c "SELECT idevento, equipo, rutina, accion, llave, llave_anterior AS ant, estado, left(detalle, 70) AS detalle
                FROM legado.bitacora ORDER BY idevento"
"${SQL[@]}" -c "SELECT * FROM legado.resumen"

paso "Paridad final MAEPERPL.DBF / operarios_planta"
python3 -I "$AQUI/paridad.py" MAEPERPL MAEPERPL.DBF "$BASE" || true
