-- =============================================================================
-- 01_legado.sql  -  Recepcion de lo que graba el sistema viejo
--                   (patron de la higuera estranguladora)
--
-- El programa PRO sigue grabando en sus DBF.  Despues de cada grabacion envia
-- aqui una copia del registro con legado.recibir() (directo desde el PC o por
-- medio del puente).  Esa funcion:
--   1. guarda el envio en legado.bitacora (una fila por grabacion, no se borra);
--   2. lo aplica a las tablas de public con la funcion legado.aplicar_<dbf>
--      del archivo, que usa las mismas reglas de DB_FASOR/MIGRACION/sql.
--
-- Acciones:
--   ALTA, CAMBIO  el registro como quedo en el DBF (llave_anterior si cambio
--                 la llave);
--   BORRA         el registro que se borro;
--   FOTO          todos los registros del archivo, para las rutinas que lo
--                 reescriben completo (por ejemplo MANMAQ).  Se aplica como un
--                 CAMBIO por registro y un BORRA por cada llave del legado que
--                 ya no esta.  Necesita la fila del archivo en legado.archivos.
--
-- Reglas:
--   * El sistema viejo ya grabo: nunca se le devuelve un error.  Lo que no se
--     puede aplicar queda en la bitacora como 'rechazado', con el motivo, y se
--     vuelve a aplicar con legado.reaplicar() cuando se corrija.
--   * Un archivo sin funcion aplicar_<dbf> deja sus envios 'pendiente': se
--     pueden recibir antes de escribir la regla y aplicarlos despues.
--   * Un mismo envio (equipo + idlocal) se aplica una sola vez, aunque llegue
--     repetido (reintentos despues de un corte de red).
--   * Un envio atrasado (un PC que estuvo sin red) no pisa un cambio mas nuevo
--     del mismo registro: queda 'obsoleto' (tabla legado.vigencia).
--   * Las columnas que el sistema viejo no tiene (las que agrega el sistema
--     nuevo) no se tocan al actualizar.
--   * Una FOTO solo borra registros que vinieron del legado (los que estan en
--     legado.vigencia), nunca los que creo el sistema nuevo.
--
-- Se puede correr varias veces (no borra nada).
-- =============================================================================
CREATE SCHEMA IF NOT EXISTS legado;

CREATE TABLE IF NOT EXISTS legado.bitacora (
  idevento        bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  equipo          varchar(40)  NOT NULL,                  -- PC que grabo
  idlocal         varchar(40)  NOT NULL,                  -- identificador del envio en ese PC
  grabado         timestamptz  NOT NULL,                  -- cuando grabo el sistema viejo (hora del PC)
  recibido        timestamptz  NOT NULL DEFAULT now(),
  usuario         varchar(60)  NOT NULL DEFAULT '',       -- nombre del usuario (nunca su codigo: es su clave)
  rutina          varchar(20)  NOT NULL DEFAULT '',       -- procedimiento del legado que grabo
  archivo         varchar(20)  NOT NULL,                  -- DBF, sin extension
  accion          varchar(10)  NOT NULL,                  -- ALTA, CAMBIO, BORRA o FOTO
  llave           varchar(60)  NOT NULL,                  -- '*' en una FOTO
  llave_anterior  varchar(60)  NOT NULL DEFAULT '',       -- si la grabacion cambio la llave
  registro        jsonb,                                  -- el registro (una lista en una FOTO)
  estado          varchar(12)  NOT NULL DEFAULT 'pendiente'
                  CHECK (estado IN ('aplicado', 'obsoleto', 'rechazado', 'pendiente')),
  detalle         text         NOT NULL DEFAULT '',       -- resultado de aplicar la regla
  aviso           text         NOT NULL DEFAULT '',       -- problemas del envio mismo (hora o JSON invalidos)
  aplicado        timestamptz,
  UNIQUE (equipo, idlocal)
);
CREATE INDEX IF NOT EXISTS bitacora_archivo_llave_idx ON legado.bitacora (archivo, llave);
CREATE INDEX IF NOT EXISTS bitacora_por_revisar_idx ON legado.bitacora (estado)
  WHERE estado IN ('pendiente', 'rechazado');

COMMENT ON TABLE legado.bitacora IS
  'Cada grabacion del sistema viejo (PRO) recibida para la escritura doble DBF + SQL';

-- Parametros de la recepcion.
--   zona_horaria: zona de los relojes de los PC (FECHA y HORA del legado no
--   guardan zona; la migracion usa la misma: America/Bogota).
CREATE TABLE IF NOT EXISTS legado.parametros (
  clave  varchar(40) PRIMARY KEY,
  valor  text        NOT NULL
);
INSERT INTO legado.parametros VALUES ('zona_horaria', 'America/Bogota') ON CONFLICT (clave) DO NOTHING;

-- Archivos del legado que ya tienen regla.  Cada archivo de regla (10_..., 20_...)
-- agrega su fila.
--   campo_llave:    campo del DBF que identifica el registro (para las FOTO)
--   llave_numerica: la llave es un numero: "1 ", " 1" y "01" son la misma
--   llaves_sql:     consulta que devuelve, como texto, las llaves que hay en SQL
CREATE TABLE IF NOT EXISTS legado.archivos (
  archivo        varchar(20) PRIMARY KEY,
  campo_llave    varchar(20) NOT NULL,
  llave_numerica boolean     NOT NULL DEFAULT false,
  llaves_sql     text        NOT NULL
);

-- Ultimo envio aplicado de cada registro del legado.  Tambien dice que registros
-- de SQL vinieron del legado (legado.registrar_llaves, con grabado -infinity).
--   retirado: el legado lo borro pero SQL lo conserva (por ejemplo, porque tiene
--   pagos).  Las FOTO siguientes ya no intentan borrarlo; si el legado lo vuelve
--   a grabar, deja de estar retirado.
CREATE TABLE IF NOT EXISTS legado.vigencia (
  archivo   varchar(20) NOT NULL,
  llave     varchar(60) NOT NULL,
  grabado   timestamptz NOT NULL,
  idevento  bigint      NOT NULL,
  retirado  boolean     NOT NULL DEFAULT false,
  PRIMARY KEY (archivo, llave)
);
ALTER TABLE legado.vigencia ADD COLUMN IF NOT EXISTS retirado boolean NOT NULL DEFAULT false;

-- -----------------------------------------------------------------------------
-- Llave en su forma unica: sin espacios y, si es numerica, sin ceros a la izquierda.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION legado.normalizar_llave(p_archivo text, p_llave text)
RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT CASE
           WHEN btrim(coalesce(p_llave, '')) ~ '^\d{1,18}$'
                AND coalesce((SELECT a.llave_numerica FROM legado.archivos a WHERE a.archivo = upper(p_archivo)), false)
             THEN (btrim(p_llave)::bigint)::text
           ELSE btrim(coalesce(p_llave, ''))
         END;
$$;

-- Marca la vigencia de un registro; nunca la hace retroceder.
CREATE OR REPLACE FUNCTION legado.marcar_vigencia(p_archivo text, p_llave text, p_grabado timestamptz,
                                                  p_idevento bigint)
RETURNS void
LANGUAGE sql AS $$
  INSERT INTO legado.vigencia AS v (archivo, llave, grabado, idevento)
  VALUES (p_archivo, p_llave, p_grabado, p_idevento)
  ON CONFLICT (archivo, llave) DO UPDATE
    SET grabado = excluded.grabado, idevento = excluded.idevento, retirado = false
  WHERE v.grabado <= excluded.grabado;
$$;

-- Al instalar la regla de un archivo: los registros que ya estan en SQL (los de la
-- migracion) quedan anotados como del legado.  Devuelve cuantos anoto.
CREATE OR REPLACE FUNCTION legado.registrar_llaves(p_archivo text)
RETURNS integer
LANGUAGE plpgsql AS $$
DECLARE
  a legado.archivos%ROWTYPE;
  n integer;
BEGIN
  SELECT * INTO a FROM legado.archivos WHERE archivo = upper(p_archivo);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El archivo % no esta en legado.archivos', p_archivo;
  END IF;
  EXECUTE format('INSERT INTO legado.vigencia (archivo, llave, grabado, idevento)
                  SELECT %L, k, ''-infinity'', 0 FROM (%s) x(k) ON CONFLICT DO NOTHING',
                 a.archivo, a.llaves_sql);
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$$;

-- -----------------------------------------------------------------------------
-- legado.aplicar_foto(e, regla): aplica una FOTO (todos los registros del
-- archivo) como un CAMBIO por registro y un BORRA por cada llave del legado que
-- ya no esta.  No toca los registros con un cambio mas nuevo que la foto.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION legado.aplicar_foto(e legado.bitacora, p_regla text)
RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
  a          legado.archivos%ROWTYPE;
  r          jsonb;
  ev         legado.bitacora;
  v_llave    text;
  v_ultimo   timestamptz;
  v_en_foto  text[] := '{}';
  v_en_sql   text[];
  v_det      text;
  v_sigue    boolean;
  v_notas    text := '';
  n_aplic    integer := 0;
  n_borra    integer := 0;
  n_nuevos   integer := 0;
BEGIN
  SELECT * INTO a FROM legado.archivos WHERE archivo = e.archivo;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FOTO de %: falta su fila en legado.archivos', e.archivo;
  END IF;
  IF e.registro IS NULL OR jsonb_typeof(e.registro) <> 'array' THEN
    RAISE EXCEPTION 'FOTO de % sin la lista de registros', e.archivo;
  END IF;

  -- 1. Cada registro de la foto, como un CAMBIO
  FOR r IN SELECT x FROM jsonb_array_elements(e.registro) AS t(x) LOOP
    v_llave := legado.normalizar_llave(e.archivo, r ->> a.campo_llave);
    CONTINUE WHEN v_llave = '';
    v_en_foto := v_en_foto || v_llave;
    SELECT grabado INTO v_ultimo FROM legado.vigencia WHERE archivo = e.archivo AND llave = v_llave;
    IF v_ultimo IS NOT NULL AND v_ultimo > e.grabado THEN
      n_nuevos := n_nuevos + 1;
      CONTINUE;
    END IF;
    ev := e;
    ev.accion := 'CAMBIO';
    ev.llave := v_llave;
    ev.llave_anterior := '';
    ev.registro := r;
    EXECUTE format('SELECT legado.%I($1)', p_regla) INTO v_det USING ev;
    IF coalesce(v_det, '') <> '' THEN
      v_notas := v_notas || v_det || '; ';
    END IF;
    PERFORM legado.marcar_vigencia(e.archivo, v_llave, e.grabado, e.idevento);
    n_aplic := n_aplic + 1;
  END LOOP;

  -- 2. Lo que vino del legado, sigue en SQL y ya no esta en la foto: BORRA
  EXECUTE format('SELECT array_agg(k) FROM (%s) x(k)', a.llaves_sql) INTO v_en_sql;
  FOR v_llave IN
    SELECT v.llave FROM legado.vigencia v
    WHERE v.archivo = e.archivo AND v.llave <> '*' AND v.grabado <= e.grabado AND NOT v.retirado
      AND v.llave = ANY (coalesce(v_en_sql, '{}'))
      AND NOT (v.llave = ANY (v_en_foto))
  LOOP
    ev := e;
    ev.accion := 'BORRA';
    ev.llave := v_llave;
    ev.llave_anterior := '';
    ev.registro := NULL;
    EXECUTE format('SELECT legado.%I($1)', p_regla) INTO v_det USING ev;
    IF coalesce(v_det, '') <> '' THEN
      v_notas := v_notas || v_det || '; ';
    END IF;
    -- Si la regla lo conservo, queda como retirado del legado.
    EXECUTE format('SELECT %L = ANY (ARRAY(%s))', v_llave, a.llaves_sql) INTO v_sigue;
    IF v_sigue THEN
      UPDATE legado.vigencia SET retirado = true, grabado = greatest(grabado, e.grabado), idevento = e.idevento
      WHERE archivo = e.archivo AND llave = v_llave;
    ELSE
      PERFORM legado.marcar_vigencia(e.archivo, v_llave, e.grabado, e.idevento);
    END IF;
    n_borra := n_borra + 1;
  END LOOP;

  RETURN format('foto de %s registros: %s aplicados, %s borrados, %s con un cambio mas nuevo',
                jsonb_array_length(e.registro), n_aplic, n_borra, n_nuevos)
         || CASE WHEN v_notas <> '' THEN '. ' || rtrim(v_notas, '; ') ELSE '' END;
END
$$;

-- -----------------------------------------------------------------------------
-- legado.aplicar(idevento): aplica un envio ya guardado en la bitacora.
-- Devuelve el estado final.  Los errores de la regla quedan en 'rechazado'.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION legado.aplicar(p_idevento bigint)
RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
  e         legado.bitacora%ROWTYPE;
  v_regla   text;
  v_ultimo  timestamptz;
  v_estado  text;
  v_detalle text := '';
BEGIN
  SELECT * INTO e FROM legado.bitacora WHERE idevento = p_idevento FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No existe el envio %', p_idevento;
  END IF;
  IF e.estado IN ('aplicado', 'obsoleto') THEN
    RETURN e.estado;
  END IF;

  -- El nombre del archivo forma el nombre de la regla: solo letras, numeros y _.
  IF e.archivo !~ '^[A-Z][A-Z0-9_]{0,19}$' OR e.accion NOT IN ('ALTA', 'CAMBIO', 'BORRA', 'FOTO') THEN
    UPDATE legado.bitacora SET estado = 'rechazado', aplicado = now(),
           detalle = format('archivo %L o accion %L invalidos', e.archivo, e.accion)
    WHERE idevento = p_idevento;
    RETURN 'rechazado';
  END IF;
  IF e.aviso LIKE 'registro no es JSON valido%' THEN
    UPDATE legado.bitacora SET estado = 'rechazado', aplicado = now(), detalle = 'ver aviso'
    WHERE idevento = p_idevento;
    RETURN 'rechazado';
  END IF;

  v_regla := 'aplicar_' || lower(e.archivo);
  IF to_regprocedure('legado.' || v_regla || '(legado.bitacora)') IS NULL THEN
    UPDATE legado.bitacora SET estado = 'pendiente', detalle = 'todavia no hay regla para ' || e.archivo
    WHERE idevento = p_idevento;
    RETURN 'pendiente';
  END IF;

  -- Un envio atrasado no pisa un cambio mas nuevo del mismo registro (en una
  -- FOTO la llave es '*': una foto vieja no pisa una mas nueva).
  SELECT grabado INTO v_ultimo FROM legado.vigencia WHERE archivo = e.archivo AND llave = e.llave;
  IF v_ultimo IS NOT NULL AND e.grabado < v_ultimo THEN
    UPDATE legado.bitacora
    SET estado = 'obsoleto', aplicado = now(),
        detalle = format('ya se aplico un cambio mas nuevo de %s %s (grabado %s)', e.archivo, e.llave, v_ultimo)
    WHERE idevento = p_idevento;
    RETURN 'obsoleto';
  END IF;

  BEGIN
    IF e.accion = 'FOTO' THEN
      v_detalle := legado.aplicar_foto(e, v_regla);
    ELSE
      EXECUTE format('SELECT legado.%I($1)', v_regla) INTO v_detalle USING e;
    END IF;
    v_estado := 'aplicado';
  EXCEPTION WHEN OTHERS THEN
    -- Lo que hizo la regla se deshace (subtransaccion); el envio queda guardado.
    v_estado := 'rechazado';
    v_detalle := SQLSTATE || ': ' || SQLERRM;
  END;

  IF v_estado = 'aplicado' THEN
    PERFORM legado.marcar_vigencia(e.archivo, e.llave, e.grabado, e.idevento);
    IF e.llave_anterior <> '' AND e.llave_anterior <> e.llave THEN
      PERFORM legado.marcar_vigencia(e.archivo, e.llave_anterior, e.grabado, e.idevento);
    END IF;
  END IF;

  UPDATE legado.bitacora
  SET estado = v_estado, detalle = coalesce(v_detalle, ''), aplicado = now()
  WHERE idevento = p_idevento;
  RETURN v_estado;
END
$$;

-- -----------------------------------------------------------------------------
-- legado.recibir(...): la unica funcion que llama el programa PRO (o el puente).
-- Todos los parametros llegan como texto.  Devuelve 'repetido' si el envio ya
-- se habia recibido; si no, el estado con que quedo.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION legado.recibir(
  p_equipo text, p_idlocal text, p_grabado text, p_usuario text, p_rutina text,
  p_archivo text, p_accion text, p_llave text, p_llave_anterior text, p_registro text)
RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
  v_id       bigint;
  v_grabado  timestamptz;
  v_registro jsonb;
  v_aviso    text := '';
  v_archivo  text := upper(btrim(coalesce(p_archivo, '')));
BEGIN
  -- Un dato mal formado no puede trancar la cola del PC: se guarda y se marca.
  BEGIN
    -- hora local del PC, en la zona de la empresa (igual que la migracion)
    v_grabado := (p_grabado::timestamp) AT TIME ZONE
                 coalesce((SELECT valor FROM legado.parametros WHERE clave = 'zona_horaria'), 'America/Bogota');
  EXCEPTION WHEN OTHERS THEN
    v_grabado := now();
    v_aviso := format('hora de grabacion invalida (%L): se usa la de recepcion. ', p_grabado);
  END;
  BEGIN
    v_registro := nullif(btrim(coalesce(p_registro, '')), '')::jsonb;
  EXCEPTION WHEN OTHERS THEN
    v_registro := jsonb_build_object('_texto', left(p_registro, 2000));
    v_aviso := format('registro no es JSON valido (%s). ', SQLERRM) || v_aviso;
  END;

  INSERT INTO legado.bitacora (equipo, idlocal, grabado, usuario, rutina, archivo, accion,
                               llave, llave_anterior, registro, aviso)
  VALUES (btrim(p_equipo), btrim(p_idlocal), v_grabado,
          btrim(coalesce(p_usuario, '')), upper(btrim(coalesce(p_rutina, ''))),
          v_archivo, upper(btrim(p_accion)),
          legado.normalizar_llave(v_archivo, p_llave),
          legado.normalizar_llave(v_archivo, p_llave_anterior),
          v_registro, v_aviso)
  ON CONFLICT (equipo, idlocal) DO NOTHING
  RETURNING idevento INTO v_id;

  IF v_id IS NULL THEN
    RETURN 'repetido';
  END IF;
  RETURN legado.aplicar(v_id);
END
$$;

-- -----------------------------------------------------------------------------
-- legado.reaplicar(archivo): vuelve a aplicar, en el orden en que se grabaron,
-- los envios pendientes o rechazados (todos, o los de un archivo).  Sirve
-- despues de escribir una regla nueva o de corregir un dato.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION legado.reaplicar(p_archivo text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_id     bigint;
  v_estado text;
  v_cuenta jsonb := '{}';
BEGIN
  FOR v_id IN
    SELECT b.idevento FROM legado.bitacora b
    WHERE b.estado IN ('pendiente', 'rechazado')
      AND (p_archivo IS NULL OR b.archivo = upper(p_archivo))
    ORDER BY b.grabado, b.idevento
  LOOP
    v_estado := legado.aplicar(v_id);
    v_cuenta := jsonb_set(v_cuenta, ARRAY[v_estado], to_jsonb(coalesce((v_cuenta ->> v_estado)::int, 0) + 1));
  END LOOP;
  RETURN v_cuenta;   -- por ejemplo {"aplicado": 3, "rechazado": 1}
END
$$;

-- Resumen para revisar: que llego, que se aplico y que falta.
CREATE OR REPLACE VIEW legado.resumen AS
SELECT archivo, estado, count(*) AS envios, min(grabado) AS primero, max(grabado) AS ultimo
FROM legado.bitacora
GROUP BY archivo, estado
ORDER BY archivo, estado;
