-- Sección propia de cada pedido; no clasifica ni modifica el catálogo.
BEGIN;
ALTER TABLE public.pedidos_abastecimiento_items ADD COLUMN IF NOT EXISTS categoria_item text NOT NULL DEFAULT 'MEDICAMENTO'
 CHECK (categoria_item IN ('MEDICAMENTO','DISPOSITIVO_MEDICO'));
ALTER TABLE public.pedidos_abastecimiento ADD COLUMN IF NOT EXISTS secciones_datos jsonb;

-- Envoltorio transaccional de las operaciones existentes: conserva permisos,
-- idempotencia, auditoría, FEFO y despacho. No altera las RPC antiguas.
CREATE OR REPLACE FUNCTION public.crear_abastecimiento_secciones(
 p_solicitud_id uuid,p_area_destino text,p_turno text,p_justificacion text,
 p_notas text,p_items jsonb,p_secciones jsonb DEFAULT '{}',
 p_iniciado_por_almacen boolean DEFAULT false,p_modalidad text DEFAULT 'ENTREGA')
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_respuesta jsonb; v_id uuid; v_secciones jsonb; v_previas jsonb; v_existia boolean;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN') THEN
  RAISE EXCEPTION 'Sin permiso para registrar abastecimiento.' USING ERRCODE='42501'; END IF;
 IF p_items IS NULL OR jsonb_typeof(p_items)<>'object' OR p_items='{}'::jsonb
   OR p_secciones IS NULL OR jsonb_typeof(p_secciones)<>'object' THEN
  RAISE EXCEPTION 'Productos o secciones no válidos.' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_each(p_secciones) e WHERE NOT p_items ? e.key
   OR e.value NOT IN ('"MEDICAMENTO"'::jsonb,'"DISPOSITIVO_MEDICO"'::jsonb)) THEN
  RAISE EXCEPTION 'Las secciones deben corresponder a los productos del pedido.' USING ERRCODE='22023'; END IF;
 SELECT jsonb_object_agg(e.key,COALESCE(p_secciones->>e.key,'MEDICAMENTO')) INTO v_secciones FROM jsonb_each(p_items) e;
 -- Mismo bloqueo que usa la creación existente; la sección participa del reintento.
 PERFORM pg_advisory_xact_lock(hashtextextended(auth.uid()::text||':'||p_solicitud_id::text,29));
 SELECT id,secciones_datos INTO v_id,v_previas FROM public.pedidos_abastecimiento
  WHERE solicitante_id=auth.uid() AND solicitud_id=p_solicitud_id FOR UPDATE;
 v_existia:=FOUND;
 IF v_existia AND v_previas IS NOT NULL AND v_previas IS DISTINCT FROM v_secciones THEN
  RAISE EXCEPTION 'La clave de envío ya corresponde a otras secciones.' USING ERRCODE='22023'; END IF;
 IF v_existia AND v_previas IS NULL AND EXISTS(SELECT 1 FROM jsonb_each_text(v_secciones) WHERE value<>'MEDICAMENTO') THEN
  RAISE EXCEPTION 'No se puede reclasificar un pedido anterior mediante un reintento.' USING ERRCODE='22023'; END IF;
 IF COALESCE(p_iniciado_por_almacen,false) THEN
  v_respuesta:=public.iniciar_traslado_almacen(p_solicitud_id,p_area_destino,p_turno,p_justificacion,p_notas,p_items,p_modalidad);
 ELSE
  v_respuesta:=public.crear_pedido_abastecimiento(p_solicitud_id,p_area_destino,p_turno,p_justificacion,p_notas,p_items);
 END IF;
 v_id:=(v_respuesta->>'id')::uuid;
 IF NOT v_existia THEN
  UPDATE public.pedidos_abastecimiento SET secciones_datos=v_secciones WHERE id=v_id;
  UPDATE public.pedidos_abastecimiento_items SET categoria_item=v_secciones->>medicamento_id::text WHERE pedido_id=v_id;
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,descripcion,detalles_extra)
   VALUES('SECCIONES_PEDIDO',v_id,'pedidos_abastecimiento',auth.uid(),'Secciones de productos registradas con el pedido.',v_secciones);
 END IF;
 RETURN v_respuesta||jsonb_build_object('items',(SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id)
  FROM public.pedidos_abastecimiento_items i WHERE i.pedido_id=v_id));
END;$$;
REVOKE ALL ON FUNCTION public.crear_abastecimiento_secciones(uuid,text,text,text,text,jsonb,jsonb,boolean,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.crear_abastecimiento_secciones(uuid,text,text,text,text,jsonb,jsonb,boolean,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.historial_pedido_abastecimiento(p_pedido_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_resultado jsonb;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','JEFATURA_FARMACIA') THEN
  RAISE EXCEPTION 'Sin permiso para consultar este historial.' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.pedidos_abastecimiento WHERE id=p_pedido_id) THEN
  RAISE EXCEPTION 'El pedido no existe.' USING ERRCODE='22023'; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',a.id,'evento',a.tipo_evento,'fecha',a.fecha,
   'usuario',COALESCE(p.nombre,'Usuario no disponible'),'descripcion',a.descripcion,
   'cantidad',a.cantidad,'producto',m.nombre_comercial,'lote',l.numero_lote,
   'motivo',COALESCE(a.detalles_extra->>'motivo',a.detalles_extra->>'notas'))
   ORDER BY a.fecha,a.id),'[]'::jsonb) INTO v_resultado
 FROM public.auditoria_trazabilidad a LEFT JOIN public.profiles p ON p.id=a.usuario_id
 LEFT JOIN public.medicamentos m ON m.id=a.medicamento_id LEFT JOIN public.lotes l ON l.id=a.lote_id
 WHERE (a.tabla_referencia='pedidos_abastecimiento' AND a.entidad_referencia_id=p_pedido_id)
 OR (a.tabla_referencia='diferencias_abastecimiento' AND (
   a.detalles_extra->>'pedido_id'=p_pedido_id::text OR EXISTS(
    SELECT 1 FROM public.diferencias_abastecimiento d WHERE d.id=a.entidad_referencia_id AND d.pedido_id=p_pedido_id)));
 RETURN v_resultado;
END;$$;
REVOKE ALL ON FUNCTION public.historial_pedido_abastecimiento(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.historial_pedido_abastecimiento(uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
