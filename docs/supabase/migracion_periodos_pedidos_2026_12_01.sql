-- Consulta mensual en calendario peruano, sin modificar pedidos ni movimientos.
BEGIN;
CREATE OR REPLACE FUNCTION public.meses_disponibles_pedidos(
 p_tipo text,p_origen text DEFAULT NULL,p_area text DEFAULT NULL,p_historial text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_rol text:=COALESCE(public.sitra_rol_actual(),''); v_resultado jsonb;
BEGIN
 IF auth.uid() IS NULL OR p_tipo IS NULL THEN RAISE EXCEPTION 'Inicia sesión para consultar períodos.' USING ERRCODE='42501'; END IF;
 IF p_tipo='FICHAS' THEN
  IF v_rol NOT IN ('ADMINISTRADOR','FARMACIA','ENFERMERIA','JEFATURA_FARMACIA') THEN
   RAISE EXCEPTION 'Sin permiso para consultar períodos de fichas.' USING ERRCODE='42501'; END IF;
  IF p_historial IS NOT NULL AND (v_rol NOT IN ('ADMINISTRADOR','FARMACIA') OR p_historial NOT IN ('REGISTRADAS','ATENDIDAS')) THEN
   RAISE EXCEPTION 'Historial no autorizado.' USING ERRCODE='42501'; END IF;
  SELECT COALESCE(jsonb_agg(to_char(mes,'YYYY-MM-DD') ORDER BY mes DESC),'[]') INTO v_resultado FROM (
   SELECT DISTINCT date_trunc('month',d.fecha_creacion AT TIME ZONE 'America/Lima')::date mes
   FROM public.dispensaciones d WHERE public.puede_consultar_ficha_hu006(d.area_origen)
   AND (p_area IS NULL OR p_area='TODAS' OR d.area_origen=p_area)
   AND (p_historial IS NULL OR (p_historial='REGISTRADAS' AND d.solicitado_por=auth.uid())
    OR (p_historial='ATENDIDAS' AND (d.preparado_por=auth.uid() OR d.anulado_por=auth.uid()
     OR EXISTS(SELECT 1 FROM public.operaciones_atencion_ficha op WHERE op.ficha_id=d.id AND op.usuario_id=auth.uid()
      AND op.accion IN ('INICIAR_PREPARACION','MARCAR_LISTO_RECOJO','ANULAR_FICHA'))
     OR EXISTS(SELECT 1 FROM public.auditoria_trazabilidad au WHERE au.entidad_referencia_id=d.id AND au.tabla_referencia='dispensaciones'
      AND au.usuario_id=auth.uid() AND au.tipo_evento IN ('FICHA_EN_PREPARACION','FICHA_DESPACHO_ACTUALIZADO','FICHA_LISTA_PARA_RECOJO','FICHA_ANULADA','FICHA_ANULADA_CON_CONTRAASIENTO')))))
  ) meses;
 ELSIF p_tipo='ABASTECIMIENTO' THEN
  IF v_rol NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','JEFATURA_FARMACIA') THEN
   RAISE EXCEPTION 'Sin permiso para consultar períodos de abastecimiento.' USING ERRCODE='42501'; END IF;
  IF p_origen IS NOT NULL AND p_origen NOT IN ('SOLICITUD_FARMACIA','TRASLADO_ALMACEN') THEN
   RAISE EXCEPTION 'Origen no válido.' USING ERRCODE='22023'; END IF;
  SELECT COALESCE(jsonb_agg(to_char(mes,'YYYY-MM-DD') ORDER BY mes DESC),'[]') INTO v_resultado FROM (
   SELECT DISTINCT date_trunc('month',(CASE WHEN iniciativa='TRASLADO_ALMACEN'
     THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END) AT TIME ZONE 'America/Lima')::date mes
   FROM public.pedidos_abastecimiento WHERE p_origen IS NULL OR iniciativa=p_origen
  ) meses;
 ELSE RAISE EXCEPTION 'Tipo de consulta no válido.' USING ERRCODE='22023'; END IF;
 RETURN v_resultado;
END;$$;
REVOKE ALL ON FUNCTION public.meses_disponibles_pedidos(text,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.meses_disponibles_pedidos(text,text,text,text) TO authenticated;

CREATE INDEX IF NOT EXISTS pedidos_abastecimiento_fecha_listado_idx ON public.pedidos_abastecimiento
 ((CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END) DESC,id DESC);
CREATE OR REPLACE FUNCTION public.consultar_abastecimiento_periodo(
 p_inicio date DEFAULT NULL,p_fin date DEFAULT NULL,p_pedido_id uuid DEFAULT NULL,p_desde integer DEFAULT 0,p_limite integer DEFAULT 200)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_resultado jsonb;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','JEFATURA_FARMACIA') THEN
  RAISE EXCEPTION 'Sin permiso para consultar abastecimiento.' USING ERRCODE='42501'; END IF;
 IF p_inicio IS NOT NULL AND p_fin IS NOT NULL AND p_inicio>p_fin THEN
  RAISE EXCEPTION 'La fecha de inicio no puede ser posterior a la de fin.' USING ERRCODE='22023'; END IF;
 WITH pagina AS (
  SELECT p.* FROM public.pedidos_abastecimiento p
  WHERE (p_pedido_id IS NOT NULL AND p.id=p_pedido_id) OR (p_pedido_id IS NULL
   AND (p_inicio IS NULL OR (CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END)
     >=(p_inicio::timestamp AT TIME ZONE 'America/Lima'))
   AND (p_fin IS NULL OR (CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END)
     <((p_fin+1)::timestamp AT TIME ZONE 'America/Lima')))
  ORDER BY (CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END) DESC,p.id DESC
  LIMIT LEAST(GREATEST(COALESCE(p_limite,200),1),300) OFFSET GREATEST(COALESCE(p_desde,0),0)
 )
 SELECT COALESCE(jsonb_agg(to_jsonb(p)||jsonb_build_object(
  'solicitante',jsonb_build_object('nombre',s.nombre,'rol',s.rol),
  'responsable_almacen',jsonb_build_object('nombre',a.nombre),
  'responsable_farmacia',jsonb_build_object('nombre',f.nombre),
  'cancelado_por_perfil',jsonb_build_object('nombre',c.nombre),
  'rechazado_por_perfil',jsonb_build_object('nombre',r.nombre),
  'items',COALESCE((SELECT jsonb_agg(to_jsonb(i)||jsonb_build_object('medicamento',to_jsonb(m)) ORDER BY i.id)
    FROM public.pedidos_abastecimiento_items i JOIN public.medicamentos m ON m.id=i.medicamento_id WHERE i.pedido_id=p.id),'[]'::jsonb))
  ORDER BY (CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END) DESC,p.id DESC),'[]'::jsonb)
 INTO v_resultado FROM pagina p
 LEFT JOIN public.profiles s ON s.id=p.solicitante_id LEFT JOIN public.profiles a ON a.id=p.responsable_almacen_id
 LEFT JOIN public.profiles f ON f.id=p.responsable_farmacia_id LEFT JOIN public.profiles c ON c.id=p.cancelado_por
 LEFT JOIN public.profiles r ON r.id=p.rechazado_por;
 RETURN v_resultado;
END;$$;
REVOKE ALL ON FUNCTION public.consultar_abastecimiento_periodo(date,date,uuid,integer,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_abastecimiento_periodo(date,date,uuid,integer,integer) TO authenticated;

-- Los contadores de fichas deben corresponder también al período seleccionado.
DO $m$
DECLARE firma text; ddl text;
 antiguo text:='AND (v_area IS NULL OR d.area_origen=v_area)';
 nuevo text:='AND (v_area IS NULL OR d.area_origen=v_area)
      -- periodo_contexto_peru
      AND (p_fecha_inicio IS NULL OR d.fecha_creacion >= (p_fecha_inicio::timestamp AT TIME ZONE ''America/Lima''))
      AND (p_fecha_fin IS NULL OR d.fecha_creacion < ((p_fecha_fin+1)::timestamp AT TIME ZONE ''America/Lima''))';
BEGIN
 FOREACH firma IN ARRAY ARRAY[
 'public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date)',
 'public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date)'] LOOP
  ddl:=pg_get_functiondef(firma::regprocedure);
  IF position('periodo_contexto_peru' IN ddl)>0 THEN CONTINUE; END IF;
  IF position(antiguo IN ddl)=0 THEN RAISE EXCEPTION 'Contexto inesperado en %. No se modificó.',firma; END IF;
  EXECUTE replace(ddl,antiguo,nuevo);
 END LOOP;
END;$m$;
NOTIFY pgrst,'reload schema';
COMMIT;
