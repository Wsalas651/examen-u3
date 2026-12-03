-- Guardar el origen real al crear la ficha. No inferir el origen histórico
-- a partir de un perfil que puede haber cambiado de rol después del registro.
BEGIN;
ALTER TABLE public.dispensaciones ADD COLUMN IF NOT EXISTS origen_registro text
 CHECK (origen_registro IN ('FARMACIA','AREA','ADMINISTRACION'));
CREATE OR REPLACE FUNCTION public.fijar_origen_registro_ficha()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_rol text;
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW.origen_registro IS DISTINCT FROM OLD.origen_registro THEN
   RAISE EXCEPTION 'El origen del registro es histórico y no se puede editar.' USING ERRCODE='22023';
  END IF;
  RETURN NEW;
 END IF;
 SELECT rol INTO v_rol FROM public.profiles WHERE id=NEW.solicitado_por;
 NEW.origen_registro:=CASE v_rol WHEN 'FARMACIA' THEN 'FARMACIA'
   WHEN 'ENFERMERIA' THEN 'AREA' WHEN 'ADMINISTRADOR' THEN 'ADMINISTRACION' ELSE NULL END;
 RETURN NEW;
END;$$;
REVOKE ALL ON FUNCTION public.fijar_origen_registro_ficha() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS fijar_origen_registro_ficha ON public.dispensaciones;
CREATE TRIGGER fijar_origen_registro_ficha BEFORE INSERT OR UPDATE OF origen_registro
 ON public.dispensaciones FOR EACH ROW EXECUTE FUNCTION public.fijar_origen_registro_ficha();

-- Ampliar solamente la proyección JSON de las consultas existentes. La definición
-- instalada conserva validaciones, filtros, permisos, calendario y lógica anteriores.
DO $m$
DECLARE firma text; ddl text; antiguo text; nuevo text;
BEGIN
 FOREACH firma IN ARRAY ARRAY[
  'public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date)',
  'public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date)',
  'public.obtener_detalle_ficha_hu007(uuid)'] LOOP
  ddl:=pg_get_functiondef(firma::regprocedure);
  IF position('''origen_registro''' IN ddl)>0 THEN CONTINUE; END IF;
  IF firma LIKE '%obtener_detalle%' THEN
   antiguo:='''solicitado_por'', v_ficha.solicitado_por';
   nuevo:='''origen_registro'', v_ficha.origen_registro, ''solicitado_por'', v_ficha.solicitado_por';
  ELSE
   antiguo:='''solicitado_por'', f.solicitado_por';
   nuevo:='''origen_registro'', f.origen_registro, ''solicitado_por'', f.solicitado_por';
  END IF;
  IF position(antiguo IN ddl)=0 THEN RAISE EXCEPTION 'Proyección inesperada en %. No se cambió la consulta.',firma; END IF;
  EXECUTE replace(ddl,antiguo,nuevo);
 END LOOP;
END;$m$;
COMMENT ON COLUMN public.dispensaciones.origen_registro IS 'Origen congelado por el servidor al crear. NULL en registros anteriores sin constancia de origen.';
NOTIFY pgrst,'reload schema';
COMMIT;
