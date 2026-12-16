# Escritura doble DBF + PostgreSQL (higuera estranguladora)

El programa PRO sigue trabajando con sus DBF exactamente igual. Además, cada
rutina que viene del legado avisa a PostgreSQL de lo que grabó, para que la base
nueva esté al día y las funcionalidades nuevas puedan trabajar solo con SQL.

El inventario de qué rutina graba qué está en
[`docs/higuera/INVENTARIO_ESCRITURAS.md`](../docs/higuera/INVENTARIO_ESCRITURAS.md).

## Cómo funciona

```
 rutina del legado (CREPERPL...)
   │  1. graba el DBF, como siempre
   │  2. HG_ENVIAR("MAEPERPL", "ALTA", WCOD)          ← una línea nueva
   ▼
 HIGUERA.PRG
   │  3. anota la grabación en la bandeja local (BANDEJA.DBF), con el
   │     registro completo en JSON  → no se pierde aunque se caiga la red
   │  4. envía lo pendiente de la bandeja, en orden
   ▼
 PostgreSQL: legado.recibir(...)                      (sql/01_legado.sql)
   │  5. lo guarda en legado.bitacora (una fila por grabación)
   │  6. lo aplica con la regla del archivo           (sql/10_maeperpl.sql, ...)
   ▼
 public.operarios_planta  (y las demás tablas, a medida que se escriban reglas)
```

Algunas rutinas no graban registro por registro. Por ejemplo, `MANMAQ` trabaja
sobre una copia y reescribe todo `MAQUINAS.DBF`. Esas rutinas llaman a
`HG_FOTO("MAQUINAS")` y envían todos los registros juntos. PostgreSQL aplica
cada uno y borra los que vinieron del legado y ya no están. Nunca borra lo que
creó el sistema nuevo.

Garantías del diseño:

- **El legado nunca se entera de un problema de SQL.** El DBF ya quedó grabado
  y `HG_ENVIAR` atrapa cualquier error. Si el servidor no responde, la
  grabación queda en la bandeja y se envía después. Mientras el servidor esté
  caído, se vuelve a intentar a lo sumo una vez por minuto.
- **Nada se aplica dos veces.** Cada envío lleva el nombre del PC y un
  identificador; si llega repetido, PostgreSQL contesta `repetido`.
- **Un envío atrasado no pisa uno más nuevo.** Por ejemplo, de un PC que estuvo
  sin red: queda `obsoleto`.
- **Lo que no se puede aplicar queda registrado.** Queda `rechazado`, con el
  motivo. Se vuelve a aplicar con `SELECT legado.reaplicar();` cuando se
  corrija. Un archivo sin regla todavía queda `pendiente`, así que se puede
  empezar a recibir antes de escribir la regla.
- **Las columnas que solo tiene el sistema nuevo no se pisan.** Por ejemplo,
  `contactoemergencia`.
- **Una regla da lo mismo que volver a migrar con los DBF de ese momento.** Por
  eso se puede verificar comparando el DBF con la tabla (`prueba/paridad.py`).
- **Sin `HIGUERA.INI`, o con `ACTIVO=N`, el programa queda igual que hoy.**

## Archivos

| Archivo | Qué es |
|---|---|
| `HIGUERA.PRG` | Módulo para el programa: `HG_ENVIAR`, `HG_FOTO`, `HG_REENVIAR`, `HG_ACTIVO`, y `HG_PUENTE` para el puente. La parte que anota en la bandeja usa solo funciones de Clipper 5.2; esto **no se ha probado** con el compilador de Clipper. El envío a PostgreSQL es solo de Harbour y usa la librería `hbpgsql`. Si se compila con `-DHG_SOLO_BANDEJA` (`-prgflag=-DHG_SOLO_BANDEJA` en hbmk2), solo anota y no necesita `hbpgsql` ni `libpq.dll`. |
| `PUENTE.PRG` | Programa puente: envía las bandejas de todos los PC desde un solo equipo. |
| `sql/01_legado.sql` | Esquema `legado`: tablas `bitacora`, `vigencia`, `archivos` y `parametros` (zona horaria de los PC); funciones `recibir`, `aplicar`, `aplicar_foto` y `reaplicar`; vista `resumen`. |
| `sql/10_maeperpl.sql` | Regla del piloto: `MAEPERPL.DBF` → `operarios_planta`. |
| `sql/20_maquinas.sql` | Regla de `MAQUINAS.DBF` → `maquinas`. |
| `parches/piloto_personal_planta.patch` | Las 4 líneas que se agregan a `CREPERPL`, `MODPERPL` y `BORPERPL`. **No está aplicado.** |
| `parches/maquinas.patch` | Las 4 líneas que se agregan a `MANMAQ` y `GENPAGTA`. **No está aplicado.** |
| `prueba/` | Prueba de concepto en Linux, sobre copias. `paridad.py` compara un DBF con su tabla. |

## Prueba de concepto (2026-11-24)

```bash
higuera/prueba/preparar_prueba.sh /tmp/higuera   # recrea la base higuera_prueba y copia MAEPERPL.DBF
higuera/prueba/correr_prueba.sh   /tmp/higuera   # 11 escenarios + paridad final
higuera/prueba/preparar_prueba.sh /tmp/higuera   # (otra vez, para empezar limpio)
higuera/prueba/correr_puente.sh   /tmp/higuera   # dos PC sin conexion + el puente
higuera/prueba/preparar_prueba.sh /tmp/higuera
higuera/prueba/correr_maquinas.sh /tmp/higuera   # MANMAQ (FOTO) y GENPAGTA (contador)
```

`preparar_prueba.sh` hace esto:

- Borra y vuelve a crear la base `higuera_prueba`. Solo acepta nombres que
  empiecen así, como protección.
- La llena con una copia del esquema `public` de `produccion_migracion_prueba`,
  que solo se lee.
- Trabaja con **copias** de `MAEPERPL.DBF` y `MAQUINAS.DBF`. Como la carpeta
  de datos no tiene `MAQUINAS.DBT`, en la copia las notas quedan vacías.
- No toca `produccion` ni los DBF reales.

Resultado con Harbour 3.2 para Linux, `hbpgsql` y PostgreSQL 17:

| # | Escenario | Resultado en PostgreSQL |
|---|---|---|
| 1 | Alta del operario 50, con tilde y eñe (`ANDRÉS PIÑEROS`) | Creado; los acentos llegan bien desde la página 850 |
| 2 | Cambio de nombre y puntaje | Actualizado |
| 3 | Cambio de código 50 → 51, sin pagos | El 51 queda con los datos y el 50 desaparece |
| 4 | Borrado del 51, sin pagos | Borrado |
| 5 | Cambio de código 72 → 73; el 72 tiene 221 pagos | El 73 queda con los datos. El 72 queda como *retirado*, igual que en la migración, y sus pagos no se tocan. |
| 6 | Borrado del 58, que tiene 746 pagos | Queda como *retirado* |
| 7 | Alta con el documento de otra operaria (el legado lo permite) | `rechazado` por la restricción `UNIQUE`; el motivo queda en la bitácora |
| 8 | Servidor caído durante un alta | Queda pendiente en la bandeja; al volver el servidor se envía y se aplica |
| 9 | El mismo envío llega dos veces | `repetido`; no se aplica otra vez |
| 10 | Llega tarde un cambio grabado una hora antes en otro PC | `obsoleto`; no pisa el dato más nuevo |
| 11 | Modo puente: el PC no tiene `CONEXION` y solo anota | Queda pendiente en la bandeja; otro proceso la envía y se aplica |

**Paridad final** entre `MAEPERPL.DBF` y `operarios_planta`: 1 diferencia, la
del escenario 7, que es la esperada y queda registrada.

**Tiempo:** unos 28 ms por grabación con el envío y unos 8 ms sin él, con un
proceso y una conexión nuevos en cada prueba. En el programa la conexión se
reutiliza.

### Prueba del puente

Dos PC, `CAJA1` y `XP01` (el segundo hace de PC con XP), comparten el mismo
`MAEPERPL.DBF`. Ninguno se conecta a la base: cada uno anota en su bandeja de
una carpeta compartida (`BANDEJA=../bandejas/%EQUIPO%.DBF`). El puente corre
aparte, con la conexión.

| # | Escenario | Resultado |
|---|---|---|
| 1 | Los dos PC graban 3 cambios sin conexión | Nada en la base; quedan en `CAJA1.DBF` y `XP01.DBF` |
| 2 | Una pasada del puente | 2 bandejas, 3 enviados, aplicados |
| 3 | Puente cada segundo mientras los dos PC graban 25 cambios cada uno | 50 enviados. Queda el último nombre de cada operario. Demora de 0,76 s en promedio y 0,99 s como máximo. |
| 4 | Un PC que además envía directo, con el puente andando a la vez | 20 cambios, ninguno aplicado dos veces |

En total llegaron 73 grabaciones, 73 distintas y todas aplicadas. Quedaron 0
pendientes en las bandejas y **0 diferencias** entre el DBF y la tabla.

Además, el mismo programa compilado con `-DHG_SOLO_BANDEJA` (sin `libpq`) anotó
un alta en su bandeja aunque tenía `CONEXION`, y otro proceso la envió después.

### Prueba de máquinas (FOTO)

Se hacen las mismas grabaciones que `MANMAQ`: trabaja sobre una copia, reescribe
`MAQUINAS` completo al modificar y al salir, y envía `HG_FOTO`. También las de
`GENPAGTA`, que pone el contador final de cada pago y envía `HG_ENVIAR`.

| # | Escenario | Resultado en PostgreSQL |
|---|---|---|
| 1 | Crear la máquina 20 | Creada, con un ALTA y después una FOTO |
| 2 | Cambiarle el nombre | Actualizada por la FOTO |
| 3 | Cambiarle el código 20 → 21 | La FOTO crea la 21 y borra la 20 |
| 4 | Pago en la 21 (contador 1500) | `contador` = 1500 |
| 5 | Borrar la 21 | Borrada por la FOTO |
| 6 | Borrar la 1, que tiene pagos con contador | Se conserva en SQL y queda marcada como retirada del legado; las FOTO siguientes ya no intentan borrarla |
| 7 | `MANMAQ` abierto mientras otro PC registra un pago en la 5 | El pago sube el contador a 800000. Al salir, `MANMAQ` reescribe con su copia vieja y el contador vuelve a 759819 en el DBF; la FOTO lo lleva igual a SQL. Es el mismo defecto del legado, reflejado fielmente. |

**Paridad final:** 0 diferencias. La máquina 1 se conserva porque tiene pagos y
se informa aparte. Las pruebas de operarios y del puente se volvieron a correr
con estos cambios y dieron lo mismo.

## Lo que falta para llevarlo al programa real

1. **Rama:** aplicar el parche y agregar `HIGUERA.PRG` en `harbour` (o en una
   rama nueva creada desde `harbour`).
2. **Compilar `hbpgsql` para Windows x64** y entregar `libpq.dll` con sus
   dependencias junto a `PRO.exe`. Hay una restricción:
   [PostgreSQL 16 en adelante exige Windows 10](https://www.postgresql.org/about/news/postgresql-16-beta-1-released-2643).
   Para las PC con Windows 7 habría que usar la libpq de una versión anterior y
   probarla en esa PC. Una libpq vieja se conecta sin problema a un servidor 17.
3. **Alternativa que evita el punto 2 y cubre las PC con XP: el puente
   (`PUENTE.PRG`, ya probado).** Cada PC solo anota en su bandeja (`ACTIVO=S`
   sin `CONEXION`). Las bandejas van en una carpeta compartida, una por PC. Un
   único programa, en el servidor o en un PC con Windows 10, las envía todas.
   - **Ventajas:** no hay DLL ni contraseña de la base en cada PC, y Clipper
     también puede anotar. Los `PRO.exe` de esas PC se compilan con
     `-DHG_SOLO_BANDEJA`; solo el puente lleva `libpq`.
   - **Costo:** alrededor de un segundo de demora.
   - **Cuidado:** el puente tiene que bloquear los archivos igual que los PC.
     Si corre en Linux sobre la carpeta que comparte Samba, hay que comprobar
     que los bloqueos de Windows y los de Linux se respeten entre sí
     (`posix locking`). Lo más simple es correrlo en un PC con Windows.
4. Llamar `HG_REENVIAR()` al arrancar (en `HBMAIN.PRG`), para enviar lo que
   quedó pendiente. Esto solo aplica a los PC que envían directo.
5. **Zona horaria:** los relojes de los PC tienen que estar bien.
   `legado.parametros` dice en qué zona están; por defecto, `America/Bogota`,
   como en la migración.
6. Siguientes reglas, en orden de dificultad: `MAPROV`, `TAREAS`, `MAEPAR`;
   después, pagos, movimientos y órdenes. Ver la sección 2 del inventario.
   - **`TAREAS`** necesita guardar en `legado` la tabla de equivalencias de
     tareas de la migración (`mapa_tareas`). Hoy vive en el esquema
     `migracion`, que se puede borrar.
   - **Pagos:** al grabar un pago, `GENPAGTA` sabe en qué máquina se hizo
     (`WCODMAQ`), pero el DBF no lo guarda; la migración tuvo que adivinarla
     encadenando contadores. La escritura doble puede mandarla como un dato
     más del envío.

## Para revisar en la base

```sql
SELECT * FROM legado.resumen;                                          -- que llego y como quedo
SELECT * FROM legado.bitacora WHERE estado IN ('rechazado','pendiente') ORDER BY grabado;
SELECT legado.reaplicar();                                             -- despues de corregir una regla
```
