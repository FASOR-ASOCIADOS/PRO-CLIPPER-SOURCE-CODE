/* ------ PRUEBA.PRG ------
   Prueba de concepto de la escritura doble con el piloto de personal de
   planta (MAEPERPL.DBF -> operarios_planta).

   Hace sobre una COPIA de MAEPERPL.DBF las mismas grabaciones que CREPERPL,
   MODPERPL y BORPERPL (misma area, mismo modo de apertura, mismos campos) y
   despues llama a HG_ENVIAR exactamente donde iria en la rutina modificada.
   Se ejecuta en la carpeta que tiene la copia del DBF y HIGUERA.INI.

      prueba alta     <cod> <cc> <nombre> <apellido> <telefono> <puntos>
      prueba cambio   <cod> <cod_nuevo> <nombre> <puntos>
      prueba borra    <cod>
      prueba reenviar
      prueba bandeja

   Maquinas (MAQUINAS.DBF -> maquinas), como MANMAQ y GENPAGTA:

      prueba maq_crea      <cod> <nombre> <contador>
      prueba maq_modifica  <cod> <cod_nuevo> <nombre>
      prueba maq_borra     <cod>
      prueba contador      <cod> <valor>        (como GENPAGTA al pagar)
      prueba maq_carrera   <cod> <valor>        (MANMAQ abierto mientras otro PC paga)
*/

#include "dbinfo.ch"
#include "set.ch"

REQUEST DBFNTX
REQUEST HB_CODEPAGE_ES850

MEMVAR WNOMUSU, WCOD, WCODANT, WCODMAQ

PROCEDURE Main( cAccion, p1, p2, p3, p4, p5, p6 )

   SET( _SET_DBFLOCKSCHEME, DB_DBFLOCK_CLIPPER )
   SET( _SET_FILECASE, "UPPER" )        // en Linux: nombres en mayusculas, como en Windows
   RDDSETDEFAULT( "DBFNTX" )
   HB_CDPSELECT( "ES850" )

   PUBLIC WNOMUSU := " USUARIO DE PRUEBA"
   PUBLIC WCOD := SPACE( 2 ), WCODANT := SPACE( 2 ), WCODMAQ := SPACE( 2 )

   cAccion := LOWER( HB_DEFAULTVALUE( cAccion, "" ) )
   DO CASE
   CASE cAccion == "alta"
      Alta( p1, p2, p3, p4, p5, VAL( HB_DEFAULTVALUE( p6, "0" ) ) )
   CASE cAccion == "cambio"
      Cambio( p1, p2, p3, VAL( HB_DEFAULTVALUE( p4, "0" ) ) )
   CASE cAccion == "borra"
      Borra( p1 )
   CASE cAccion == "reenviar"
      ? "pendientes despues de reenviar:", HG_REENVIAR()
   CASE cAccion == "bandeja"
      Bandeja()
   CASE cAccion == "repetir"
      Repetir()
   CASE cAccion == "atrasado"
      Atrasado( p1, p2 )
   CASE cAccion == "maq_crea"
      MaqCrea( p1, p2, VAL( HB_DEFAULTVALUE( p3, "0" ) ) )
   CASE cAccion == "maq_modifica"
      MaqModifica( p1, p2, p3 )
   CASE cAccion == "maq_borra"
      MaqBorra( p1 )
   CASE cAccion == "contador"
      Contador( p1, VAL( HB_DEFAULTVALUE( p2, "0" ) ) )
   CASE cAccion == "maq_carrera"
      MaqCopia()
      Contador( p1, VAL( HB_DEFAULTVALUE( p2, "0" ) ) )
      ? "MANMAQ sale y reescribe MAQUINAS con su copia (anterior al pago)"
      MaqReescribe()
   OTHERWISE
      ? "uso: prueba alta|cambio|borra|reenviar|bandeja ..."
      ERRORLEVEL( 2 )
   ENDCASE

RETURN

/* Como CREPERPL: abre MAEPERPL en exclusivo (AMAPERE), valida que el codigo
   no exista, agrega y graba los campos. */
STATIC PROCEDURE Alta( cCod, cCC, cNom, cApe, cTel, nPuntos )

   WCOD := PADR( cCod, 2 )
   DBSELECTAREA( 7 )
   DBUSEAREA( .F., NIL, "MAEPERPL", NIL, .F., .F. )
   __DBLOCATE( {|| FIELD->CODIGO == WCOD } )
   IF FOUND()
      ? "ya existe el codigo", WCOD
      DBCLOSEAREA()
      RETURN
   ENDIF
   DBAPPEND()
   FIELD->CODIGO     := WCOD
   FIELD->CODOPE     := VAL( WCOD )
   FIELD->ZONA       := " "
   FIELD->NOM        := HB_UTF8TOSTR( cNom )
   FIELD->APE        := HB_UTF8TOSTR( cApe )
   FIELD->DIRECCION  := "CALLE DE PRUEBA 1"
   FIELD->TELEFONO_1 := cTel
   FIELD->TELEFONO_2 := ""
   FIELD->CC         := cCC
   FIELD->FECING     := DATE()
   FIELD->PUNTOS     := nPuntos
   HG_ENVIAR( "MAEPERPL", "ALTA", WCOD )                 // <-- linea nueva
   DBCLOSEAREA()
   ? "alta", WCOD, "grabada en el DBF"

RETURN

/* Como MODPERPL: busca por codigo, guarda el codigo anterior, permite cambiar
   el codigo (valida que el nuevo no lo tenga otro registro) y graba todos los
   campos. */
STATIC PROCEDURE Cambio( cCod, cCodNuevo, cNom, nPuntos )

   LOCAL nPos

   WCOD := PADR( cCod, 2 )
   DBSELECTAREA( 7 )
   DBUSEAREA( .F., NIL, "MAEPERPL", NIL, .T., .F. )
   __DBLOCATE( {|| FIELD->CODIGO == WCOD } )
   IF ! FOUND()
      ? "no existe el codigo", WCOD
      DBCLOSEAREA()
      RETURN
   ENDIF
   nPos := RECNO()
   WCODANT := WCOD                                       // <-- linea nueva
   WCOD := PADR( cCodNuevo, 2 )
   __DBLOCATE( {|| FIELD->CODIGO == WCOD .AND. RECNO() != nPos } )
   IF FOUND()
      ? "el codigo nuevo ya lo tiene otro operario"
      DBCLOSEAREA()
      RETURN
   ENDIF
   DBGOTO( nPos )
   DO WHILE ! DBRLOCK( nPos )
      INKEY( 0.2 )
   ENDDO
   FIELD->CODIGO := WCOD
   FIELD->CODOPE := VAL( WCOD )
   FIELD->NOM    := HB_UTF8TOSTR( cNom )
   FIELD->PUNTOS := nPuntos
   HG_ENVIAR( "MAEPERPL", "CAMBIO", WCOD, WCODANT )      // <-- linea nueva
   DBCLOSEAREA()
   ? "cambio", WCODANT, "->", WCOD, "grabado en el DBF"

RETURN

/* Como BORPERPL: busca, bloquea, marca como borrado; al final compacta. */
STATIC PROCEDURE Borra( cCod )

   WCOD := PADR( cCod, 2 )
   DBSELECTAREA( 7 )
   DBUSEAREA( .F., NIL, "MAEPERPL", NIL, .T., .F. )
   __DBLOCATE( {|| FIELD->CODIGO == WCOD } )
   IF ! FOUND()
      ? "no existe el codigo", WCOD
      DBCLOSEAREA()
      RETURN
   ENDIF
   DO WHILE ! DBRLOCK( RECNO() )
      INKEY( 0.2 )
   ENDDO
   DBDELETE()
   HG_ENVIAR( "MAEPERPL", "BORRA", WCOD )                // <-- linea nueva
   DBCLOSEAREA()

   DBSELECTAREA( 7 )                                     // como el final de BORPERPL
   DBUSEAREA( .F., NIL, "MAEPERPL", NIL, .F., .F. )
   __DBPACK()
   DBCLOSEAREA()
   ? "borrado", WCOD, "del DBF"

RETURN

/* Simula un reintento de un envio que ya llego: vuelve a marcar como
   pendiente el ultimo envio de la bandeja. */
STATIC PROCEDURE Repetir()

   DBUSEAREA( .T., NIL, "BANDEJA", "BAN", .F., .F. )
   DBGOBOTTOM()
   ? "se vuelve a dejar pendiente el envio", TRIM( BAN->IDLOCAL ), "(", TRIM( BAN->ACCION ), TRIM( BAN->LLAVE ), ")"
   BAN->ESTADO := "P"
   DBCLOSEAREA()

RETURN

/* Simula un PC que estuvo sin red: agrega a la bandeja un cambio del operario
   grabado una hora antes que el ultimo cambio que ya llego. */
STATIC PROCEDURE Atrasado( cCod, cNom )

   DBUSEAREA( .T., NIL, "BANDEJA", "BAN", .F., .F. )
   DBAPPEND()
   BAN->IDLOCAL  := "ATRASADO-" + TRIM( cCod )
   BAN->EQUIPO   := "PC-SIN-RED"
   BAN->GRABADO  := HB_TTOC( HB_DATETIME() - 1 / 24, "YYYY-MM-DD", "HH:MM:SS" )
   BAN->USUARIO  := "OTRO USUARIO"
   BAN->RUTINA   := "MODPERPL"
   BAN->ARCHIVO  := "MAEPERPL"
   BAN->ACCION   := "CAMBIO"
   BAN->LLAVE    := cCod
   BAN->REGISTRO := '{"CODIGO":"' + cCod + '","NOM":"' + cNom + '","APE":"VIEJO","CC":"1","PUNTOS":1}'
   BAN->ESTADO   := "P"
   DBCLOSEAREA()
   ? "agregado un cambio atrasado del operario", cCod

RETURN

STATIC PROCEDURE Bandeja()

   IF ! FILE( "BANDEJA.DBF" )
      ? "no hay bandeja"
      RETURN
   ENDIF
   DBUSEAREA( .T., NIL, "BANDEJA", "BAN", .T., .T. )
   DO WHILE ! EOF()
      ? BAN->ESTADO, BAN->GRABADO, BAN->RUTINA, BAN->ACCION, PADR( BAN->LLAVE, 4 ), PADR( BAN->LLAVEANT, 4 ), ;
        TRIM( BAN->RESPUESTA )
      DBSKIP()
   ENDDO
   DBCLOSEAREA()

RETURN

/* ---------------------------------------------------------------------------
   Maquinas.  MANMAQ copia MAQUINAS a C:\BASURA, trabaja sobre la copia y
   reescribe MAQUINAS con ella al modificar y al salir; al crear graba tambien
   en MAQUINAS directamente.
   --------------------------------------------------------------------------- */
STATIC PROCEDURE MaqCopia()                  // inicio de MANMAQ

   DBSELECTAREA( 22 )                         // AMAQS
   DBUSEAREA( .F., NIL, "MAQUINAS", NIL, .T., .F. )
   __DBCOPY( "BASURA", {}, NIL, NIL, NIL, NIL, .F., NIL )
   DBCLOSEAREA()

RETURN

STATIC PROCEDURE MaqReescribe()              // MANMAQ al modificar y al salir

   DBSELECTAREA( 22 )                         // AMAQE
   DBUSEAREA( .F., NIL, "MAQUINAS", NIL, .F., .F. )
   DBEVAL( {|| DBDELETE() } )
   __DBAPP( "BASURA", {}, NIL, NIL, NIL, NIL, .F., NIL )
   __DBPACK()
   HG_FOTO( "MAQUINAS" )                                 // <-- linea nueva
   DBCLOSEAREA()

RETURN

STATIC PROCEDURE MaqCrea( cCod, cNombre, nContador )

   WCODMAQ := PADR( cCod, 2 )
   MaqCopia()
   DBSELECTAREA( 22 )
   DBUSEAREA( .F., NIL, "BASURA", NIL, NIL, .F. )
   __DBLOCATE( {|| FIELD->CODMAQ == WCODMAQ } )
   IF FOUND()
      ? "ya existe la maquina", WCODMAQ
      DBCLOSEAREA()
      RETURN
   ENDIF
   DBAPPEND()
   MaqCampos( cNombre, nContador )
   DBCLOSEAREA()
   DBSELECTAREA( 22 )                         // AMAQS
   DBUSEAREA( .F., NIL, "MAQUINAS", NIL, .T., .F. )
   DBAPPEND()
   MaqCampos( cNombre, nContador )
   HG_ENVIAR( "MAQUINAS", "ALTA", WCODMAQ )             // <-- linea nueva
   DBCLOSEAREA()
   MaqReescribe()                             // al salir de MANMAQ
   ? "maquina", WCODMAQ, "creada en el DBF"

RETURN

STATIC PROCEDURE MaqCampos( cNombre, nContador )

   FIELD->CODMAQ   := WCODMAQ
   FIELD->NUMMAQ   := VAL( WCODMAQ )
   FIELD->NOMBRE   := HB_UTF8TOSTR( cNombre )
   FIELD->CONTADOR := nContador
   FIELD->ULTMANT  := DATE()
   FIELD->ULTFALLO := DATE()

RETURN

STATIC PROCEDURE MaqModifica( cCod, cCodNuevo, cNombre )

   LOCAL nPos

   WCODMAQ := PADR( cCod, 2 )
   MaqCopia()
   DBSELECTAREA( 22 )
   DBUSEAREA( .F., NIL, "BASURA", NIL, NIL, .F. )
   __DBLOCATE( {|| FIELD->CODMAQ == WCODMAQ } )
   IF ! FOUND()
      ? "no existe la maquina", WCODMAQ
      DBCLOSEAREA()
      RETURN
   ENDIF
   nPos := RECNO()
   WCODMAQ := PADR( cCodNuevo, 2 )
   __DBLOCATE( {|| FIELD->CODMAQ == WCODMAQ .AND. RECNO() != nPos } )
   IF FOUND()
      ? "el codigo nuevo ya lo tiene otra maquina"
      DBCLOSEAREA()
      RETURN
   ENDIF
   DBGOTO( nPos )
   FIELD->CODMAQ := WCODMAQ
   FIELD->NUMMAQ := VAL( WCODMAQ )
   FIELD->NOMBRE := HB_UTF8TOSTR( cNombre )
   DBCLOSEAREA()
   MaqReescribe()                             // MANMAQ reescribe al modificar
   MaqReescribe()                             // y otra vez al salir
   ? "maquina", cCod, "->", WCODMAQ, "modificada en el DBF"

RETURN

STATIC PROCEDURE MaqBorra( cCod )

   WCODMAQ := PADR( cCod, 2 )
   MaqCopia()
   DBSELECTAREA( 22 )
   DBUSEAREA( .F., NIL, "BASURA", NIL, NIL, .F. )
   __DBLOCATE( {|| FIELD->CODMAQ == WCODMAQ } )
   IF ! FOUND()
      ? "no existe la maquina", WCODMAQ
      DBCLOSEAREA()
      RETURN
   ENDIF
   DBDELETE()                                 // MANMAQ borra solo en la copia...
   __DBPACK()
   DBCLOSEAREA()
   MaqReescribe()                             // ...y MAQUINAS cambia al salir
   ? "maquina", WCODMAQ, "borrada del DBF"

RETURN

/* Como GENPAGTA: despues de grabar el pago, pone el contador final. */
STATIC PROCEDURE Contador( cCod, nValor )

   WCODMAQ := PADR( cCod, 2 )
   DBSELECTAREA( 22 )                         // AMAQS
   DBUSEAREA( .F., NIL, "MAQUINAS", NIL, .T., .F. )
   __DBLOCATE( {|| FIELD->CODMAQ == WCODMAQ } )
   IF FOUND()
      DO WHILE ! DBRLOCK( RECNO() )
         INKEY( 0.2 )
      ENDDO
      FIELD->CONTADOR := nValor
      HG_ENVIAR( "MAQUINAS", "CAMBIO", WCODMAQ )         // <-- linea nueva
      ? "contador de la maquina", WCODMAQ, "->", nValor
   ENDIF
   DBCLOSEAREA()

RETURN
