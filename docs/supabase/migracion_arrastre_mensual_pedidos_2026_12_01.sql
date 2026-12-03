-- Un mes seleccionado + solo pendientes del mes inmediatamente anterior.
BEGIN;
CREATE OR REPLACE FUNCTION public.fecha_pedido_en_periodo(
 p_fecha timestamptz,p_estado text,p_inicio date,p_fin date,p_arrastre boolean)
RETURNS boolean LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT (p_inicio IS NULL OR p_fecha >= (p_inicio::timestamp AT TIME ZONE 'America/Lima'))
     AND (p_fin IS NULL OR p_fecha < ((p_fin+1)::timestamp AT TIME ZONE 'America/Lima'))
 OR (COALESCE(p_arrastre,false) AND p_inicio IS NOT NULL AND p_fin IS NOT NULL
     AND p_inicio=date_trunc('month',p_inicio)::date
     AND p_fin=(p_inicio+interval '1 month'-interval '1 day')::date
     AND p_estado IN ('SOLICITADO','PENDIENTE','EN_PREPARACION','LISTO_PARA_RECOJO','LISTO')
     AND p_fecha >= ((p_inicio-interval '1 month')::timestamp AT TIME ZONE 'America/Lima')
     AND p_fecha < (p_inicio::timestamp AT TIME ZONE 'America/Lima'));
$$;
REVOKE ALL ON FUNCTION public.fecha_pedido_en_periodo(timestamptz,text,date,date,boolean) FROM PUBLIC,anon,authenticated;

-- Copias de consulta: conservan los filtros, roles, proyecciones e historial
-- existentes; las RPC anteriores siguen disponibles sin cambiar de firma.
DO $m$
DECLARE firma text; ddl text; nuevo_nombre text; patron text; n integer;
BEGIN
 patron:=$rx$(AND|WHERE) \(p_fecha_inicio IS NULL OR d\.fecha_creacion >= \(p_fecha_inicio::timestamp AT TIME ZONE 'America/Lima'\)\)\s+AND \(p_fecha_fin IS NULL OR d\.fecha_creacion < \(\(p_fecha_fin\s*\+\s*1\)::timestamp AT TIME ZONE 'America/Lima'\)\)$rx$;
 FOREACH firma IN ARRAY ARRAY[
 'public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date)',
 'public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date)'] LOOP
  ddl:=pg_get_functiondef(firma::regprocedure);
  nuevo_nombre:=CASE WHEN firma LIKE '%historial%' THEN 'consultar_historial_farmacia_periodo_hu006' ELSE 'consultar_fichas_periodo_hu006' END;
  ddl:=replace(ddl,split_part(firma,'(',1),'public.'||nuevo_nombre);
  IF position('p_fecha_fin date DEFAULT NULL::date)' IN ddl)=0 THEN RAISE EXCEPTION 'Firma inesperada: %',firma; END IF;
  ddl:=replace(ddl,'p_fecha_fin date DEFAULT NULL::date)','p_fecha_fin date DEFAULT NULL::date, p_incluir_arrastre boolean DEFAULT false)');
  SELECT count(*) INTO n FROM regexp_matches(ddl,patron,'g');
  IF n<>2 THEN RAISE EXCEPTION 'Se esperaban 2 filtros de fecha en %, encontrados %',firma,n; END IF;
  ddl:=regexp_replace(ddl,patron,$rep$\1 public.fecha_pedido_en_periodo(d.fecha_creacion,d.estado,p_fecha_inicio,p_fecha_fin,p_incluir_arrastre)$rep$,'g');
  EXECUTE ddl;
 END LOOP;
END;$m$;
REVOKE ALL ON FUNCTION public.consultar_fichas_periodo_hu006(text,text,text,text,text,text,integer,integer,date,date,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_fichas_periodo_hu006(text,text,text,text,text,text,integer,integer,date,date,boolean) TO authenticated;
REVOKE ALL ON FUNCTION public.consultar_historial_farmacia_periodo_hu006(text,text,text,text,text,text,text,integer,integer,date,date,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_historial_farmacia_periodo_hu006(text,text,text,text,text,text,text,integer,integer,date,date,boolean) TO authenticated;

CREATE OR REPLACE FUNCTION public.consultar_abastecimiento_periodo_arrastre(
 p_inicio date DEFAULT NULL,p_fin date DEFAULT NULL,p_pedido_id uuid DEFAULT NULL,
 p_desde integer DEFAULT 0,p_limite integer DEFAULT 200,p_incluir_arrastre boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE v_resultado jsonb;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','JEFATURA_FARMACIA') THEN
  RAISE EXCEPTION 'Sin permiso para consultar abastecimiento.' USING ERRCODE='42501'; END IF;
 IF p_inicio IS NOT NULL AND p_fin IS NOT NULL AND p_inicio>p_fin THEN
  RAISE EXCEPTION 'La fecha de inicio no puede ser posterior a la de fin.' USING ERRCODE='22023'; END IF;
 WITH pagina AS (
  SELECT p.* FROM public.pedidos_abastecimiento p
  WHERE (p_pedido_id IS NOT NULL AND p.id=p_pedido_id) OR (p_pedido_id IS NULL AND public.fecha_pedido_en_periodo(
   CASE WHEN iniciativa='TRASLADO_ALMACEN' THEN COALESCE(fecha_despacho,fecha_solicitud) ELSE fecha_solicitud END,
   CASE WHEN estado='LISTO' AND COALESCE(confirmado_farmacia,false) THEN 'COMPLETADO' ELSE estado END,
   p_inicio,p_fin,p_incluir_arrastre))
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
REVOKE ALL ON FUNCTION public.consultar_abastecimiento_periodo_arrastre(date,date,uuid,integer,integer,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_abastecimiento_periodo_arrastre(date,date,uuid,integer,integer,boolean) TO authenticated;

-- Los avisos del inicio solo cuentan pendientes del mes real actual y anterior.
DO $m$
DECLARE ddl text;
BEGIN
 ddl:=pg_get_functiondef('public.resumen_avisos_home(text)'::regprocedure);
 IF position('resumen_periodo_dos_meses' IN ddl)=0 THEN
  IF position('), grupos AS (' IN ddl)=0 OR position('FROM pendientes GROUP BY' IN ddl)=0 THEN
   RAISE EXCEPTION 'Resumen de avisos inesperado; no se cambió.'; END IF;
  ddl:=replace(ddl,'d.fecha_listo_recojo','d.fecha_creacion');
  ddl:=replace(ddl,'p.fecha_listo','(CASE WHEN p.iniciativa=''TRASLADO_ALMACEN'' THEN COALESCE(p.fecha_despacho,p.fecha_solicitud) ELSE p.fecha_solicitud END)');
  ddl:=replace(ddl,'), grupos AS (','), pendientes_periodo AS (
    -- resumen_periodo_dos_meses
    SELECT * FROM pendientes WHERE fecha >= ((date_trunc(''month'',now() AT TIME ZONE ''America/Lima'')-interval ''1 month'') AT TIME ZONE ''America/Lima'')
      AND fecha < ((date_trunc(''month'',now() AT TIME ZONE ''America/Lima'')+interval ''1 month'') AT TIME ZONE ''America/Lima'')
  ), grupos AS (');
  ddl:=replace(ddl,'FROM pendientes GROUP BY','FROM pendientes_periodo GROUP BY');
  EXECUTE ddl;
 END IF;
END;$m$;
NOTIFY pgrst,'reload schema';
COMMIT;
