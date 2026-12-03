-- Edición integral de lote: reutiliza HU024 para cantidades y conserva originales.
BEGIN;
DROP FUNCTION IF EXISTS public.editar_lote_kardex(uuid,text,date,numeric,integer,text,text,text,uuid);
CREATE OR REPLACE FUNCTION public.editar_lote_kardex(p_lote_id uuid,p_numero text,p_vencimiento date,
 p_compra numeric,p_total integer,p_ubicacion text,p_motivo text,p_version text,p_operacion_id uuid,p_cantidad_base integer DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor uuid:=auth.uid(); antes public.lotes; despues public.lotes; op record;
 datos jsonb; resultado jsonb; vigente integer; ajuste jsonb; version_ajuste text;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN RAISE EXCEPTION 'No puedes editar lotes.' USING ERRCODE='42501'; END IF;
 IF p_operacion_id IS NULL OR p_numero IS NULL OR length(btrim(p_numero)) NOT BETWEEN 1 AND 100
 OR p_vencimiento IS NULL OR p_motivo IS NULL OR length(btrim(p_motivo)) NOT BETWEEN 1 AND 1000
 OR p_total<0 OR p_compra<0 OR p_compra>99999999.99 OR p_compra::text IN ('NaN','Infinity','-Infinity') THEN RAISE EXCEPTION 'Revisa los datos y la justificación del cambio.'; END IF;
 datos:=jsonb_build_object('numero',upper(btrim(p_numero)),'vencimiento',p_vencimiento,'compra',p_compra,
 'cantidad_base',p_cantidad_base,'total',p_total,'ubicacion',p_ubicacion,'motivo',btrim(p_motivo),'version',p_version,'lote',p_lote_id);
 PERFORM pg_advisory_xact_lock(hashtextextended(actor::text||p_operacion_id::text,0));
 SELECT * INTO op FROM public.operaciones_ingreso_lote WHERE usuario_id=actor AND operacion_id=p_operacion_id;
 IF FOUND THEN
  IF op.accion<>'EDICION_KARDEX' OR op.datos<>datos THEN RAISE EXCEPTION 'La clave pertenece a otra operación.'; END IF;
  RETURN op.resultado;
 END IF;
 LOCK TABLE public.inventario_stock IN EXCLUSIVE MODE;
 SELECT * INTO antes FROM public.lotes WHERE id=p_lote_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El lote ya no está disponible.'; END IF;
 IF p_version IS NULL OR p_version<>public.huella_ingreso_lote(p_lote_id) THEN RAISE EXCEPTION 'El lote o stock cambió. Vuelve a abrir la edición y revisa los datos.' USING ERRCODE='40001'; END IF;
 IF antes.fecha_fabricacion>p_vencimiento THEN RAISE EXCEPTION 'El vencimiento no puede ser anterior a la fabricación.'; END IF;
 IF EXISTS(SELECT 1 FROM public.lotes WHERE medicamento_id=antes.medicamento_id AND id<>p_lote_id AND upper(btrim(numero_lote))=upper(btrim(p_numero))) THEN RAISE EXCEPTION 'Ese número de lote ya existe para este medicamento.'; END IF;
 SELECT cantidad_registrada INTO vigente FROM public.ingresos_lote WHERE lote_id=p_lote_id;
 IF NOT FOUND THEN
  SELECT CASE WHEN count(*)=1 THEN max(cantidad) END INTO vigente FROM public.auditoria_trazabilidad WHERE lote_id=p_lote_id AND tipo_evento='INGRESO_ALMACEN';
 END IF;
 IF vigente IS NULL AND p_total IS NOT NULL THEN
  IF p_cantidad_base IS NULL OR p_cantidad_base<=0 OR p_total IS NULL THEN RAISE EXCEPTION 'Indica la cantidad original verificada en el documento y el total correcto.'; END IF;
  INSERT INTO public.ingresos_lote(lote_id,cantidad_original,cantidad_registrada,datos_originales)
  VALUES(p_lote_id,p_cantidad_base,p_cantidad_base,to_jsonb(antes)||jsonb_build_object('conciliacion_historica',true,'cantidad_declarada',p_cantidad_base,'verificado_por',actor,'motivo',btrim(p_motivo)));
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,lote_id,usuario_id,entidad_referencia_id,tabla_referencia,descripcion,detalles_extra)
  VALUES('CONCILIACION_INGRESO_HISTORICO',antes.medicamento_id,p_lote_id,actor,p_lote_id,'ingresos_lote','Cantidad de ingreso histórico verificada por Almacén',jsonb_build_object('cantidad_declarada',p_cantidad_base,'motivo',btrim(p_motivo),'sin_cambio_stock',true));
  vigente:=p_cantidad_base;
 END IF;
 version_ajuste:=public.huella_ingreso_lote(p_lote_id);
 IF p_total IS NOT NULL AND p_total IS DISTINCT FROM vigente THEN
  ajuste:=public.corregir_ingreso_lote_hu024(p_lote_id,p_total,p_ubicacion,p_motivo,version_ajuste,p_operacion_id);
 END IF;
 UPDATE public.lotes SET numero_lote=upper(btrim(p_numero)),fecha_vencimiento=p_vencimiento,precio_compra=p_compra
 WHERE id=p_lote_id RETURNING * INTO despues;
 IF to_jsonb(antes) IS DISTINCT FROM to_jsonb(despues) THEN
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,lote_id,usuario_id,entidad_referencia_id,tabla_referencia,
   estado_anterior,estado_nuevo,descripcion,detalles_extra)
  VALUES('CORRECCION_DATOS_LOTE',antes.medicamento_id,p_lote_id,actor,p_lote_id,'lotes',to_jsonb(antes),to_jsonb(despues),
   'Corrección de datos del lote',jsonb_build_object('motivo',btrim(p_motivo),'numero_lote_anterior',antes.numero_lote,'numero_lote',despues.numero_lote));
 END IF;
 resultado:=jsonb_build_object('lote_id',p_lote_id,'ajuste',ajuste);
 INSERT INTO public.operaciones_ingreso_lote(usuario_id,operacion_id,lote_id,accion,datos,resultado)
 VALUES(actor,p_operacion_id,p_lote_id,'EDICION_KARDEX',datos,resultado)
 ON CONFLICT(usuario_id,operacion_id) DO UPDATE SET accion=EXCLUDED.accion,datos=EXCLUDED.datos,resultado=EXCLUDED.resultado;
 RETURN resultado;
EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'Ese número de lote ya existe para este medicamento.' USING ERRCODE='23505';
END;$$;
REVOKE ALL ON FUNCTION public.editar_lote_kardex(uuid,text,date,numeric,integer,text,text,text,uuid,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.editar_lote_kardex(uuid,text,date,numeric,integer,text,text,text,uuid,integer) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
