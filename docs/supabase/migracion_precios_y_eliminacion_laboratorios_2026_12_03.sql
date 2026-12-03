BEGIN;
CREATE OR REPLACE FUNCTION public.listar_laboratorios() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF public.sitra_rol_actual() IS NULL THEN RAISE EXCEPTION 'Inicia sesión con una cuenta activa.' USING ERRCODE='42501'; END IF;
 RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id',l.id,'nombre',l.nombre,
 'medicamentos_activos',(SELECT count(*) FROM public.medicamentos m WHERE m.activo AND public.clave_laboratorio(m.laboratorio)=l.clave)) ORDER BY l.nombre),'[]') FROM public.laboratorios l);
END;$$;

CREATE FUNCTION public.resumen_vinculos_laboratorio(p_id uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE l public.laboratorios;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN RAISE EXCEPTION 'No puedes gestionar laboratorios.' USING ERRCODE='42501'; END IF;
 SELECT * INTO l FROM public.laboratorios WHERE id=p_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'El laboratorio no está disponible.'; END IF;
 RETURN jsonb_build_object('nombre',l.nombre,
 'activos',(SELECT count(*) FROM public.medicamentos WHERE activo AND public.clave_laboratorio(laboratorio)=l.clave),
 'inactivos',(SELECT count(*) FROM public.medicamentos WHERE NOT activo AND public.clave_laboratorio(laboratorio)=l.clave),
 'lotes',(SELECT count(*) FROM public.lotes WHERE public.clave_laboratorio(laboratorio)=l.clave),
 'areas',coalesce((SELECT jsonb_object_agg(area_codigo,n) FROM (
 SELECT s.area_codigo,count(DISTINCT s.lote_id) n FROM public.inventario_stock s JOIN public.lotes lo ON lo.id=s.lote_id
 WHERE public.clave_laboratorio(lo.laboratorio)=l.clave GROUP BY s.area_codigo) a),'{}'));
END;$$;

CREATE FUNCTION public.eliminar_laboratorio(p_id uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE l public.laboratorios; relaciones jsonb;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN RAISE EXCEPTION 'No puedes eliminar laboratorios.' USING ERRCODE='42501'; END IF;
 SELECT * INTO l FROM public.laboratorios WHERE id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El laboratorio ya no está disponible.'; END IF;
 relaciones:=public.resumen_vinculos_laboratorio(p_id);
 IF (relaciones->>'activos')::int>0 THEN RAISE EXCEPTION 'No se puede eliminar: tiene medicamentos activos.'; END IF;
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
 estado_anterior,estado_nuevo,descripcion,detalles_extra)
 VALUES('LABORATORIO_ELIMINADO',l.id,'laboratorios',auth.uid(),to_jsonb(l),NULL,'Laboratorio eliminado: '||l.nombre,relaciones);
 DELETE FROM public.laboratorios WHERE id=p_id;
 -- Los nombres de medicamentos inactivos, lotes y documentos históricos se conservan.
END;$$;

-- Las altas/ediciones y la eliminación se coordinan sin perder vínculos concurrentes.
CREATE OR REPLACE FUNCTION public.sincronizar_nombre_laboratorio()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE registrado public.laboratorios;
BEGIN
 IF nullif(btrim(NEW.laboratorio),'') IS NULL THEN RETURN NEW; END IF;
 SELECT * INTO registrado FROM public.laboratorios WHERE clave=public.clave_laboratorio(NEW.laboratorio) FOR KEY SHARE;
 IF NOT FOUND THEN
  INSERT INTO public.laboratorios(nombre) VALUES(regexp_replace(btrim(NEW.laboratorio),'\s+',' ','g'))
  ON CONFLICT(clave) DO NOTHING RETURNING * INTO registrado;
  IF registrado.id IS NULL THEN
   SELECT * INTO registrado FROM public.laboratorios WHERE clave=public.clave_laboratorio(NEW.laboratorio) FOR KEY SHARE;
  ELSIF auth.uid() IS NOT NULL THEN
   INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,estado_nuevo,descripcion)
   VALUES('LABORATORIO_CREADO',registrado.id,'laboratorios',auth.uid(),to_jsonb(registrado),'Laboratorio registrado desde '||TG_TABLE_NAME);
  END IF;
 END IF;
 NEW.laboratorio:=registrado.nombre;
 RETURN NEW;
END;$$;
DROP TRIGGER medicamentos_catalogo_laboratorio ON public.medicamentos;
CREATE TRIGGER medicamentos_catalogo_laboratorio BEFORE INSERT OR UPDATE OF laboratorio,activo ON public.medicamentos FOR EACH ROW EXECUTE FUNCTION public.sincronizar_nombre_laboratorio();

CREATE FUNCTION public.editar_medicamento_con_precios(p_id uuid,p_datos jsonb,
 p_lote_id uuid DEFAULT NULL,p_compra numeric DEFAULT NULL,p_venta numeric DEFAULT NULL,
 p_anteriores jsonb DEFAULT NULL,p_motivo text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE antes public.medicamentos; nuevo public.medicamentos; lote public.lotes; despues public.lotes;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN RAISE EXCEPTION 'Solo Almacén o Administración puede editar medicamentos.' USING ERRCODE='42501'; END IF;
 IF p_datos IS NULL OR jsonb_typeof(p_datos)<>'object' OR EXISTS(SELECT 1 FROM jsonb_object_keys(p_datos) k WHERE k NOT IN
 ('gtin','nombre_comercial','principio_activo','presentacion','laboratorio','cod_art','precio_kairos','registro_sanitario','unidad_presentacion','cantidad_por_presentacion','requiere_cadena_frio','temperatura_min','temperatura_max','categoria','activo')) THEN RAISE EXCEPTION 'Datos de medicamento inválidos.'; END IF;
 SELECT * INTO antes FROM public.medicamentos WHERE id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El medicamento no está disponible.'; END IF;
 nuevo:=jsonb_populate_record(antes,p_datos);
 IF nullif(btrim(nuevo.nombre_comercial),'') IS NULL OR nullif(btrim(nuevo.gtin),'') IS NULL OR nuevo.cantidad_por_presentacion<=0 THEN RAISE EXCEPTION 'Completa el nombre, GTIN y unidades por presentación.'; END IF;
 IF nuevo.requiere_cadena_frio AND nuevo.temperatura_min>nuevo.temperatura_max THEN RAISE EXCEPTION 'La temperatura mínima debe ser menor o igual a la máxima.'; END IF;
 IF nuevo.precio_kairos<0 THEN RAISE EXCEPTION 'El precio de referencia no puede ser negativo.'; END IF;
 IF p_lote_id IS NOT NULL THEN
  SELECT * INTO lote FROM public.lotes WHERE id=p_lote_id AND medicamento_id=p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El lote no pertenece a este medicamento.'; END IF;
  IF p_compra<0 OR p_venta<0 THEN RAISE EXCEPTION 'Los precios no pueden ser negativos.'; END IF;
  IF p_anteriores IS DISTINCT FROM jsonb_build_object('compra',lote.precio_compra,'venta',lote.precio_venta) THEN RAISE EXCEPTION 'Los precios cambiaron en otra sesión. Actualiza antes de guardar.' USING ERRCODE='40001'; END IF;
  IF lote.precio_compra IS DISTINCT FROM p_compra OR lote.precio_venta IS DISTINCT FROM p_venta THEN
   IF p_motivo IS NULL OR length(btrim(p_motivo)) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Indica el motivo del cambio de precios.'; END IF;
   UPDATE public.lotes SET precio_compra=p_compra,precio_venta=p_venta WHERE id=p_lote_id RETURNING * INTO despues;
   INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,lote_id,usuario_id,entidad_referencia_id,tabla_referencia,
    estado_anterior,estado_nuevo,descripcion,detalles_extra)
   VALUES('PRECIOS_LOTE_ACTUALIZADOS',p_id,p_lote_id,auth.uid(),p_lote_id,'lotes',to_jsonb(lote),to_jsonb(despues),
    'Actualización de precios del lote',jsonb_build_object('motivo',btrim(p_motivo),'numero_lote',lote.numero_lote));
  END IF;
 END IF;
 UPDATE public.medicamentos SET gtin=nuevo.gtin,nombre_comercial=nuevo.nombre_comercial,principio_activo=nuevo.principio_activo,
 presentacion=nuevo.presentacion,laboratorio=nuevo.laboratorio,cod_art=nuevo.cod_art,precio_kairos=nuevo.precio_kairos,
 registro_sanitario=nuevo.registro_sanitario,unidad_presentacion=nuevo.unidad_presentacion,cantidad_por_presentacion=nuevo.cantidad_por_presentacion,
 requiere_cadena_frio=nuevo.requiere_cadena_frio,temperatura_min=nuevo.temperatura_min,temperatura_max=nuevo.temperatura_max,categoria=nuevo.categoria,activo=nuevo.activo
 WHERE id=p_id RETURNING * INTO nuevo;
 IF to_jsonb(antes) IS DISTINCT FROM to_jsonb(nuevo) THEN
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,usuario_id,entidad_referencia_id,tabla_referencia,estado_anterior,estado_nuevo,descripcion)
  VALUES('MEDICAMENTO_EDITADO',p_id,auth.uid(),p_id,'medicamentos',to_jsonb(antes),to_jsonb(nuevo),'Edición de ficha técnica del medicamento');
 END IF;
EXCEPTION WHEN unique_violation THEN
 RAISE EXCEPTION 'El GTIN o código interno ya está registrado.' USING ERRCODE='23505';
END;$$;
REVOKE ALL ON FUNCTION public.resumen_vinculos_laboratorio(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.eliminar_laboratorio(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.editar_medicamento_con_precios(uuid,jsonb,uuid,numeric,numeric,jsonb,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.resumen_vinculos_laboratorio(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.eliminar_laboratorio(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.editar_medicamento_con_precios(uuid,jsonb,uuid,numeric,numeric,jsonb,text) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
