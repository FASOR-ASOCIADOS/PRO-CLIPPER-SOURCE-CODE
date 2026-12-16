#!/usr/bin/env bash
# Regenera docs/higuera/escrituras.csv a partir de los .PRG del repositorio y de las
# cabeceras de los DBF reales.
#   regenerar.sh [carpeta_DB_FASOR]      (por defecto ~/Documents/DB_FASOR)
set -euo pipefail
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$AQUI/../../.." && pwd)"
DATOS="${1:-$HOME/Documents/DB_FASOR}"
TRABAJO="$(mktemp -d)"
trap 'rm -rf "$TRABAJO"' EXIT
cd "$TRABAJO"
python3 -I "$AQUI/dbfhdr.py" "$DATOS/PRO/Archivos DBF" "$DATOS/INV/Archivos DBF" dbf.json
python3 -I "$AQUI/inventario.py" "$REPO" inv.json
python3 -I "$AQUI/atrib.py" > atribuciones.txt
python3 -I "$AQUI/menu.py" > menu.txt
python3 -I "$AQUI/exportar.py" "$AQUI/../escrituras.csv"
echo "Listo: $AQUI/../escrituras.csv"
