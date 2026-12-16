-- =============================================================================
-- 20_maquinas.sql  -  Maquinas: MAQUINAS.DBF -> public.maquinas
--
-- Rutinas del legado que envian:
--   MANMAQ    (PROG1 opcion 6) trabaja sobre una copia y reescribe MAQUINAS
--             completo (al modificar y al salir): envia ALTA al crear y FOTO
--             despues de cada reescritura.  La FOTO cubre modificaciones,
--             cambios de codigo y borrados.
--   GENPAGTA  (PROG5 opcion 1) pone el contador final del pago: CAMBIO.
--
-- Mismas reglas que DB_FASOR/MIGRACION/sql/20_catalogos.sql:
--   CODMAQ -> codmaquina;  NOMBRE -> nombre;  CONTADOR -> contador
--   ULTMANT, ULTFALLO -> detalles ("Ultimo mantenimiento: AAAA-MM-DD; Ultimo fallo: ...")
--   NUMMAQ y NOTAS: sin columna (NOTAS queda en la bitacora).
--
-- Una maquina que sale de MAQUINAS (borrada o con codigo cambiado) y tiene pagos
-- con contador (pagos_tareas_maquinas) se conserva: borrarla se llevaria esa
-- historia.  La bitacora lo anota.
--
-- Nota: si mientras MANMAQ esta abierto otro PC registra un pago, MANMAQ al
-- salir reescribe MAQUINAS con la copia vieja y el contador vuelve atras.  La
-- FOTO lleva a SQL lo que quedo en el DBF, igual que el legado.
-- =============================================================================

CREATE OR REPLACE FUNCTION legado.aplicar_maquinas(e legado.bitacora)
RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
  r         jsonb := e.registro;
  v_cod     int;
  v_ant     int;
  v_detalle text := '';
BEGIN
  IF e.llave !~ '^\d{1,9}$' THEN
    RAISE EXCEPTION 'codigo de maquina no numerico: %', e.llave;
  END IF;
  v_cod := e.llave::int;

  -- ---------------------------------------------------------------- BORRA
  IF e.accion = 'BORRA' THEN
    IF EXISTS (SELECT 1 FROM public.pagos_tareas_maquinas WHERE codmaquina = v_cod) THEN
      RETURN format('maquina %s conservada: tiene pagos con contador', v_cod);
    END IF;
    DELETE FROM public.maquinas WHERE codmaquina = v_cod;
    RETURN CASE WHEN FOUND THEN format('maquina %s borrada', v_cod) ELSE '' END;
  END IF;

  -- ---------------------------------------------------- ALTA o CAMBIO
  IF r IS NULL THEN
    RAISE EXCEPTION '% sin registro', e.accion;
  END IF;

  IF e.llave_anterior <> '' AND e.llave_anterior <> e.llave THEN
    IF e.llave_anterior !~ '^\d{1,9}$' THEN
      RAISE EXCEPTION 'codigo anterior no numerico: %', e.llave_anterior;
    END IF;
    v_ant := e.llave_anterior::int;
    IF EXISTS (SELECT 1 FROM public.pagos_tareas_maquinas WHERE codmaquina = v_ant) THEN
      v_detalle := format('codigo %s -> %s; la %s se conserva porque tiene pagos con contador', v_ant, v_cod, v_ant);
    ELSE
      DELETE FROM public.maquinas WHERE codmaquina = v_ant;
      v_detalle := format('codigo %s -> %s', v_ant, v_cod);
    END IF;
  END IF;

  INSERT INTO public.maquinas AS m (codmaquina, nombre, detalles, contador)
  VALUES (v_cod,
          btrim(coalesce(r ->> 'NOMBRE', '')),
          concat_ws('; ', 'Ultimo mantenimiento: ' || nullif(r ->> 'ULTMANT', ''),
                          'Ultimo fallo: ' || nullif(r ->> 'ULTFALLO', '')),
          coalesce((r ->> 'CONTADOR')::numeric, 0)::int)
  ON CONFLICT (codmaquina) DO UPDATE
     SET nombre = excluded.nombre, detalles = excluded.detalles, contador = excluded.contador;

  RETURN v_detalle;
END
$$;

-- Llave del archivo y registros que ya vinieron del legado (la migracion).
INSERT INTO legado.archivos (archivo, campo_llave, llave_numerica, llaves_sql)
VALUES ('MAQUINAS', 'CODMAQ', true, 'SELECT codmaquina::text FROM public.maquinas')
ON CONFLICT (archivo) DO UPDATE
  SET campo_llave = excluded.campo_llave, llave_numerica = excluded.llave_numerica, llaves_sql = excluded.llaves_sql;
SELECT legado.registrar_llaves('MAQUINAS');
