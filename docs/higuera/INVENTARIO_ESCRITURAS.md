# Inventario de escrituras del sistema PRO

Qué rutina graba en qué archivo DBF y a qué tabla de PostgreSQL tiene que llegar
ese cambio. Es la lista de trabajo para que, en la versión Harbour, las rutinas
que vienen del legado graben en los dos lados (DBF y SQL) mientras dura la
transición (patrón de la higuera estranguladora).

- Fecha: 2026-11-24.
- Fuentes: los 124 módulos `.PRG` de este repositorio; las cabeceras reales de
  los DBF de `DB_FASOR/PRO/Archivos DBF`; las reglas de la migración en
  `DB_FASOR/MIGRACION/sql`; y el esquema de la base `produccion`.
- Lista completa, punto por punto: [`escrituras.csv`](escrituras.csv)
  (cómo se generó: sección 8).

## Resumen

- **72 de los 212 procedimientos graban datos del negocio**, en 352 puntos:
  altas, cambios de campos, borrados, procesos masivos y copias de archivos.
  Se graban **28 archivos**. Además están el *Browse de archivos* y el cambio
  masivo de códigos, que pueden tocar cualquier archivo. Las otras 343
  escrituras van a archivos temporales (`C:\BASURA*`), índices, copias de
  respaldo y variables `.MEM`.
- **18 de esos archivos alimentan tablas de PostgreSQL** (sección 1), contando
  las copias anuales `COSTOSaa`/`HISPAGaa` y el `MAINSU` del mes siguiente.
  **Los otros 10 no tienen tabla** (sección 5).
- **No basta con copiar el registro.** Hay diez situaciones en las que una
  escritura del legado significa otra cosa en SQL (sección 3). Las más
  importantes:
  - varios cierres **mueven registros de un archivo a otro**, y en SQL eso no
    cambia nada;
  - varias rutinas **cambian códigos**, y en SQL eso es cambiar una llave
    primaria;
  - los **saldos de insumos** los escriben cinco rutinas y los recalculan dos
    procesos.
- **Las tablas del sistema INV/FAC no las graba este programa**: clientes,
  productos por color, movimientos de producto, líneas y tipos de inventario.
  Para que lleguen a SQL hay que hacer este mismo trabajo en ese otro programa.
- **Piloto propuesto: Personal de planta** (`MAEPERPL` → `operarios_planta`).
  Son 3 rutinas, sin acumulados y sin movimientos entre archivos, y prueban
  alta, modificación, borrado y cambio de código (sección 6).

---

## 1. De cada DBF a su tabla en PostgreSQL

| DBF del legado | Tablas en PostgreSQL | Rutinas que lo graban | Qué hay que hacer en SQL |
|---|---|---|---|
| `COSTOS` (OP vigentes) | `ordenes_produccion`, `estimados_ordenes` | `ACELAOR` (alta), `ACTCUACO`, `MANDIROP`, `IMPORDPR`, `IMPORDPE`, `BATCOS0`, `ANUORDPR` (borra), `DBOP` (archiva), `CIEDIATA`, `BATMO`, `BATMP`, `PROG6` (acumulados), `UBIORD`, `CONPROD`, `LISVALPR` (campos derivados) | **Alta en `ACELAOR`:** crear la orden. El tipo sale del número: 20000 o más es `R`, si no `E`. `CANPED` → `cantidadsolicitada`; `CANTOT` → `cantidadfabricar`; `CANFAC` (`ACTCUACO`) → `cantidadfacturada`.<br>**`COSEST`** (`IMPORDPR`, `IMPORDPE`, `ACTCUACO`, `BATCOS0`) → crear o actualizar `estimados_ordenes`, con la regla 6 de la migración.<br>**Sin efecto en SQL:** los acumulados `PAGO`, `MINUTOS` y `VALTOT`; los campos `CORTE`, `SELLADO`, `RASGUE`, `OBS`, `CANORD`, `ACTUALIZAD` y `FACTORCUI`, que no tienen columna.<br>**`DBOP`:** nada, solo archiva. **Anulación:** ver 3.6. |
| `ORDPRTEM` (OP en elaboración) y `HORDPRTE` (historial de renglones) | `detalles_ordenes`, `insumos_especiales_ordenes` (insumos 700–799), `colores_ordenes` | `ELAORDPR`, `ELAORDPE`, `RUTPIDIN` (altas), `ACELAOR` (marca `ACTUALIZAD` y `VALTOT`), `ANUORDPR` (borra), `SALVAOPT` (pasa todo `ORDPRTEM` a `HORDPRTE` y lo vacía) | **Cuándo:** los renglones se crean en SQL cuando `ACELAOR` acepta el lote; antes la OP no existe en `COSTOS`.<br>**Insumo y color repetidos:** se suman y el valor queda ponderado, como en la migración.<br>**Sin efecto en SQL:** renglones con cantidad 0 o sin valor; `SALVAOPT`, que solo mueve. |
| `PAG6030` (factores de OP especiales) e `HISPAG63` (su historial) | `ordenes_factores_productos_especiales` | `ELAORDPE` (`APPEND FROM`), `ANUORDPR` (borra), `DBOP` (pasa de `PAG6030` a `HISPAG63`), `DBP63` (archiva en `HISPAGaa`), `PROG8` (corrige `FECHA`) | **Alta:** crear la fila. El código de la tarea sale de `mapa_tareas`, según `CODTAR` + `UNIDADESH`. Si se repite, queda el primero.<br>**Sin efecto en SQL:** factor 0 (no cumple el `CHECK`); los pasos entre archivos. |
| `MOVPRSEM` (semana abierta) y `MOVINS<mes>` | `movimientos_insumos`, `_ordenes`, `_documentos` | **Altas:** `ACELAOR` (consumos de la OP), `GRAENTOC` (entradas por orden de compra), `ADI6` y `ADI6P` (`PROG6`), `ANUORDPR` (reversos).<br>**Otras:** `PROG6` (cierre de semana), `MODMOVPR` (cambia `NUMDOC` y `FECHA`), `BORMOVPR` (borra) | **Alta:** crear el movimiento con un `idmovimiento` nuevo:<br>- el color sale de (`CODIGO`, `NUMCOLOR`) en el `MAINSU` del mes;<br>- la OP sale de `NUMORDPR`, o de `NUMDOC` en los tipos 7 y 8;<br>- la hoja y el renglón, si `NUMDOC` tiene la forma `HHH-R`.<br>**`MODMOVPR`:** actualizar. **`BORMOVPR`:** borrar. **Cierre de semana:** nada. |
| `MAINSU<mes>` (y su copia `MAINSBAK`) | `insumos`, `insumos_colores` | **Maestro:** `CREINS`, `MODINS`, `BORINS`.<br>**Saldos:** `ACELAOR`, `GRAENTOC`, `PROG6`, `VEAPEN`, `ANUORDPR`.<br>**Recalculan:** `BATMAINS` y `BATINS1` (`PROG7`), `PROG92`.<br>**Otras:** `MANMAMI` (mínimos y máximos); `PROG8` y `PROG91` (reorganizan o abren el mes); `CAMCOD` (cambio masivo de códigos) | **Maestro:** crear, actualizar o borrar en `insumos` e `insumos_colores` (nombre, unidad, color; `COSTO1` → `valorreferencia`).<br>**Saldos:** copiar `SALDOUNI` → `cantidad` y `ROUND(SALDOPES/SALDOUNI, 2)` → `valorpromedio`. Así lo calcula el legado (`VEAUNITA`).<br>**Sin columna:** los acumulados del mes y del año, los mínimos y los máximos. |
| `MAEPAR` | `productos` (nombre, unidad), `insumos_productos`, `mano_obra_productos` | `MANPRTE` (alta, borrado), `MODPRTE` (modifica, incluso el código), `CREINSPR`, `MODINSPR`, `BORINSPR`, `CAMCODIN`, `ORGMAEPA` (lista de materiales), `PROG91` (`VRLISTA` desde INV) | **Producto:** crear o actualizar. Si no está en INV, va con línea 0 y tipo 0.<br>**Lista de materiales:** reemplazar las filas del producto (`CODINS1..20`/`CAN1..20`). `MO` → `factormanoobra`.<br>**Sin columna:** `VRLISTA` y `PORC1..3`. |
| `TAREAS` | `tareas_productos`, y `tareas` cuando aparece un promedio nuevo | `CRETAR`, `MODTAR`, `BORTAR`, `MODPRTE` (cambia el código del producto), `MANPRTE` (borra las tareas del producto que se borra) | Crear, actualizar o borrar. El código sale de `mapa_tareas`: un `UNIDADESH` que no existía crea una tarea nueva (`TE1`, `TE2`…). |
| `MAQUINAS` | `maquinas` | `MANMAQ` (alta, borrado), `GENPAGTA` (`CONTADOR` en cada pago), `MODNOTMQ` (`NOTAS`) | Crear o borrar. Actualizar `contador` en cada pago. `ULTMANT`/`ULTFALLO` → `detalles`. |
| `MAEPERPL` | `operarios_planta` | `CREPERPL`, `MODPERPL` (puede cambiar el código), `BORPERPL` | Ver la sección 6. |
| `MAPROV` | `proveedores`, `contactos`, `contactos_proveedores`, `condiciones_pago` | `MANPROV` | Crear o actualizar el proveedor.<br>- `NOMPROV` → contacto.<br>- `CONPAG` (texto libre) → código de condición; si el texto es nuevo, se crea un código desde 101.<br>- NIT vacío → `SIN-NIT-<código>`. |
| `PAGOSMO` (día abierto), `PAGAR` (mes) y `MOVPAG` (historial) | `pagos_tareas`, `pagos_tareas_maquinas` | `GENPAGTA` (alta), `MODPAGT1` (corrige o borra pagos del día), `CIEDIATA` (cierre del día), `MODPAGTA` y `ACTMPMO` (modifican el historial), `DBMO` (purga), `CIEMESTA` (vacía `PAGAR` y `PAGOSMO`) | **`GENPAGTA`:** crear el pago. Si trae `CONINI`/`CONFIN`, crear también su fila de máquina.<br>**`MODPAGT1`, `MODPAGTA`, `ACTMPMO`:** actualizar o borrar.<br>**`CIEDIATA` y `CIEMESTA`:** nada (ver 3.1 y 3.8).<br>**`DBMO`:** pendiente de decisión (sección 7). |
| `NUORPR.MEM` (serie A) y `NUORPRB.MEM` (serie B) | `tipos_orden.ultimonumero` (A = `E`, B = `R`) | `ELAORDPR`, `ELAORDPE`, `PROG3` opción 7 | Actualizar `ultimonumero` del tipo. |
| `TIPMOVPR` | `tipos_movimientos_insumos` | Ninguna rutina lo graba (solo el *Browse*) | — |

Las **reglas de transformación** de cada fila ya existen y están verificadas en
`MIGRACION/sql`: `30_alcance.sql`, `40_maestros.sql` y `50_transacciones.sql`.
Conviene que la escritura doble use esas mismas reglas y no las repita.

---

## 2. Por opción de menú

Columna "Dificultad": **baja** si es crear, cambiar o borrar una fila; **media** si
hay reglas de traducción o tablas hijas; **alta** si toca saldos, mueve archivos o
cambia llaves.

### 1. Manejo de archivos maestros (`PROG1`)

| Opción | Rutinas | Graba | En SQL | Dificultad |
|---|---|---|---|---|
| 1. Producto terminado | `MANPRTE`, `MODPRTE` | `MAEPAR` (alta, cambio, incluido el código, y borrado). Además las `TAREAS` del producto: las borra o les cambia el código. | `productos`; `tareas_productos`; cambio de llave (3.4) | Media |
| 2. Insumos | `CREINS`, `MODINS`, `BORINS`, `MANMAMI` | `MAINSU<mes>` y `MAINSBAK`. Reescribe los dos archivos completos para ordenarlos. | `insumos`, `insumos_colores`; mínimos y máximos sin columna | Alta |
| 3. Insumos por producto | `CREINSPR`, `MODINSPR`, `BORINSPR`, `CAMCODIN`, `ORGMAEPA` | `MAEPAR` (`CODINS1..20`, `CAN1..20`, `MO`). Usa nombres de campo dinámicos (`FIELD->&(...)`). | `insumos_productos`, `mano_obra_productos` | Media |
| 4. Proveedores | `MANPROV` | `MAPROV`. Reescribe el archivo completo. | `proveedores`, `contactos`, `contactos_proveedores`, `condiciones_pago` | Media |
| 5. Tareas | `CRETAR`, `MODTAR`, `BORTAR` | `TAREAS` | `tareas_productos` (+ `tareas`) | Media |
| 6. Máquinas | `MANMAQ`, `MODNOTMQ` | `MAQUINAS` | `maquinas` | Baja |
| 7. Variables y porcentajes | `PROG1` | `SALMIN`, `COSDIR`, `PORMOI`, `FACTOIVA`, `PPOC`, `ZHORWMES` (`.MEM`) | Sin tabla | — |
| 8. Personal de planta | `CREPERPL`, `MODPERPL`, `BORPERPL` | `MAEPERPL`. Reescribe el archivo completo. | `operarios_planta` | **Baja: piloto** |
| 9. Browse de archivos | `PROG1` | **Cualquier DBF**: edición libre y borrado con `PACK` | No se puede seguir rutina por rutina (3.7) | — |
| Z. Cambio de códigos de insumos | `CAMCOD` | Cambia códigos en los 11 archivos que lista `BASE1`, según la tabla `BASE2` | Cambio de llave en cascada (3.4) | Alta |

### 2. Órdenes de compra (`PROG2`)

| Opción | Rutinas | Graba | En SQL | Dificultad |
|---|---|---|---|---|
| 1. Grabación | `GRAORD` | `ORDCOM`, `NUMORD.MEM` | Sin tabla | — |
| 3. Grabación de entradas | `GRAENTOC` | `ORDCOM` (`CANENT`), `MOVPRSEM` (entradas), saldos de `MAINSU`, `INSPEND` | `movimientos_insumos` y saldos de `insumos_colores` | Alta |
| 4, 5, 6. Modificar, borrar, consecutivo | `MODORDCO`, `BORORDCO`, `CAMCONOC` | `ORDCOM`, `NUMORD.MEM` | Sin tabla | — |
| 2 y 7. Impresión y listados | `IOCC`, `LISORDCO` | Solo temporales | — | — |

### 3. Órdenes de producción (`PROG3`)

| Opción | Rutinas | Graba | En SQL | Dificultad |
|---|---|---|---|---|
| 1. OP de línea | `SALVAOPT`, `ELAORDPR`, `ACELAOR` | Pasa `ORDPRTEM` a `HORDPRTE`; renglones nuevos en `ORDPRTEM`; `NUORPR`/`NUORPRB`. Al aceptar: alta en `COSTOS`, consumos en `MOVPRSEM`, saldos de `MAINSU`, `INSPEND` (faltantes), `MOVCOS`. | `ordenes_produccion`, `detalles_ordenes`, `insumos_especiales_ordenes`, `colores_ordenes`, `movimientos_insumos` (+ `_ordenes`), saldos de `insumos_colores`, `tipos_orden` | Alta |
| 2. OP especiales | `SALVAOPT`, `ELAORDPE`, `RUTPIDIN`, `ACELAOR` | Lo mismo que la opción 1, más `PAG6030` (factores de tarea) | Lo mismo que la opción 1, más `ordenes_factores_productos_especiales` | Alta |
| 3 y 4. Impresión | `IMPORDPR`, `IMPORDPE` | `COSTOS.COSEST`; el resto, sobre una copia temporal | `estimados_ordenes` | Media |
| 5 y 6. Hoja de empaque, resumen | `IMPHOJEM`, `IMPHOJE1`, `RESMATPR` | Solo temporales | — | — |
| 7. Cambiar consecutivos | `PROG3` | `NUORPR.MEM`, `NUORPRB.MEM` | `tipos_orden.ultimonumero` | Baja |
| 8. Productos en fabricación | `CONPROD` | `COSTOS.NUMCLI` (se calcula de `CODCLI`) | Nada | — |
| 9. Manejo directo del archivo de OP | `MANDIROP` | `COSTOS` (`CANORD`, `ACTUALIZAD`, `FACTORCUI`) | Sin columna: el estado de la OP no existe en SQL (3.7) | — |
| 0. Anulación de OP | `ANUORDPR` | Borra en 5 archivos, devuelve saldos y agrega reversos en `MOVPRSEM` | Ver 3.6 | Alta |
| Z. Ubicación de las OP | `UBIORD` | `COSTOS` (`CORTE`, `SELLADO`, `RASGUE`, `OBS`) | Sin columna | — |

### 4. Costos de producción (`PROG4`)

| Opción | Rutinas | Graba | En SQL | Dificultad |
|---|---|---|---|---|
| 1. Variación de % de utilidad | `MODPRTE` | `MAEPAR`, `TAREAS` | Igual que `PROG1` opción 1 | Media |
| 4. Actualizar cuadro de costos | `ACTCUACO` | `COSTOS` (`CANFAC`, `COSEST`, `CANORD`, `PREVEN`, `FACTORCUI`) | `cantidadfacturada`, `estimados_ordenes` | Media |
| 5. Actualizar movimientos de MP y MO | `ACTMPMO` | `MOVPAG` o `MOVCOS`: editor genérico de hasta 14 campos (`FIELD->&(...)`), más borrar y recuperar | `pagos_tareas` (actualizar o borrar) | Alta |
| 6. Listado de movimientos de costos de MP | `LICOMP` | `MOVCOS` (campos derivados) | Sin tabla | — |
| 8. Baja de `MOVCOS` | `DBMP` | Purga `MOVCOS` | Sin tabla | — |
| 9. Baja de `MOVPAG` | `DBMO` | Purga pagos **sin guardar historial** | Pendiente de decisión (sección 7) | — |
| 0. Baja de OP | `DBOP` | Archiva `COSTOS` en `COSTOSaa` y `PAG6030` en `HISPAG63` | Nada | — |
| X. Baja de `MOVIORDE` | `DBMOOP` | Purga `MOVIORDE` | Sin tabla | — |
| Y. Baja de `HISPAG63` | `DBP63` | Archiva en `HISPAGaa` | Nada | — |
| Z. Costos indirectos | `MANCOSIN` | `FACCOSIN`, `CANMESIN.MEM` | Sin tabla | — |
| 2, 3, 7. Listados | `LISCOSIN`, `LISCOSRE`, `LICOMO1`, `LICOMO2` | Solo temporales | — | — |

### 5. Pago de mano de obra (`PROG5`)

| Opción | Rutinas | Graba | En SQL | Dificultad |
|---|---|---|---|---|
| 1. Generar pagos (diario) | `GENPAGTA`, `MODPAGT1`, `CIEDIATA` | **`GENPAGTA`:** `PAGOSMO` (alta), `PAGDEMAS` (topes), `MAQUINAS.CONTADOR`.<br>**`MODPAGT1`:** corrige o borra pagos del día.<br>**`CIEDIATA`:** copia `PAGOSMO` a `PAGAR` y `MOVPAG`, suma a `COSTOS`, vacía `PAGOSMO`. | **`GENPAGTA`:** crear pago y máquina; actualizar `maquinas.contador`.<br>**`MODPAGT1`:** actualizar o borrar.<br>**`CIEDIATA`:** nada. | Alta |
| 3. Modificación de datos (mensual) | `MODPAGTA` | `MOVPAG` y `PAGAR` (operario, fecha), `PAGDEMAS` | Actualizar `pagos_tareas` | Media |
| 6. Cierre de mes | `CIEMESTA` | Vacía `PAGAR` y `PAGOSMO` | Nada (ver 3.8) | — |
| 7. Archivo de control de pagos | `BAJEX` | Purga `PAGDEMAS` | Sin tabla | — |
| 2 y 4. Comparativo, listado por operario | `CONSTIEC`, `LISOPEAC` | `PAGAR.NUMOPE` (derivado), `PAGAR1` | Nada | — |
| 5 y 8. Listado general, consulta | `LISOPERE`, `CONSUPAG` | Solo temporales | — | — |

### 6. Movimientos de insumos (`PROG6`)

| Opción | Rutinas | Graba | En SQL | Dificultad |
|---|---|---|---|---|
| 1. Grabación de movimientos | `PROG6`, `ADI6`, `ADI6P`, `ADI8`, `VEAPEN` | Cierre de semana (`MOVPRSEM` → `MOVINS<mes>`); altas en `MOVPRSEM`; saldos de `MAINSU`; `INSPEND`; `MOVCOS`; `COSTOS.VALTOT` | Crear en `movimientos_insumos` (+ `_ordenes`, `_documentos`); saldos de `insumos_colores` | Alta |
| 2. Modificación | `MODMOVPR` | `MOVINS<mes>` (`NUMDOC`, `FECHA`) | Actualizar el movimiento y su documento | Media |
| 3. Borrado | `BORMOVPR` | Borra en `MOVINS<mes>` y compacta | Borrar el movimiento. El legado **no** devuelve el saldo. | Media |
| 4 y 5. Visualización y listados | `VISMOVPR`, `MOVIPRO1`, `MOVIPRO2` | Solo temporales | — | — |

### 7, 8 y 9. Procesos (`PROG7`, `PROG8`, `PROG9`)

| Opción | Rutinas | Graba | En SQL | Dificultad |
|---|---|---|---|---|
| 7.1 Batch | `BATMAINS`, `BATINS1`, `BATMP`, `BATMO`, `BATCOS0` | Recalcula acumulados de `MAINSU` y `COSTOS`. `BATCOS0` recrea OP perdidas y su `COSEST`. | Saldos de `insumos_colores`; las OP que recree `BATCOS0` | Alta |
| 7.2 Auditorías | `AUD1` | Solo temporales | — | — |
| 8. Reconstrucción de índices | `PROG8` | Renombra y copia `MAINSU<mes>`, recalcula `CODNUM`, corrige `PAG6030.FECHA` | Nada | — |
| 9.1 Abrir mes | `PROG91` | Crea `MAINSU<mes+1>` y `MOVINS<mes+1>`, pone en cero los acumulados y toma `VRLISTA` de INV | Nada (3.10) | — |
| 9.2 Trasladar saldos | `PROG92` | Recalcula saldos de `MAINSU` desde el mes anterior | Saldos de `insumos_colores` | Alta |

---

## 3. Lo que en SQL significa otra cosa

### 3.1 Registros que se mueven de un archivo a otro

| Paso | Dónde |
|---|---|
| `MOVPRSEM` → `MOVINS<mes>` y se vacía `MOVPRSEM` (cierre de semana) | `PROG6.PRG:116-121` |
| `PAGOSMO` → `PAGAR` y `MOVPAG`, y se vacía `PAGOSMO` (cierre del día) | `CIEDIATA.PRG:48`, `:117`, `:126` |
| `ORDPRTEM` → `HORDPRTE` y se vacía `ORDPRTEM` (al empezar a elaborar OP) | `LIB.PRG:1992-2010` (`SALVAOPT`), llamado en `ELAORDPR.PRG:87` y `ELAORDPE.PRG:110` |
| `PAG6030` → `HISPAG63` | `DBOP.PRG:172` |
| `COSTOS` → `COSTOSaa` y `HISPAG63` → `HISPAGaa` | `DBOP.PRG:139-167`, `DBP63.PRG:111-138` |

En SQL no se hace nada: cada fila ya está en su tabla. Por eso la escritura doble
tiene que identificar cada fila por su **llave natural**, no por "archivo +
número de registro":

| Fila | Llave natural |
|---|---|
| Orden | número y producto |
| Movimiento | fecha, hora, código, color, tipo y documento |
| Pago | operario, fecha, hora, OP y tarea |

### 3.2 Archivos que se reescriben completos

Algunas rutinas ordenan o compactan copiando el archivo a un temporal, borrándolo
y copiándolo de vuelta:

- `MANPROV.PRG:174-177` y `:308-315`
- `MODPERPL.PRG:132-135`
- `CREPERPL.PRG:113`
- `CREINS.PRG:222-256`
- `MODINS.PRG:281-312`
- `PROG8.PRG:52-57`

Cambian todos los números de registro, pero ningún dato. En SQL no se hace nada.
Es una razón más para no usar el número de registro como llave.

`MANMAQ` va más allá: trabaja sobre una copia y, al modificar y al salir,
reescribe `MAQUINAS` completo con esa copia. Para esas rutinas existe la "foto"
(`HG_FOTO`, ya probada; ver [`higuera/LEEME.md`](../../higuera/LEEME.md)): se
envían todos los registros juntos y PostgreSQL deja la tabla igual al DBF.

### 3.3 "Recuperar todo" antes de borrar

Varias rutinas empiezan quitando la marca de borrado a **todo** el archivo y solo
después borran lo que les toca:

| Rutina | Archivos |
|---|---|
| `ANUORDPR.PRG:40-52` | `ORDPRTEM`, `COSTOS`, `INSPEND`, `MOVCOS` |
| `BORORDCO.PRG:15` | `ORDCOM` |
| `DBMP.PRG:14` | `MOVCOS` |
| `DBMO.PRG:14` | `MOVPAG` |
| `DBOP.PRG:17` | `COSTOS` |
| `DBP63.PRG:15` | `HISPAG63` |
| `DBMOOP.PRG:59` | `MOVIORDE` |
| `BAJEX.PRG:126` | `PAGDEMAS` |
| `PROG1.PRG:316`, `:333` | El archivo abierto en el *Browse* |

Un registro marcado como borrado pero todavía no compactado **revive** en el
DBF. Si SQL ya lo borró, quedan distintos. La escritura doble tiene que tratar
el "recuperar" como una nueva alta, o borrar en SQL solo cuando el DBF se
compacta.

### 3.4 Cambios de código (llave primaria)

| Rutina | Qué cambia | Dónde |
|---|---|---|
| `MODPERPL` | Código del operario | `RUTMODPL.PRG:28`, `MODPERPL.PRG:105` |
| `MODPRTE` | Código del producto y sus `TAREAS` | `MODPRTE.PRG:125-141` |
| `MODINS` | Código, línea y número del insumo | `MODINS.PRG:174` |
| `CAMCOD` | Cambio masivo de códigos de insumo, con la tabla `BASE2` de código viejo → nuevo | `CAMCOD.PRG:191-239` |
| `CAMCODIN` | El mismo cambio, pero en la lista de materiales | `CAMCODIN.PRG:366` |

`CAMCOD` cambia el código en los archivos que lista `BASE1`: `MAINSU`, `MOVINS`,
`MOVPRSEM`, `INSPEND`, `MOVCOS`, `ORDCOM`, `ORDPRTEM`, `MAINSBAK` y `MAINSUBK`.
**No** lo cambia en `HORDPRTE` ni en las OP archivadas.

En PostgreSQL ninguna llave foránea tiene `ON UPDATE CASCADE`. Cambiar un código
que ya tiene pagos, movimientos o renglones obliga a actualizar las tablas hijas
en orden, o a agregar `CASCADE` a esas llaves.

### 3.5 Saldos y acumulados

**`MAINSU`** guarda `SALDOUNI`, `SALDOPES` y 18 acumulados (9 del mes y 9 del
año).

- Los escriben: `ACELAOR`, `GRAENTOC`, `PROG6`, `VEAPEN` y `ANUORDPR`.
- Los recalculan: `BATMAINS`/`BATINS1` (`PROG7`) y `PROG92`.

Mientras el DBF mande, lo seguro es **copiar** a `insumos_colores` el saldo y el
promedio que quedó en el DBF. No conviene recalcularlos en SQL. Los triggers
propuestos I2 e I3 (`DB_FASOR/Triggers Base de Datos Produccion.md`) tienen que
quedar apagados para lo que llega del legado. Si no, el saldo se sumaría dos
veces.

**`COSTOS`** guarda `PAGO` y `MINUTOS` (los escriben `CIEDIATA` y `BATMO`) y
`VALTOT` (lo escriben `PROG6` y `BATMP`). En SQL esos totales no se guardan: se
suman de los pagos y de los movimientos.

### 3.6 Anulación de OP y números reutilizados

`ANUORDPR` hace cuatro cosas:

1. Borra la OP en `COSTOS`, `ORDPRTEM`, `INSPEND`, `MOVCOS` y `PAG6030`.
2. Copia los consumos de la OP con la cantidad en negativo.
3. Devuelve esas cantidades a los saldos de `MAINSU`.
4. Agrega esas copias como movimientos nuevos de reverso en `MOVPRSEM`
   (`ANUORDPR.PRG:150-240`).

En SQL la orden tiene tablas hijas (renglones, movimientos ligados, pagos) y las
llaves foráneas no tienen `CASCADE`. Además, el número de una OP anulada vuelve a
usarse para otra: la migración encontró 36 pagos de octubre de 2024 que apuntan a
OP anuladas cuyo número se reutilizó. Hay que decidir qué hacer (sección 7).

### 3.7 Ediciones libres

- **`PROG1` opción 9, Browse de archivos** (`PROG1.PRG:181-342`). Con la clave
  `DATO` se puede abrir **cualquier** DBF, cambiar cualquier campo y borrar
  registros.
- **`PROG3` opción 9, Manejo directo del archivo de OP** (`MANDIROP`).

Ninguna rutina de negocio se entera de estos cambios. Solo un gancho en el
controlador de datos (RDD) de Harbour los vería. Recomendación: en la versión
Harbour, dejar el *Browse* de solo lectura o quitarlo.

### 3.8 Vaciados que no son borrados

| Archivo vaciado | Rutina |
|---|---|
| `PAGOSMO` | `CIEDIATA`, `CIEMESTA` |
| `PAGAR` | `CIEMESTA` |
| `MOVPRSEM` | Cierre de semana de `PROG6` |
| `ORDPRTEM` | `SALVAOPT` |

En SQL no se borra nada.

Cuidado con un caso: `CIEMESTA` vacía `PAGOSMO` aunque no se haya cerrado el
día. Los pagos del día se pierden en el legado, pero en SQL quedarían
(`CIEMESTA.PRG:43-46`). La comparación periódica entre las dos bases tiene que
mostrar ese caso.

### 3.9 Listados que graban

Algunos listados calculan un campo a partir de otro del mismo registro y lo
guardan:

| Rutina | Campo que graba |
|---|---|
| `LISVALPR.PRG:71` | `COSTOS.LETORD` |
| `CONPROD.PRG:14` | `COSTOS.NUMCLI` |
| `LICOMP.PRG:16` | `MOVCOS.NUMORD`/`CODNUM` |
| `CONSTIEC.PRG:16`, `LISOPEAC.PRG:16` | `PAGAR.NUMOPE` |
| `CIEDIATA.PRG:120-131` | `MOVPAG.PROMREAL`/`LOGRPROM` |

En SQL no hay nada que hacer.

### 3.10 Mes de trabajo y archivos por mes

`PROG91` (abrir mes) hace lo siguiente:

- copia `MAINSU<mes>` a `MAINSU<mes+1>`;
- pone en cero los acumulados del mes, y en enero también los del año;
- crea `MOVINS<mes+1>` vacío;
- toma `VRLISTA` del inventario de INV.

El mes de trabajo vive en `ZMES.DAT` y puede ir atrasado respecto del
calendario.

SQL no guarda saldos por mes, así que abrir el mes no cambia nada.

---

## 4. Rutinas que graban, archivo por archivo

| Archivo | Rutinas |
|---|---|
| `COSTOS` | `ACELAOR`, `ACTCUACO`, `ANUORDPR`, `BATCOS0`, `BATMO`, `BATMP`, `CIEDIATA`, `CONPROD`, `DBOP`, `IMPORDPE`, `IMPORDPR`, `LISVALPR`, `MANDIROP`, `PROG6`, `UBIORD` |
| `ORDPRTEM` / `HORDPRTE` | `ACELAOR`, `ANUORDPR`, `ELAORDPE`, `ELAORDPR`, `RUTPIDIN`, `SALVAOPT` |
| `PAG6030` / `HISPAG63` | `ANUORDPR`, `DBOP`, `DBP63`, `ELAORDPE`, `PROG8` |
| `MOVPRSEM` / `MOVINS<mes>` | `ACELAOR`, `ADI6`, `ADI6P`, `ANUORDPR`, `BORMOVPR`, `GRAENTOC`, `MODMOVPR`, `PROG6` |
| `MAINSU<mes>` / `MAINSBAK` | `ACELAOR`, `ANUORDPR`, `BATINS1`, `BATMAINS`, `BORINS`, `CREINS`, `GRAENTOC`, `MANMAMI`, `MODINS`, `PROG6`, `PROG8`, `PROG91`, `PROG92`, `VEAPEN`, `CAMCOD` |
| `MAEPAR` | `BORINSPR`, `CAMCODIN`, `CREINSPR`, `MANPRTE`, `MODINSPR`, `MODPRTE`, `ORGMAEPA`, `PROG91` |
| `TAREAS` | `BORTAR`, `CRETAR`, `MANPRTE`, `MODPRTE`, `MODTAR` |
| `MAQUINAS` | `GENPAGTA`, `MANMAQ`, `MODNOTMQ` |
| `MAEPERPL` | `BORPERPL`, `CREPERPL`, `MODPERPL` |
| `MAPROV` | `MANPROV` |
| `PAGOSMO` / `PAGAR` / `MOVPAG` | `ACTMPMO`, `CIEDIATA`, `CIEMESTA`, `CONSTIEC`, `DBMO`, `GENPAGTA`, `LISOPEAC`, `MODPAGT1`, `MODPAGTA` |
| Sin tabla en SQL | `INSPEND`: `ACELAOR`, `ANUORDPR`, `GRAENTOC`, `PROG6`, `VEAPEN`.<br>`MOVCOS`: `ACELAOR`, `ACTMPMO`, `ADI8`, `ANUORDPR`, `DBMP`, `LICOMP`.<br>`ORDCOM`: `BORORDCO`, `GRAENTOC`, `GRAORD`, `MODORDCO`, `CAMCOD`.<br>`PAGDEMAS`: `BAJEX`, `GENPAGTA`, `MODPAGT1`, `MODPAGTA`.<br>`FACCOSIN`: `MANCOSIN`.<br>`MOVIORDE`: `DBMOOP`.<br>`TEMPPART`: `BORINSPR`.<br>`PAGAR1`: `LISOPEAC`.<br>`CLIENTE.PRO`: `VEANIV`. |

---

## 5. Lo que no tiene tabla en PostgreSQL

Estos datos quedan solo en el DBF. Si una rutina nueva, que trabaje solo con SQL,
los necesita, primero hay que crearles una tabla.

| Archivo | Qué guarda |
|---|---|
| `INSPEND` | Insumos pendientes: faltantes de existencia al aceptar una OP |
| `MOVCOS` | Cargos de materia prima a la OP |
| `ORDCOM` + `NUMORD.MEM` | Órdenes de compra y su consecutivo |
| `PAGDEMAS` | Topes de pago por operario, OP y tarea |
| `FACCOSIN` + `CANMESIN.MEM` | Costo indirecto por mes |
| `MAINSBAK`, `MAINSUBK` | Copias de respaldo del maestro de insumos |
| `TEMPPART`, `PAGAR1` | Archivos de trabajo de una rutina |
| `MOVIORDE` | Copia de las entradas de producto terminado del sistema INV. PRO solo la purga. |
| `CLIENTE.PRO` | Usuarios y niveles de acceso. `VEANIV` graba la fecha de la última entrada. |
| Variables `.MEM` | Salario mínimo, costos directos, porcentajes, IVA, horas del mes, mínimos y máximos, OP excluidas, mes de trabajo (`ZMES.DAT`) |
| Campos sin columna | En `COSTOS`: cliente, precio de venta, estado de la OP, ubicación.<br>En `MAINSU`: mínimos, máximos, acumulados.<br>En `MOVINS`: proveedor, factura, `COSPRO`.<br>En `MAEPAR`: `VRLISTA`, porcentajes.<br>En `MAQUINAS`: notas.<br>En `MAEPERPL`: zona, fecha de ingreso. |

---

## 6. Piloto propuesto: Personal de planta

**Por qué este:**

- Tiene 10 registros y 3 rutinas, todas en `PROG1` opción 8.
- No tiene acumulados y no mueve registros entre archivos. La reescritura
  completa del archivo al terminar no le importa a SQL.
- Prueba las tres operaciones (crear, cambiar, borrar) y los casos difíciles de
  las llaves: el cambio de código y el borrado de un operario que tiene pagos.

| Rutina | Qué hace en el DBF | Qué debe hacer en SQL |
|---|---|---|
| `CREPERPL` | Alta en `MAEPERPL` (`CREPERPL.PRG:84`) | Crear el operario |
| `MODPERPL` | Cambia todos los campos, **incluido el código** (`MODPERPL.PRG:105`) | Actualizar. Si cambió el código, ver el caso 1. |
| `BORPERPL` | Borra y compacta | Borrar. Si tiene pagos, ver el caso 2. |

**Correspondencia de campos** (tomada de `MIGRACION/sql/20_catalogos.sql`):

| `MAEPERPL` | `operarios_planta` |
|---|---|
| `CODIGO` | `codoperario` |
| `CC` | `documentoidentidad` (único) |
| `NOM` | `nombres` |
| `APE` | `apellidos` |
| `DIRECCION` | `direccion` |
| `TELEFONO_1` / `TELEFONO_2` | `contacto` ("tel1 / tel2") |
| — | `contactoemergencia` (vacío) |
| `PUNTOS` | `puntaje` |
| `ZONA`, `FECING` | Sin columna |

**Casos a resolver en el piloto:**

1. **Cambio de código de un operario con pagos.** `pagos_tareas.codoperario` no
   tiene `ON UPDATE CASCADE`.
2. **Borrado de un operario con pagos.** La llave foránea lo impide. La migración
   conserva a los retirados con datos marcadores. Propuesta: en SQL no se borra;
   se deja el registro y se anota.
3. **`CC` vacío o repetido.** El legado no lo controla, pero `UNIQUE` lo rechaza.
   Un `CC` vacío pasa a `SIN-DOCUMENTO-<código>`, como en la migración. Si está
   repetido, el cambio queda en la bandeja de pendientes y se avisa.

**Cómo se comprueba:** después de cada operación se comparan las dos bases con
el control "operarios" de `MIGRACION/sql/95_verificar.sql`.

**Prueba de concepto:** el piloto ya funciona sobre copias en Linux. El código,
los 11 escenarios y sus resultados están en [`higuera/LEEME.md`](../../higuera/LEEME.md).

---

## 7. Decisiones pendientes

1. **Rama de trabajo:** volver a crear `plan_Higera` a partir de `harbour`.
2. **PC con Windows XP:** lo que graban con Clipper no pasa por la versión
   Harbour. Las opciones son:
   - que en XP solo se consulte;
   - pasar esas PC a Harbour de 32 bits;
   - un proceso que complete el SQL leyendo sus DBF;
   - **(nueva, probada con Harbour)** que también anoten en una bandeja y el
     puente la envíe ([`higuera/LEEME.md`](../../higuera/LEEME.md)). Para esto
     hay que compilar `HIGUERA.PRG` con Clipper y aplicar el mismo parche en
     `main`.
3. **Anulación de OP en SQL** (3.6). Hay dos opciones:
   - borrar la OP y sus hijas, y dejar los movimientos sin vínculo, como hizo la
     migración;
   - agregar a `ordenes_produccion` una columna de estado y marcarla como
     anulada.
4. **Purgas** (`DBMO`, `DBMP`, `DBMOOP`, `BAJEX`). Recomendación: **no** borrar
   en SQL. Las purgas existían para que los DBF no crecieran. Si se acepta, la
   comparación entre bases tiene que excluir lo purgado.
5. **Browse de archivos y manejo directo de OP** en la versión Harbour: dejarlos
   de solo lectura, quitarlos o vigilarlos (3.7).
6. **Saldos de insumos:** copiarlos del DBF (recomendado) y dejar apagados los
   triggers I2 e I3 mientras el DBF mande (3.5).
7. **Archivos sin tabla** (sección 5): cuáles necesitan tabla nueva para las
   funcionalidades que vienen.
8. **Programa INV/FAC:** las tablas de clientes, productos y movimientos de
   producto vienen de ese otro programa.

---

## 8. Cómo se hizo y cómo regenerarlo

Los scripts de [`herramientas/`](herramientas) leen los `.PRG` y hacen esto:

1. Separan cada procedimiento.
2. Siguen qué archivo está abierto en cada área de trabajo. Las rutinas `A*()`
   de `LIB.PRG` abren cada archivo siempre en la misma área: `COSTOS` en la 13,
   `MAINSU` en la 2, etc.
3. Anotan cada escritura: `DBAPPEND`, `FIELD->` (también los nombres dinámicos
   `FIELD->&(...)`), `DBDELETE`, `DBRECALL`, `DBEVAL` masivos, `__DBZAP`/`SAP`,
   `__DBPACK`, `APPEND FROM`, `COPY TO`, `SORT TO`, `COPY STRUCTURE`, `FERASE`,
   `FRENAME`, `__COPYFILE` y `SAVE TO` de variables.
4. Cuando el seguimiento duda, asignan cada bloque de campos al archivo cuya
   estructura real tiene todos esos campos. Así se corrigieron, por ejemplo, los
   saldos de `MAINSU` que `ACELAOR` y `GRAENTOC` graban entre otras aperturas.

**Límites:**

- El seguimiento no ve el flujo de control. Lo dudoso se revisó a mano
  (`IMPORDPR`, `IMPORDPE`, `UBIORD`, `CONPROD` y `MOVIPRO1` trabajan sobre
  copias temporales).
- Los archivos que se eligen en tiempo de ejecución aparecen como tales:
  `CAMCOD` con la lista `BASE1`, y el *Browse*.

Columnas de `escrituras.csv`:

| Columna | Contenido |
|---|---|
| `archivo_prg`, `procedimiento`, `linea` | Dónde está la escritura |
| `operacion` | `ALTA`, `CAMPO`, `BORRADO`, `RECUPERA`, `MASIVO_*`, `ZAP`, `PACK`, `APPEND_FROM`, `COPY_TO`, `SORT_TO`, `COPY_STRUCT`, `FERASE`, `FRENAME`, `COPYFILE`, `MSAVE` |
| `destino`, `origen` | Archivo que se graba; de dónde vienen los datos en copias y `APPEND FROM` |
| `campos`, `condicion` | Campos que se graban y condición de los procesos masivos |
| `dbf_negocio` | `S` si el destino es un archivo del negocio; `N` si es temporal, índice o `.MEM` |
| `atribucion` | Cómo se decidió el archivo: `seguimiento`, `area_fija`, `por_campos`, `revisado a mano` |

Para regenerar:

```bash
docs/higuera/herramientas/regenerar.sh   # usa los .PRG del repositorio y los DBF de DB_FASOR
```
