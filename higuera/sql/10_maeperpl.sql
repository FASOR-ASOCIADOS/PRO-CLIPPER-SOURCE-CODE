-- =============================================================================
-- 10_maeperpl.sql  -  Personal de planta: MAEPERPL.DBF -> public.operarios_planta
--
-- Rutinas del legado que envian (PROG1 opcion 8):
--   CREPERPL  ALTA    operario nuevo
--   MODPERPL  CAMBIO  cualquier dato, incluido el codigo (llave_anterior)
--   BORPERPL  BORRA   operario borrado
--
-- Mismas reglas que DB_FASOR/MIGRACION/sql/20_catalogos.sql, de modo que el
-- resultado sea el mismo que daria volver a migrar con los DBF de ese momento:
--   CODIGO -> codoperario;  CC -> documentoidentidad (vacio: SIN-DOCUMENTO-<cod>)
--   NOM -> nombres;  APE -> apellidos;  DIRECCION -> direccion
--   TELEFONO_1 / TELEFONO_2 -> contacto ("tel1 / tel2");  PUNTOS -> puntaje
--   ZONA, ZONANUM, FECING: sin columna.
--   contactoemergencia no existe en el legado: se crea vacio y nunca se pisa.
--
-- Operario con pagos que sale de MAEPERPL (borrado o cambio de codigo): los pagos
-- del legado siguen con ese codigo, asi que la fila se conserva como "retirado",
-- igual que los 19 retirados de la migracion (documento SIN-DOCUMENTO-<cod>,
-- nombres marcadores, puntaje 0).
-- =============================================================================

CREATE OR REPLACE FUNCTION legado.operario_retirado(p_cod int)
RETURNS void
LANGUAGE sql AS $$
  UPDATE public.operarios_planta
  SET documentoidentidad = format('SIN-DOCUMENTO-%s', p_cod),
      nombres = format('OPERARIO %s', p_cod),
      apellidos = '(RETIRADO, SIN DATOS EN EL LEGADO)',
      direccion = '', contacto = '', puntaje = 0
  WHERE codoperario = p_cod;
$$;

CREATE OR REPLACE FUNCTION legado.aplicar_maeperpl(e legado.bitacora)
RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
  r          jsonb := e.registro;
  v_cod      int;
  v_ant      int;
  v_detalle  text := '';
BEGIN
  IF btrim(e.llave) !~ '^\d{1,9}$' THEN
    RAISE EXCEPTION 'codigo de operario no numerico: %', e.llave;
  END IF;
  v_cod := btrim(e.llave)::int;

  -- ---------------------------------------------------------------- BORRA
  IF e.accion = 'BORRA' THEN
    IF EXISTS (SELECT 1 FROM public.pagos_tareas WHERE codoperario = v_cod) THEN
      PERFORM legado.operario_retirado(v_cod);
      RETURN format('operario %s queda como retirado: tiene pagos', v_cod);
    END IF;
    DELETE FROM public.operarios_planta WHERE codoperario = v_cod;
    RETURN CASE WHEN FOUND THEN format('operario %s borrado', v_cod)
                ELSE format('operario %s no estaba', v_cod) END;
  END IF;

  -- ---------------------------------------------------- ALTA o CAMBIO
  IF r IS NULL THEN
    RAISE EXCEPTION '% sin registro', e.accion;
  END IF;

  -- Cambio de codigo: primero se libera el codigo anterior (y su documento).
  IF e.llave_anterior <> '' AND btrim(e.llave_anterior) <> btrim(e.llave) THEN
    IF btrim(e.llave_anterior) !~ '^\d{1,9}$' THEN
      RAISE EXCEPTION 'codigo anterior no numerico: %', e.llave_anterior;
    END IF;
    v_ant := btrim(e.llave_anterior)::int;
    IF EXISTS (SELECT 1 FROM public.pagos_tareas WHERE codoperario = v_ant) THEN
      PERFORM legado.operario_retirado(v_ant);
      v_detalle := format('codigo %s -> %s; el %s queda como retirado porque tiene pagos', v_ant, v_cod, v_ant);
    ELSE
      DELETE FROM public.operarios_planta WHERE codoperario = v_ant;
      v_detalle := format('codigo %s -> %s', v_ant, v_cod);
    END IF;
  END IF;

  INSERT INTO public.operarios_planta AS o
         (codoperario, documentoidentidad, nombres, apellidos, direccion, contacto, contactoemergencia, puntaje)
  VALUES (v_cod,
          coalesce(nullif(btrim(r ->> 'CC'), ''), format('SIN-DOCUMENTO-%s', v_cod)),
          btrim(coalesce(r ->> 'NOM', '')),
          btrim(coalesce(r ->> 'APE', '')),
          btrim(coalesce(r ->> 'DIRECCION', '')),
          concat_ws(' / ', nullif(btrim(r ->> 'TELEFONO_1'), ''), nullif(btrim(r ->> 'TELEFONO_2'), '')),
          '',
          coalesce((r ->> 'PUNTOS')::numeric, 0)::int)
  ON CONFLICT (codoperario) DO UPDATE
     SET documentoidentidad = excluded.documentoidentidad,
         nombres            = excluded.nombres,
         apellidos          = excluded.apellidos,
         direccion          = excluded.direccion,
         contacto           = excluded.contacto,
         puntaje            = excluded.puntaje;
         -- contactoemergencia: es del sistema nuevo, no se toca

  RETURN v_detalle;
END
$$;

-- Llave del archivo y registros que ya vinieron del legado (la migracion).
INSERT INTO legado.archivos (archivo, campo_llave, llave_numerica, llaves_sql)
VALUES ('MAEPERPL', 'CODIGO', true, 'SELECT codoperario::text FROM public.operarios_planta')
ON CONFLICT (archivo) DO UPDATE
  SET campo_llave = excluded.campo_llave, llave_numerica = excluded.llave_numerica, llaves_sql = excluded.llaves_sql;
SELECT legado.registrar_llaves('MAEPERPL');
