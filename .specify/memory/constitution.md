# Fasor Clipper 5.2 Produccion Constitution

## Core Principles

### I. El sistema original es la referencia

- El comportamiento del PRO.EXE original es el correcto mientras una spec
  aprobada no diga lo contrario.
- Todo cambio de cálculo, pantalla o listado DEBE describir en su spec el antes
  y el después.
- Un error viejo que aparezca durante otro trabajo se anota y se corrige en su
  propia spec. NO se corrige dentro del cambio en curso.

Razón: ningún número cambia en producción sin haber sido aprobado.

### II. Los datos no se arriesgan (NO NEGOCIABLE)

- NO se cambia la estructura de los DBF actuales ni las claves de sus índices.
- Los datos nuevos se guardan en archivos DBF nuevos.
- Toda prueba se hace sobre una copia de los datos, NUNCA sobre producción.

Razón: otros ejecutables pueden estar usando los mismos archivos.

### III. Lo nuevo va en su propio módulo

- Cada función nueva se escribe en un .PRG propio, con nombre de hasta 8
  caracteres, y se agrega a PRO.RMK y a PRO.LNK.
- En los módulos descompilados solo se toca lo mínimo para llamar a lo nuevo o
  corregir el error de la spec. NO se reformatean ni se refactorizan.

Razón: el código recuperado sigue siendo comparable con el original.

### IV. Fidelidad de los fuentes

- Los .PRG se guardan en página de códigos 850 y con fin de línea CRLF.
- Los .BAT, .RMK y .LNK conservan CRLF.
- La regla `* -text` de .gitattributes NO se quita.

Razón: en UTF-8 se rompen acentos, eñes y recuadros; con LF falla la
compilación en XP.

### V. Verificación antes de producción (NO NEGOCIABLE)

Un PRO.EXE solo se instala si cumple todo esto:

1. COMPILAR TODO termina sin errores ni advertencias con Clipper 5.2c.
2. La prueba automática de la spec pasa en el emulador de DOS.
3. La prueba automática pasa también en una PC con Windows XP.
4. La prueba manual de las opciones de menú afectadas, comparada con el EXE
   anterior, queda anotada en la spec.

## Alcance y restricciones técnicas

- Esta constitución rige solo la versión Clipper del sistema PRO, que admite
  correcciones y funciones nuevas.
- CA-Clipper 5.2c + RTLink, para Windows XP de 32 bits o DOS.
- Cada módulo se compila por separado con /M /N.
- Librerías: CLIPPER, EXTEND, DBFNTX y TERMINAL. Agregar otra requiere
  justificarlo en la spec.
- El proyecto se compila en una ruta corta y sin espacios.
- El plan Higuera (escritura doble a PostgreSQL) está en pausa y puede
  cancelarse. Ninguna spec PUEDE depender de la rama del plan Higuera
  (`plan_Higera`).

## Flujo de trabajo

1. Cada cambio sigue el orden spec → plan → tareas → implementación.
2. Cada spec tiene su propia rama, que sale de SpecKit-Integration y vuelve a
   ella cuando está probada.
3. A main solo pasa lo que se instala en producción.
4. Antes de reemplazar un PRO.EXE se respalda el que está en uso.
5. El responsable del proyecto aprueba los cambios e instala el ejecutable.

### Paso a Harbour

- Durante esta etapa los cambios se hacen en Clipper, no en la rama harbour.
- El responsable declara el cierre de la etapa cuando los cambios principales
  están terminados. Entonces el código se importa a Harbour y el desarrollo
  sigue allí.
- El cierre se registra como enmienda a esta constitución.

## Governance

- Esta constitución prevalece sobre cualquier otra práctica del proyecto.
- Responsable del proyecto: Daniel Cruz. Es quien aprueba las enmiendas.
- Cada enmienda se documenta y cambia la versión: MAYOR si quita o redefine un
  principio, MENOR si agrega uno o lo amplía, PARCHE si solo aclara.
- Cada plan DEBE comprobar que cumple estos principios. Toda excepción se
  justifica por escrito en el plan.

**Version**: 1.0.0 | **Ratified**: 2026-12-16 | **Last Amended**: 2026-12-16
