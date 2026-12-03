BEGIN;
-- Catálogo compartido sin modificar los contratos de texto de medicamentos/lotes.
CREATE OR REPLACE FUNCTION public.clave_laboratorio(p_nombre text)
RETURNS text LANGUAGE sql IMMUTABLE STRICT SET search_path='' AS $$
 SELECT translate(upper(regexp_replace(btrim(p_nombre),'\s+',' ','g')),'ÁÉÍÓÚÜ','AEIOUU');
$$;
REVOKE ALL ON FUNCTION public.clave_laboratorio(text) FROM PUBLIC,anon,authenticated;
CREATE TABLE public.laboratorios (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 nombre text NOT NULL CHECK(length(btrim(nombre)) BETWEEN 1 AND 120),
 clave text GENERATED ALWAYS AS (public.clave_laboratorio(nombre)) STORED UNIQUE,
 creado_en timestamptz NOT NULL DEFAULT now(),
 actualizado_en timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.laboratorios ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.laboratorios FROM PUBLIC,anon,authenticated;
-- Importar solo nombres existentes. No cambiar stock, lotes ni su historial.
INSERT INTO public.laboratorios(nombre)
SELECT min(regexp_replace(btrim(nombre),'\s+',' ','g')) FROM (
 SELECT laboratorio AS nombre FROM public.medicamentos
 UNION ALL SELECT laboratorio FROM public.lotes
) src WHERE nullif(btrim(nombre),'') IS NOT NULL
GROUP BY public.clave_laboratorio(nombre);

CREATE OR REPLACE FUNCTION public.listar_laboratorios()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF public.sitra_rol_actual() IS NULL THEN RAISE EXCEPTION 'Inicia sesión con una cuenta activa.' USING ERRCODE='42501'; END IF;
 RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'nombre',nombre) ORDER BY nombre),'[]'::jsonb) FROM public.laboratorios);
END;$$;

CREATE OR REPLACE FUNCTION public.guardar_laboratorio(p_nombre text,p_id uuid DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE anterior public.laboratorios; actual public.laboratorios; nombre_nuevo text;
 meds integer:=0; lotes integer:=0;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN
  RAISE EXCEPTION 'Solo Almacén o Administración puede gestionar laboratorios.' USING ERRCODE='42501'; END IF;
 nombre_nuevo:=regexp_replace(btrim(p_nombre),'\s+',' ','g');
 IF nombre_nuevo IS NULL OR length(nombre_nuevo) NOT BETWEEN 1 AND 120 THEN
  RAISE EXCEPTION 'Ingresa un nombre de laboratorio de hasta 120 caracteres.' USING ERRCODE='22023'; END IF;
 IF p_id IS NULL THEN
  INSERT INTO public.laboratorios(nombre) VALUES(nombre_nuevo) RETURNING * INTO actual;
 ELSE
  SELECT * INTO anterior FROM public.laboratorios WHERE id=p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El laboratorio ya no está disponible.'; END IF;
  UPDATE public.laboratorios SET nombre=nombre_nuevo,actualizado_en=now() WHERE id=p_id RETURNING * INTO actual;
  -- Corregir solo nombres actuales; jamás reescribir instantáneas de auditoría.
  UPDATE public.medicamentos SET laboratorio=actual.nombre WHERE public.clave_laboratorio(laboratorio)=anterior.clave;
  GET DIAGNOSTICS meds=ROW_COUNT;
  UPDATE public.lotes SET laboratorio=actual.nombre WHERE public.clave_laboratorio(laboratorio)=anterior.clave;
  GET DIAGNOSTICS lotes=ROW_COUNT;
 END IF;
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,estado_anterior,estado_nuevo,descripcion,detalles_extra)
 VALUES(CASE WHEN p_id IS NULL THEN 'LABORATORIO_CREADO' ELSE 'LABORATORIO_EDITADO' END,actual.id,'laboratorios',auth.uid(),
  CASE WHEN p_id IS NULL THEN NULL ELSE to_jsonb(anterior) END,to_jsonb(actual),'Gestión de laboratorio: '||actual.nombre,
  jsonb_build_object('medicamentos_actualizados',meds,'lotes_actualizados',lotes));
 RETURN actual.id;
EXCEPTION WHEN unique_violation THEN
 RAISE EXCEPTION 'Ya existe un laboratorio con ese nombre.' USING ERRCODE='23505';
END;$$;

CREATE OR REPLACE FUNCTION public.sincronizar_nombre_laboratorio()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE registrado public.laboratorios;
BEGIN
 IF nullif(btrim(NEW.laboratorio),'') IS NULL THEN RETURN NEW; END IF;
 SELECT * INTO registrado FROM public.laboratorios WHERE clave=public.clave_laboratorio(NEW.laboratorio);
 IF NOT FOUND THEN
  INSERT INTO public.laboratorios(nombre) VALUES(regexp_replace(btrim(NEW.laboratorio),'\s+',' ','g'))
  ON CONFLICT(clave) DO NOTHING RETURNING * INTO registrado;
  IF registrado.id IS NULL THEN
   SELECT * INTO registrado FROM public.laboratorios WHERE clave=public.clave_laboratorio(NEW.laboratorio);
  ELSIF auth.uid() IS NOT NULL THEN
   INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,estado_nuevo,descripcion)
   VALUES('LABORATORIO_CREADO',registrado.id,'laboratorios',auth.uid(),to_jsonb(registrado),'Laboratorio registrado desde '||TG_TABLE_NAME);
  END IF;
 END IF;
 NEW.laboratorio:=registrado.nombre;
 RETURN NEW;
END;$$;
CREATE TRIGGER medicamentos_catalogo_laboratorio BEFORE INSERT OR UPDATE OF laboratorio ON public.medicamentos FOR EACH ROW EXECUTE FUNCTION public.sincronizar_nombre_laboratorio();
CREATE TRIGGER lotes_catalogo_laboratorio BEFORE INSERT OR UPDATE OF laboratorio ON public.lotes FOR EACH ROW EXECUTE FUNCTION public.sincronizar_nombre_laboratorio();
REVOKE ALL ON FUNCTION public.sincronizar_nombre_laboratorio() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.listar_laboratorios() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.guardar_laboratorio(text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.listar_laboratorios() TO authenticated;
GRANT EXECUTE ON FUNCTION public.guardar_laboratorio(text,uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
