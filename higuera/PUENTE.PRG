/* ------ PUENTE.PRG ------
   Puente de la escritura doble: envia a PostgreSQL las bandejas que anotan
   los PC del sistema PRO (ver HIGUERA.PRG).

   Se usa cuando los PC no se conectan a la base (PC con XP o Windows 7, o para
   no poner la contrasena de la base en cada PC): cada PC solo anota en su
   bandeja, en una carpeta compartida, y este programa, en un solo equipo
   (el servidor), las envia.

      PUENTE <carpeta_de_bandejas> [segundos]     repite cada N segundos (5)
      PUENTE <carpeta_de_bandejas> 0              una sola pasada

   Toma CONEXION y REINTENTO de HIGUERA.INI en la carpeta desde donde se
   ejecuta.  Se detiene con Esc o creando el archivo PUENTE.ALTO en esa
   carpeta.  Escribe una linea por pasada en la que hubo envios o errores.

   Tiene que bloquear los archivos igual que el programa PRO (esquema de
   CA-Clipper), porque comparte las bandejas con los PC que las estan anotando.
*/

#include "dbinfo.ch"
#include "inkey.ch"
#include "set.ch"

REQUEST DBFNTX
REQUEST HB_CODEPAGE_ES850

PROCEDURE Main( cCarpeta, cSegundos )

   LOCAL nSegundos, aTotal, nPasadas := 0, nEnviados := 0

   SET( _SET_DBFLOCKSCHEME, DB_DBFLOCK_CLIPPER )
#ifdef __PLATFORM__UNIX
   SET( _SET_FILECASE, "UPPER" )        // en Linux: nombres en mayusculas, como en Windows
#endif
   RDDSETDEFAULT( "DBFNTX" )
   HB_CDPSELECT( "ES850" )

   IF EMPTY( cCarpeta )
      ? "uso: PUENTE <carpeta_de_bandejas> [segundos]"
      ERRORLEVEL( 2 )
      RETURN
   ENDIF
   nSegundos := IIF( EMPTY( cSegundos ), 5, VAL( cSegundos ) )
   FERASE( "PUENTE.ALTO" )

   ? Registro( "puente iniciado: " + cCarpeta + IIF( nSegundos > 0, ", cada " + ;
       hb_ntos( nSegundos ) + " s", ", una pasada" ) )

   DO WHILE .T.
      aTotal := HG_PUENTE( cCarpeta )
      nPasadas++
      nEnviados += aTotal[ 2 ]
      IF aTotal[ 2 ] + aTotal[ 4 ] > 0 .OR. nSegundos == 0
         ? Registro( hb_ntos( aTotal[ 1 ] ) + " bandejas: " + hb_ntos( aTotal[ 2 ] ) + " enviados, " + ;
             hb_ntos( aTotal[ 3 ] ) + " pendientes, " + hb_ntos( aTotal[ 4 ] ) + " con error" )
      ENDIF
      IF nSegundos <= 0 .OR. FILE( "PUENTE.ALTO" )
         EXIT
      ENDIF
      HB_IDLESLEEP( nSegundos )
      IF INKEY() == K_ESC .OR. FILE( "PUENTE.ALTO" )
         EXIT
      ENDIF
   ENDDO

   ? Registro( "puente detenido: " + hb_ntos( nPasadas ) + " pasadas, " + hb_ntos( nEnviados ) + " enviados" )

RETURN

STATIC FUNCTION Registro( cTexto )

RETURN DTOC( DATE() ) + " " + TIME() + "  " + cTexto
