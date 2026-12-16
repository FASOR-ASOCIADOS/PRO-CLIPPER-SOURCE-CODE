/* ------ HIGUERA.PRG ------
   Escritura doble DBF + PostgreSQL (patron de la higuera estranguladora).

   El programa sigue grabando en sus DBF exactamente como antes.  Justo despues
   de grabar, la rutina del legado llama a HG_ENVIAR, con el registro grabado
   como registro actual de su area de trabajo:

      HG_ENVIAR( "MAEPERPL", "ALTA",   WCOD )            && CREPERPL
      HG_ENVIAR( "MAEPERPL", "CAMBIO", WCOD, WCODANT )   && MODPERPL (cambio de codigo)
      HG_ENVIAR( "MAEPERPL", "BORRA",  WCOD )            && BORPERPL

   HG_ENVIAR:
     1. Anota la grabacion en la bandeja local (un DBF), con una copia del
        registro en JSON.  Asi no se pierde aunque se caiga la red o el PC.
     2. Envia a PostgreSQL lo que haya pendiente en la bandeja, en el orden en
        que se grabo (funcion legado.recibir de higuera/sql/01_legado.sql).
        Si el servidor no responde, lo deja pendiente y no vuelve a intentar
        hasta que pase un minuto: el usuario sigue trabajando como siempre.
   Nunca muestra errores ni detiene la rutina que lo llama.

   HG_REENVIAR() envia lo pendiente (al entrar al programa, por ejemplo).
   HG_PUENTE( cCarpeta ) envia las bandejas de todos los PC (programa puente).

   Configuracion: HIGUERA.INI en la carpeta desde donde se ejecuta el programa.
   Si no existe, o tiene ACTIVO=N, HG_ENVIAR no hace nada y el programa queda
   igual que antes.

      ACTIVO=S
      CONEXION=host=servidor dbname=produccion user=pro password=xxx connect_timeout=3
      BANDEJA=C:\PROSQL\BANDEJA.DBF
      REINTENTO=60            (segundos sin intentar despues de una falla)

   Sin CONEXION, el PC solo anota en la bandeja y no se conecta a PostgreSQL:
   es el modo para usar un puente que envie las bandejas de todos los PC.  En
   ese caso conviene un solo HIGUERA.INI para todos, con la bandeja de cada PC
   en una carpeta compartida:

      ACTIVO=S
      BANDEJA=F:\PRO\BANDEJAS\%EQUIPO%.DBF
      EQUIPO=PC01             (opcional; si no, el nombre del PC.  En las PC
                               con XP debe caber en 8 letras: nombre de DOS)

   Compatibilidad: la anotacion en la bandeja usa solo funciones de CA-Clipper
   5.2 para poder compilarse tambien en la version de XP; alli solo se anota y
   otro programa (un puente) envia la bandeja.  El envio a PostgreSQL existe
   solo en Harbour y necesita la libreria hbpgsql (y libpq.dll en el PC).
   Compilando con -DHG_SOLO_BANDEJA el programa solo anota, como en Clipper,
   y no necesita hbpgsql ni libpq.dll: es la forma para las PC que dependen
   del puente (por ejemplo, con Windows 7).

   El JSON se arma solo con caracteres ASCII: los caracteres de la pagina de
   codigos 850 (acentos, enie) se escriben como \uXXXX.  Asi no depende de la
   codificacion de la conexion.
*/

#ifdef __HARBOUR__
   #ifndef HG_SOLO_BANDEJA
      #define HG_CON_SQL          // envio directo a PostgreSQL (hbpgsql)
   #endif
#endif
#ifdef HG_CON_SQL
   #include "postgres.ch"
#endif

STATIC s_lLeido    := .F.     // ya se leyo HIGUERA.INI
STATIC s_lActivo   := .F.
STATIC s_cConexion := ""
STATIC s_cBandeja  := "BANDEJA.DBF"
STATIC s_cEquipo   := ""      // nombre del PC (si no, NETNAME())
STATIC s_nReintento := 60
STATIC s_nFalla    := -1      // SECONDS() de la ultima falla de conexion
STATIC s_pConexion := NIL
STATIC s_aUnicode  := NIL     // pagina 850 (128..255) -> punto de codigo Unicode

/* ---------------------------------------------------------------------------
   HG_ENVIAR( cArchivo, cAccion, cLlave [, cLlaveAnterior ] ) -> lAnotado
   --------------------------------------------------------------------------- */
FUNCTION HG_ENVIAR( cArchivo, cAccion, cLlave, cLlaveAnt )

   LOCAL nArea, cRegistro, cRutina, lAnotado := .F., bError

   HG_CONFIG()
   IF ! s_lActivo
      RETURN .F.
   ENDIF

   cRutina := PROCNAME( 1 )
   nArea := SELECT()

   // Ningun error de aqui puede llegar a la rutina del legado: ya grabo su DBF.
   bError := ERRORBLOCK( {| oError | BREAK( oError ) } )
   BEGIN SEQUENCE
      // La imagen se toma antes de cambiar de area: es el registro recien grabado.
      cRegistro := IIF( USED(), HG_REGISTRO(), "" )
      lAnotado := HG_ANOTAR( cArchivo, cAccion, cLlave, cLlaveAnt, cRegistro, cRutina )
#ifdef HG_CON_SQL
      IF ! EMPTY( s_cConexion )
         HG_DESPACHAR( s_cBandeja )
      ENDIF
#endif
   RECOVER
#ifdef HG_CON_SQL
      s_pConexion := NIL
      s_nFalla := SECONDS()
#endif
   END SEQUENCE
   ERRORBLOCK( bError )

   IF SELECT( "HGBANDEJA" ) > 0
      HGBANDEJA->( DBCLOSEAREA() )
   ENDIF
   SELECT ( nArea )

RETURN lAnotado

/* ---------------------------------------------------------------------------
   HG_REENVIAR() -> nPendientes que quedaron en la bandeja (-1 si no se pudo)
   --------------------------------------------------------------------------- */
FUNCTION HG_REENVIAR()

   LOCAL nArea := SELECT(), nPendientes, bError

   HG_CONFIG()
   IF ! s_lActivo
      RETURN 0
   ENDIF

#ifdef HG_CON_SQL
   bError := ERRORBLOCK( {| oError | BREAK( oError ) } )
   BEGIN SEQUENCE
      s_nFalla := -1        // intento ya, aunque haya fallado hace poco
      nPendientes := HG_DESPACHAR( s_cBandeja )[ 2 ]
   RECOVER
      s_pConexion := NIL
      s_nFalla := SECONDS()
      nPendientes := -1
   END SEQUENCE
   ERRORBLOCK( bError )
#else
   bError := NIL
   nPendientes := 0        // en Clipper solo se anota; el puente envia
#endif

   IF SELECT( "HGBANDEJA" ) > 0
      HGBANDEJA->( DBCLOSEAREA() )
   ENDIF
   SELECT ( nArea )

RETURN nPendientes

/* ---------------------------------------------------------------------------
   HG_FOTO( cArchivo ) -> lAnotado
   Para las rutinas que reescriben el archivo completo (por ejemplo MANMAQ):
   con el archivo recien reescrito abierto en el area actual, envia todos sus
   registros no borrados en un solo envio (accion FOTO).  PostgreSQL aplica
   cada uno y borra los que vinieron del legado y ya no estan.  Deja el
   registro actual donde estaba.
   --------------------------------------------------------------------------- */
FUNCTION HG_FOTO( cArchivo )

   LOCAL nArea, nRegistro, cRegistros, cRutina, lPrimero, lAnotado := .F., bError

   HG_CONFIG()
   IF ! s_lActivo
      RETURN .F.
   ENDIF

   cRutina := PROCNAME( 1 )
   nArea := SELECT()

   bError := ERRORBLOCK( {| oError | BREAK( oError ) } )
   BEGIN SEQUENCE
      IF USED()
         nRegistro := RECNO()
         cRegistros := "["
         lPrimero := .T.
         DBGOTOP()
         DO WHILE ! EOF()
            IF ! DELETED()
               cRegistros := cRegistros + IIF( lPrimero, "", "," ) + HG_REGISTRO()
               lPrimero := .F.
            ENDIF
            DBSKIP()
         ENDDO
         cRegistros := cRegistros + "]"
         DBGOTO( nRegistro )
         lAnotado := HG_ANOTAR( cArchivo, "FOTO", "*", "", cRegistros, cRutina )
#ifdef HG_CON_SQL
         IF ! EMPTY( s_cConexion )
            HG_DESPACHAR( s_cBandeja )
         ENDIF
#endif
      ENDIF
   RECOVER
#ifdef HG_CON_SQL
      s_pConexion := NIL
      s_nFalla := SECONDS()
#endif
   END SEQUENCE
   ERRORBLOCK( bError )

   IF SELECT( "HGBANDEJA" ) > 0
      HGBANDEJA->( DBCLOSEAREA() )
   ENDIF
   SELECT ( nArea )

RETURN lAnotado

/* ---------------------------------------------------------------------------
   HG_ACTIVO() -> lActivo   (para que una rutina pueda saber si se envia)
   --------------------------------------------------------------------------- */
FUNCTION HG_ACTIVO()

   HG_CONFIG()

RETURN s_lActivo

/* ---------------------------------------------------------------------------
   Lee HIGUERA.INI una sola vez.
   --------------------------------------------------------------------------- */
STATIC FUNCTION HG_CONFIG()

   LOCAL cTexto, nLineas, i, cLinea, nIgual, cClave, cValor

   IF s_lLeido
      RETURN NIL
   ENDIF
   s_lLeido := .T.

   IF ! FILE( "HIGUERA.INI" )
      RETURN NIL
   ENDIF

   cTexto := MEMOREAD( "HIGUERA.INI" )
   nLineas := MLCOUNT( cTexto, 254 )
   FOR i := 1 TO nLineas
      cLinea := ALLTRIM( MEMOLINE( cTexto, 254, i ) )
      nIgual := AT( "=", cLinea )
      IF nIgual > 1 .AND. ! ( LEFT( cLinea, 1 ) $ ";#[" )
         cClave := UPPER( ALLTRIM( LEFT( cLinea, nIgual - 1 ) ) )
         cValor := ALLTRIM( SUBSTR( cLinea, nIgual + 1 ) )
         DO CASE
         CASE cClave == "ACTIVO"
            s_lActivo := ( UPPER( LEFT( cValor, 1 ) ) == "S" )
         CASE cClave == "CONEXION"
            s_cConexion := cValor
         CASE cClave == "BANDEJA"
            IF ! EMPTY( cValor )
               s_cBandeja := cValor
            ENDIF
         CASE cClave == "REINTENTO"
            s_nReintento := MAX( 0, VAL( cValor ) )
         CASE cClave == "EQUIPO"
            s_cEquipo := UPPER( cValor )
         ENDCASE
      ENDIF
   NEXT

   // Un solo HIGUERA.INI para todos los PC: BANDEJA=F:\PRO\BANDEJAS\%EQUIPO%.DBF
   // (en las PC con XP el nombre tiene que caber en 8 letras: usar EQUIPO=).
   s_cBandeja := STRTRAN( s_cBandeja, "%EQUIPO%", HG_EQUIPO() )

RETURN NIL

/* ---------------------------------------------------------------------------
   Abre la bandeja (la crea si no existe) en un area nueva, compartida.
   --------------------------------------------------------------------------- */
STATIC FUNCTION HG_ABRIR_BANDEJA( cRuta, lCrear )

   LOCAL nIntentos := 0

   IF ! FILE( cRuta )
      IF ! lCrear
         RETURN .F.
      ENDIF
#ifdef __HARBOUR__
      IF ! EMPTY( HB_FNAMEDIR( cRuta ) )
         HB_DIRBUILD( HB_FNAMEDIR( cRuta ) )
      ENDIF
#endif
      DBCREATE( cRuta, { ;
         { "IDLOCAL",   "C", 32, 0 }, ;
         { "EQUIPO",    "C", 30, 0 }, ;
         { "GRABADO",   "C", 22, 0 }, ;
         { "USUARIO",   "C", 40, 0 }, ;
         { "RUTINA",    "C", 12, 0 }, ;
         { "ARCHIVO",   "C", 12, 0 }, ;
         { "ACCION",    "C",  6, 0 }, ;
         { "LLAVE",     "C", 40, 0 }, ;
         { "LLAVEANT",  "C", 40, 0 }, ;
         { "REGISTRO",  "M", 10, 0 }, ;
         { "ESTADO",    "C",  1, 0 }, ;   // P pendiente, E enviado, X error del servidor
         { "RESPUESTA", "C", 80, 0 }, ;
         { "ENVIADO",   "C", 22, 0 } } )
   ENDIF

   DO WHILE nIntentos < 20
      DBUSEAREA( .T., NIL, cRuta, "HGBANDEJA", .T., .F. )
      IF ! NETERR()
         RETURN .T.
      ENDIF
      nIntentos := nIntentos + 1
      INKEY( 0.1 )
   ENDDO

RETURN .F.

/* ---------------------------------------------------------------------------
   Agrega la grabacion a la bandeja con estado P (pendiente).
   --------------------------------------------------------------------------- */
STATIC FUNCTION HG_ANOTAR( cArchivo, cAccion, cLlave, cLlaveAnt, cRegistro, cRutina )

   LOCAL cUsuario := ""

   IF TYPE( "WNOMUSU" ) == "C"
      cUsuario := ALLTRIM( MEMVAR->WNOMUSU )
   ENDIF

   IF ! HG_ABRIR_BANDEJA( s_cBandeja, .T. )
      RETURN .F.
   ENDIF

   HGBANDEJA->( DBAPPEND() )
   IF NETERR()
      HGBANDEJA->( DBCLOSEAREA() )
      RETURN .F.
   ENDIF
   HGBANDEJA->IDLOCAL  := DTOS( DATE() ) + STRTRAN( TIME(), ":", "" ) + "-" + ;
                          LTRIM( STR( HGBANDEJA->( RECNO() ) ) )
   HGBANDEJA->EQUIPO   := HG_EQUIPO()
   HGBANDEJA->GRABADO  := HG_AHORA()
   HGBANDEJA->USUARIO  := cUsuario
   HGBANDEJA->RUTINA   := cRutina
   HGBANDEJA->ARCHIVO  := UPPER( cArchivo )
   HGBANDEJA->ACCION   := UPPER( cAccion )
   HGBANDEJA->LLAVE    := HG_CADENA( cLlave )
   HGBANDEJA->LLAVEANT := HG_CADENA( cLlaveAnt )
   HGBANDEJA->REGISTRO := cRegistro
   HGBANDEJA->ESTADO   := "P"
   HGBANDEJA->( DBCOMMIT() )
   HGBANDEJA->( DBUNLOCK() )
   HGBANDEJA->( DBCLOSEAREA() )

RETURN .T.

/* ---------------------------------------------------------------------------
   Copia del registro actual del area en JSON (solo ASCII).
   --------------------------------------------------------------------------- */
STATIC FUNCTION HG_REGISTRO()

   LOCAL aEstructura := DBSTRUCT(), cJson := "{", i, xValor, cTipo

   FOR i := 1 TO LEN( aEstructura )
      cTipo  := aEstructura[ i, 2 ]
      xValor := IIF( cTipo == "M", HG_MEMO( i ), FIELDGET( i ) )
      IF i > 1
         cJson := cJson + ","
      ENDIF
      cJson := cJson + HG_TEXTO( aEstructura[ i, 1 ] ) + ":"
      DO CASE
      CASE cTipo == "N"
         cJson := cJson + LTRIM( STR( xValor, 20, aEstructura[ i, 4 ] ) )
      CASE cTipo == "D"
         cJson := cJson + HG_TEXTO( HG_FECHA( xValor ) )
      CASE cTipo == "L"
         cJson := cJson + IIF( xValor, "true", "false" )
      OTHERWISE                              // C y M
         cJson := cJson + HG_TEXTO( TRIM( xValor ) )
      ENDCASE
   NEXT

RETURN cJson + "}"

/* Un memo danado (por ejemplo, un .DBT que no corresponde) no puede impedir el
   envio del resto del registro: se manda vacio. */
STATIC FUNCTION HG_MEMO( nCampo )

   LOCAL xValor := "", bError := ERRORBLOCK( {| oError | BREAK( oError ) } )

   BEGIN SEQUENCE                   // si falla, xValor queda vacio
      xValor := FIELDGET( nCampo )
   END SEQUENCE
   ERRORBLOCK( bError )

RETURN IIF( VALTYPE( xValor ) == "C", xValor, "" )

/* Cadena JSON entre comillas, con \uXXXX para lo que no es ASCII imprimible. */
STATIC FUNCTION HG_TEXTO( cTexto )

   LOCAL cSalida := '"', i, nCodigo, cCaracter

   IF s_aUnicode == NIL
      s_aUnicode := HG_TABLA850()
   ENDIF

   FOR i := 1 TO LEN( cTexto )
      cCaracter := SUBSTR( cTexto, i, 1 )
      nCodigo := ASC( cCaracter )
      DO CASE
      CASE cCaracter == '"'
         cSalida := cSalida + '\"'
      CASE cCaracter == "\"
         cSalida := cSalida + "\\"
      CASE nCodigo < 32 .OR. nCodigo == 127
         cSalida := cSalida + "\u" + HG_HEX4( nCodigo )
      CASE nCodigo > 127
         cSalida := cSalida + "\u" + HG_HEX4( s_aUnicode[ nCodigo - 127 ] )
      OTHERWISE
         cSalida := cSalida + cCaracter
      ENDCASE
   NEXT

RETURN cSalida + '"'

STATIC FUNCTION HG_HEX4( nValor )

   LOCAL cDigitos := "0123456789ABCDEF", cHex := "", i

   FOR i := 1 TO 4
      cHex := SUBSTR( cDigitos, ( nValor % 16 ) + 1, 1 ) + cHex
      nValor := INT( nValor / 16 )
   NEXT

RETURN cHex

/* Pagina de codigos 850, caracteres 128 a 255, como puntos de codigo Unicode. */
STATIC FUNCTION HG_TABLA850()

RETURN { ;
   199, 252, 233, 226, 228, 224, 229, 231, ;
   234, 235, 232, 239, 238, 236, 196, 197, ;
   201, 230, 198, 244, 246, 242, 251, 249, ;
   255, 214, 220, 248, 163, 216, 215, 402, ;
   225, 237, 243, 250, 241, 209, 170, 186, ;
   191, 174, 172, 189, 188, 161, 171, 187, ;
   9617, 9618, 9619, 9474, 9508, 193, 194, 192, ;
   169, 9571, 9553, 9559, 9565, 162, 165, 9488, ;
   9492, 9524, 9516, 9500, 9472, 9532, 227, 195, ;
   9562, 9556, 9577, 9574, 9568, 9552, 9580, 164, ;
   240, 208, 202, 203, 200, 305, 205, 206, ;
   207, 9496, 9484, 9608, 9604, 166, 204, 9600, ;
   211, 223, 212, 210, 245, 213, 181, 254, ;
   222, 218, 219, 217, 253, 221, 175, 180, ;
   173, 177, 8215, 190, 182, 167, 247, 184, ;
   176, 168, 183, 185, 179, 178, 9632, 160 }

STATIC FUNCTION HG_FECHA( dFecha )

   LOCAL cFecha := DTOS( dFecha )

   IF EMPTY( dFecha )
      RETURN ""
   ENDIF

RETURN LEFT( cFecha, 4 ) + "-" + SUBSTR( cFecha, 5, 2 ) + "-" + RIGHT( cFecha, 2 )

/* Fecha y hora con centesimas: ordena dos grabaciones del mismo segundo. */
STATIC FUNCTION HG_AHORA()

   LOCAL nSegundos := SECONDS(), nHora, nMinuto

   nHora := INT( nSegundos / 3600 )
   nMinuto := INT( ( nSegundos - nHora * 3600 ) / 60 )
   nSegundos := nSegundos - nHora * 3600 - nMinuto * 60

RETURN HG_FECHA( DATE() ) + " " + STRZERO( nHora, 2 ) + ":" + STRZERO( nMinuto, 2 ) + ":" + ;
       STRZERO( nSegundos, 5, 2 )

STATIC FUNCTION HG_EQUIPO()

   LOCAL cEquipo := s_cEquipo

   IF EMPTY( cEquipo )
      cEquipo := UPPER( ALLTRIM( NETNAME() ) )
   ENDIF

RETURN IIF( EMPTY( cEquipo ), "SIN-NOMBRE", cEquipo )

/* La llave puede llegar como numero o como texto. */
STATIC FUNCTION HG_CADENA( xValor )

   DO CASE
   CASE VALTYPE( xValor ) == "C"
      RETURN ALLTRIM( xValor )
   CASE VALTYPE( xValor ) == "N"
      RETURN LTRIM( STR( xValor ) )
   CASE VALTYPE( xValor ) == "D"
      RETURN DTOS( xValor )
   ENDCASE

RETURN ""

#ifdef HG_CON_SQL

/* ---------------------------------------------------------------------------
   HG_PUENTE( cCarpeta ) -> { nBandejas, nEnviados, nPendientes, nErrores }
   Envia las bandejas de todos los PC que esten en la carpeta (*.DBF).  Es lo
   que usa el programa puente (PUENTE.PRG); usa CONEXION de su HIGUERA.INI.
   --------------------------------------------------------------------------- */
FUNCTION HG_PUENTE( cCarpeta )

   LOCAL aTotal := { 0, 0, 0, 0 }, aArchivo, aParcial, nArea := SELECT(), bError

   HG_CONFIG()
   IF ! HB_ISSTRING( cCarpeta ) .OR. EMPTY( s_cConexion )
      RETURN aTotal
   ENDIF
   IF ! RIGHT( cCarpeta, 1 ) $ "\/"
      cCarpeta := cCarpeta + HB_PS()
   ENDIF

   FOR EACH aArchivo IN DIRECTORY( cCarpeta + "*.DBF" )
      bError := ERRORBLOCK( {| oError | BREAK( oError ) } )
      BEGIN SEQUENCE
         aParcial := HG_DESPACHAR( cCarpeta + aArchivo[ 1 ] )
         aTotal[ 1 ]++
         aTotal[ 2 ] += aParcial[ 1 ]
         aTotal[ 3 ] += aParcial[ 2 ]
         aTotal[ 4 ] += aParcial[ 3 ]
      RECOVER
         s_pConexion := NIL
         s_nFalla := SECONDS()
      END SEQUENCE
      ERRORBLOCK( bError )
      IF SELECT( "HGBANDEJA" ) > 0
         HGBANDEJA->( DBCLOSEAREA() )
      ENDIF
   NEXT
   SELECT ( nArea )

RETURN aTotal

/* ---------------------------------------------------------------------------
   Envia lo pendiente de una bandeja, en orden.
   Devuelve { nEnviados, nPendientes, nErrores }.
   --------------------------------------------------------------------------- */
STATIC FUNCTION HG_DESPACHAR( cRuta )

   LOCAL pConexion, pResultado, aParametros, cRespuesta, cEstadoSql
   LOCAL nEnviados := 0, nPendientes := 0, nErrores := 0

   IF ! HG_ABRIR_BANDEJA( cRuta, .F. )
      RETURN { 0, 0, 0 }
   ENDIF

   pConexion := HG_CONEXION()

   HGBANDEJA->( DBGOTOP() )
   DO WHILE ! HGBANDEJA->( EOF() )
      IF HGBANDEJA->ESTADO == "P"
         IF pConexion == NIL .OR. ! HGBANDEJA->( DBRLOCK( RECNO() ) )
            nPendientes++
            HGBANDEJA->( DBSKIP() )
            LOOP
         ENDIF
         IF HGBANDEJA->ESTADO == "P"          // otro proceso pudo enviarlo
            aParametros := { ;
               HG_UTF8( HGBANDEJA->EQUIPO ), ;
               ALLTRIM( HGBANDEJA->IDLOCAL ), ;
               ALLTRIM( HGBANDEJA->GRABADO ), ;
               HG_UTF8( HGBANDEJA->USUARIO ), ;
               ALLTRIM( HGBANDEJA->RUTINA ), ;
               ALLTRIM( HGBANDEJA->ARCHIVO ), ;
               ALLTRIM( HGBANDEJA->ACCION ), ;
               HG_UTF8( HGBANDEJA->LLAVE ), ;
               HG_UTF8( HGBANDEJA->LLAVEANT ), ;
               HGBANDEJA->REGISTRO }
            pResultado := PQEXECPARAMS( pConexion, ;
               "SELECT legado.recibir($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)", aParametros, 0 )
            cEstadoSql := IIF( EMPTY( pResultado ), "", PQRESULTERRORFIELD( pResultado, PG_DIAG_SQLSTATE ) )
            IF ! HB_ISSTRING( cEstadoSql )
               cEstadoSql := ""
            ENDIF
            IF ! EMPTY( pResultado ) .AND. PQRESULTSTATUS( pResultado ) == PGRES_TUPLES_OK
               cRespuesta := PQGETVALUE( pResultado, 1, 1 )
               HGBANDEJA->ESTADO    := "E"
               HGBANDEJA->RESPUESTA := IIF( HB_ISSTRING( cRespuesta ), cRespuesta, "" )
               HGBANDEJA->ENVIADO   := HG_AHORA()
               nEnviados++
            ELSEIF PQSTATUS( pConexion ) == CONNECTION_OK .AND. ! EMPTY( cEstadoSql ) .AND. ;
                   ! ( LEFT( cEstadoSql, 2 ) $ "08,40,53,54,55,57,58" )
               // El servidor rechazo la consulta (por ejemplo, falta la funcion
               // legado.recibir): se marca X para revisarlo y se sigue con el
               // siguiente.  Los errores pasajeros (conexion, bloqueos, tiempo
               // agotado) no entran aqui: se reintentan.
               HGBANDEJA->ESTADO    := "X"
               HGBANDEJA->RESPUESTA := LEFT( cEstadoSql + " " + ;
                  HB_UTF8TOSTR( PQRESULTERRORMESSAGE( pResultado ) ), 80 )
               HGBANDEJA->ENVIADO   := HG_AHORA()
               nErrores++
            ELSE
               // Se cayo la conexion o fue un error pasajero: queda pendiente y
               // no se intenta mas hasta que pase el tiempo de reintento.
               s_pConexion := NIL
               s_nFalla := SECONDS()
               pConexion := NIL
               nPendientes++
            ENDIF
            HGBANDEJA->( DBCOMMIT() )
         ENDIF
         HGBANDEJA->( DBRUNLOCK( RECNO() ) )
      ENDIF
      HGBANDEJA->( DBSKIP() )
   ENDDO
   HGBANDEJA->( DBCLOSEAREA() )

RETURN { nEnviados, nPendientes, nErrores }

/* ---------------------------------------------------------------------------
   Conexion a PostgreSQL: se reutiliza; si falla, no se reintenta hasta que
   pasen s_nReintento segundos (connect_timeout de la cadena limita la espera).
   --------------------------------------------------------------------------- */
STATIC FUNCTION HG_CONEXION()

   LOCAL pConexion, nTranscurrido

   IF EMPTY( s_cConexion )                    // modo puente: este PC no envia
      RETURN NIL
   ENDIF

   IF s_pConexion != NIL
      IF PQSTATUS( s_pConexion ) == CONNECTION_OK
         RETURN s_pConexion
      ENDIF
      s_pConexion := NIL
   ENDIF

   IF s_nFalla >= 0
      nTranscurrido := SECONDS() - s_nFalla
      IF nTranscurrido < 0                    // paso la medianoche
         nTranscurrido := nTranscurrido + 86400
      ENDIF
      IF nTranscurrido < s_nReintento
         RETURN NIL
      ENDIF
   ENDIF

   pConexion := PQCONNECTDB( s_cConexion )
   IF EMPTY( pConexion ) .OR. PQSTATUS( pConexion ) != CONNECTION_OK
      s_nFalla := SECONDS()
      RETURN NIL
   ENDIF
   s_nFalla := -1
   s_pConexion := pConexion

RETURN s_pConexion

/* Texto de la bandeja (pagina 850) a UTF-8 para los parametros de la consulta. */
STATIC FUNCTION HG_UTF8( cTexto )

RETURN HB_STRTOUTF8( ALLTRIM( cTexto ), "ES850" )

#endif
