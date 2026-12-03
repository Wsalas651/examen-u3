-- HU028. Solo agregados y consultas de supervisión; sin escritura de operaciones.
BEGIN;
CREATE OR REPLACE FUNCTION public.validar_dashboard_hu028() RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('JEFATURA_FARMACIA','ADMINISTRADOR') THEN
 RAISE EXCEPTION 'Solo Jefatura o Administración puede consultar el dashboard.' USING ERRCODE='42501'; END IF;
END;$$;
REVOKE ALL ON FUNCTION public.validar_dashboard_hu028() FROM PUBLIC,anon,authenticated;

-- Un ingreso original por lote: nunca usar precios actuales ni ajustes como compras.
CREATE OR REPLACE VIEW public.hu028_compras AS
SELECT a.id,a.lote_id,a.medicamento_id,a.fecha,a.cantidad,m.nombre_comercial nombre,
 coalesce(a.estado_nuevo->>'numero_lote',a.detalles_extra->>'numero_lote') numero_lote,
 coalesce(a.estado_nuevo->>'num_boleta',a.detalles_extra->>'documento') documento,
 CASE WHEN jsonb_typeof(a.estado_nuevo->'precio_compra')='number' THEN (a.estado_nuevo->>'precio_compra')::numeric
 WHEN jsonb_typeof(a.detalles_extra->'precio_compra')='number' THEN (a.detalles_extra->>'precio_compra')::numeric END costo
FROM (SELECT DISTINCT ON (lote_id) * FROM public.auditoria_trazabilidad
 WHERE tipo_evento='INGRESO_ALMACEN' AND lote_id IS NOT NULL ORDER BY lote_id,fecha,id) a
JOIN public.medicamentos m ON m.id=a.medicamento_id
WHERE lower(coalesce(a.estado_nuevo->>'justificacion',a.detalles_extra->>'justificacion',''))='compra';

-- Consumo al confirmar recepción, no al reservar/preparar ni por traslado interno.
-- Una anulación posterior revierte en su fecha real usando la misma fotografía de costo.
CREATE OR REPLACE VIEW public.hu028_consumo AS
SELECT dl.id,dl.dispensacion_id ficha_id,f.area_origen area,f.fecha_entrega fecha,dl.cantidad cantidad,
 dl.costo_compra_lote costo,di.precio_unitario_aplicado valor,dl.lote_id,dl.medicamento_id,
 f.numero_ficha codigo,m.nombre_comercial nombre,'CONSUMO'::text evento
FROM public.dispensacion_item_lotes dl JOIN public.dispensaciones f ON f.id=dl.dispensacion_id
JOIN public.dispensacion_items di ON di.id=dl.dispensacion_item_id JOIN public.medicamentos m ON m.id=dl.medicamento_id
WHERE f.fecha_entrega IS NOT NULL
UNION ALL
SELECT dl.id,dl.dispensacion_id,f.area_origen,dl.reingresado_at,-dl.cantidad_reingresada,
 dl.costo_compra_lote,di.precio_unitario_aplicado,dl.lote_id,dl.medicamento_id,f.numero_ficha,m.nombre_comercial,'REVERSION'
FROM public.dispensacion_item_lotes dl JOIN public.dispensaciones f ON f.id=dl.dispensacion_id
JOIN public.dispensacion_items di ON di.id=dl.dispensacion_item_id JOIN public.medicamentos m ON m.id=dl.medicamento_id
WHERE f.fecha_entrega IS NOT NULL AND dl.reingresado_at>=f.fecha_entrega AND dl.cantidad_reingresada>0;

CREATE OR REPLACE VIEW public.hu028_alertas AS
WITH saldos AS (
 SELECT medicamento_id,sum(almacen_disponible) almacen,sum(farmacia_disponible) farmacia
 FROM public.kardex_saldos_lote GROUP BY medicamento_id
)
SELECT 'CRITICO'::text tipo,m.id medicamento_id,m.nombre_comercial nombre,NULL::uuid lote_id,NULL::text numero_lote,
 NULL::date vence,a.codigo ubicacion,coalesce(CASE WHEN a.codigo='ALMACEN' THEN s.almacen ELSE s.farmacia END,0)::bigint cantidad,
 a.stock_minimo_alerta umbral
FROM public.medicamentos m CROSS JOIN public.areas a LEFT JOIN saldos s ON s.medicamento_id=m.id
WHERE m.activo AND a.codigo IN ('ALMACEN','FARMACIA') AND a.activo
AND coalesce(CASE WHEN a.codigo='ALMACEN' THEN s.almacen ELSE s.farmacia END,0)<=a.stock_minimo_alerta
UNION ALL
SELECT CASE WHEN l.fecha_vencimiento<=CURRENT_DATE THEN 'VENCIDOS' ELSE 'FEFO' END,
 l.medicamento_id,m.nombre_comercial,l.id,l.numero_lote,l.fecha_vencimiento,'ALMACEN / FARMACIA',
 (l.almacen_fisico+l.farmacia_fisico+l.en_transito)::bigint,NULL::integer
FROM public.kardex_saldos_lote l JOIN public.medicamentos m ON m.id=l.medicamento_id
WHERE l.almacen_fisico+l.farmacia_fisico+l.en_transito>0 AND l.fecha_vencimiento<=CURRENT_DATE+30;
REVOKE ALL ON public.hu028_compras,public.hu028_consumo,public.hu028_alertas FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.dashboard_jefatura_hu028(p_inicio date,p_fin date,p_area text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='America/Lima' AS $$
DECLARE r jsonb; desde timestamptz; hasta timestamptz;
BEGIN
 PERFORM public.validar_dashboard_hu028();
 IF p_inicio IS NULL OR p_fin IS NULL OR p_inicio>p_fin THEN RAISE EXCEPTION 'Período inválido.'; END IF;
 desde:=p_inicio::timestamp AT TIME ZONE 'America/Lima'; hasta:=(p_fin+1)::timestamp AT TIME ZONE 'America/Lima';
 WITH fichas AS (SELECT * FROM public.dispensaciones WHERE fecha_creacion>=desde AND fecha_creacion<hasta AND (p_area IS NULL OR area_origen=p_area)),
 compras AS (SELECT * FROM public.hu028_compras WHERE fecha>=desde AND fecha<hasta),
 consumo AS (SELECT * FROM public.hu028_consumo WHERE fecha>=desde AND fecha<hasta AND (p_area IS NULL OR area=p_area)),
 suministro AS (SELECT * FROM public.pedidos_abastecimiento WHERE iniciativa='SOLICITUD_FARMACIA' AND fecha_solicitud>=desde AND fecha_solicitud<hasta),
 por_area AS (SELECT f.area_origen codigo,coalesce(a.nombre,f.area_origen) nombre,coalesce(a.tema_color,'ROJO') tema,count(*) cantidad
 FROM fichas f LEFT JOIN public.areas a ON a.codigo=f.area_origen GROUP BY f.area_origen,a.nombre,a.tema_color),
 meses AS (SELECT generate_series(date_trunc('month',p_fin::timestamp)-interval '5 months',date_trunc('month',p_fin::timestamp),interval '1 month')::date mes),
 barras AS (SELECT ms.mes,coalesce(sum(c.cantidad*c.costo),0) importe,count(c.id) ingresos,count(c.id) FILTER(WHERE c.costo IS NULL OR c.cantidad IS NULL) sin_costo
 FROM meses ms LEFT JOIN public.hu028_compras c ON c.fecha>=ms.mes::timestamp AT TIME ZONE 'America/Lima' AND c.fecha<(ms.mes+interval '1 month') AT TIME ZONE 'America/Lima' GROUP BY ms.mes),
 economico AS (SELECT coalesce(sum(cantidad*costo),0) costo,coalesce(sum(cantidad*valor),0) valor,count(*) FILTER(WHERE costo IS NULL) sin_costo,count(*) FILTER(WHERE valor IS NULL) sin_valor,coalesce(sum(cantidad),0) unidades FROM consumo)
 SELECT jsonb_build_object(
 'compras',jsonb_build_object('importe',(SELECT coalesce(sum(cantidad*costo),0) FROM compras),'ingresos',(SELECT count(*) FROM compras),'sin_costo',(SELECT count(*) FROM compras WHERE costo IS NULL OR cantidad IS NULL)),
 'consumo',(SELECT to_jsonb(e)||jsonb_build_object('margen',CASE WHEN e.sin_costo=0 AND e.sin_valor=0 THEN e.valor-e.costo END) FROM economico e),
 'fichas',jsonb_build_object('total',(SELECT count(*) FROM fichas),'estados',coalesce((SELECT jsonb_object_agg(estado,n) FROM (SELECT estado,count(*) n FROM fichas GROUP BY estado) x),'{}')),
 'areas',coalesce((SELECT jsonb_agg(to_jsonb(a)||jsonb_build_object('porcentaje',round(a.cantidad*100.0/nullif((SELECT count(*) FROM fichas),0),1)) ORDER BY a.cantidad DESC,a.nombre) FROM por_area a),'[]'),
 'consumo_areas',coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.nombre) FROM (
 SELECT c.area codigo,coalesce(ar.nombre,c.area) nombre,coalesce(sum(c.cantidad*c.costo),0) costo,coalesce(sum(c.cantidad*c.valor),0) valor,
 count(*) FILTER(WHERE c.costo IS NULL) sin_costo,count(*) FILTER(WHERE c.valor IS NULL) sin_valor,sum(c.cantidad) unidades
 FROM consumo c LEFT JOIN public.areas ar ON ar.codigo=c.area GROUP BY c.area,ar.nombre) a),'[]'),
 'abastecimiento',jsonb_build_object('total',(SELECT count(*) FROM suministro),'estados',coalesce((SELECT jsonb_object_agg(estado,n) FROM (
 SELECT CASE WHEN estado IN ('CANCELADO','RECHAZADO') THEN 'CANCELADOS' WHEN estado='COMPLETADO' THEN 'COMPLETADOS'
 WHEN estado='LISTO' AND NOT confirmado_farmacia THEN 'POR_RECIBIR' ELSE estado END estado,count(*) n FROM suministro GROUP BY 1) x),'{}')),
 'barras',coalesce((SELECT jsonb_agg(to_jsonb(b) ORDER BY mes) FROM barras b),'[]'),
 'stock',jsonb_build_object('critico',(SELECT count(*) FROM public.hu028_alertas WHERE tipo='CRITICO'),
 'fefo',(SELECT count(*) FROM public.hu028_alertas WHERE tipo='FEFO'),'vencidos',(SELECT count(*) FROM public.hu028_alertas WHERE tipo='VENCIDOS'),
 'umbrales',coalesce((SELECT jsonb_agg(jsonb_build_object('area',nombre,'umbral',stock_minimo_alerta)) FROM public.areas WHERE codigo IN ('ALMACEN','FARMACIA') AND activo),'[]')),
 'calidad',jsonb_build_object('entregas_sin_detalle',(SELECT count(*) FROM public.dispensaciones f WHERE f.fecha_entrega>=desde AND f.fecha_entrega<hasta AND (p_area IS NULL OR f.area_origen=p_area) AND NOT EXISTS(SELECT 1 FROM public.dispensacion_item_lotes dl WHERE dl.dispensacion_id=f.id)),
 'entregadas_sin_fecha',(SELECT count(*) FROM public.dispensaciones f WHERE f.estado='ENTREGADO' AND f.fecha_entrega IS NULL AND f.fecha_creacion>=desde AND f.fecha_creacion<hasta AND (p_area IS NULL OR f.area_origen=p_area)),
 'ingresos_sin_clasificacion',(SELECT count(*) FROM public.auditoria_trazabilidad a WHERE a.tipo_evento='INGRESO_ALMACEN' AND a.fecha>=desde AND a.fecha<hasta AND lower(coalesce(a.estado_nuevo->>'justificacion',a.detalles_extra->>'justificacion','')) NOT IN ('compra','donacion','donación')),
 'lotes_sin_ingreso_auditable',(SELECT count(*) FROM public.lotes l WHERE NOT EXISTS(SELECT 1 FROM public.auditoria_trazabilidad a WHERE a.lote_id=l.id AND a.tipo_evento='INGRESO_ALMACEN'))),
 'catalogo_areas',coalesce((SELECT jsonb_agg(jsonb_build_object('codigo',codigo,'nombre',nombre) ORDER BY nombre) FROM public.areas WHERE codigo NOT IN ('ALMACEN','FARMACIA')),'[]'),
 'meses',coalesce((SELECT jsonb_agg(mes ORDER BY mes DESC) FROM (
 SELECT DISTINCT date_trunc('month',fecha_creacion AT TIME ZONE 'America/Lima')::date mes FROM public.dispensaciones
 UNION SELECT DISTINCT date_trunc('month',fecha_solicitud AT TIME ZONE 'America/Lima')::date FROM public.pedidos_abastecimiento
 UNION SELECT DISTINCT date_trunc('month',fecha AT TIME ZONE 'America/Lima')::date FROM public.hu028_compras
 UNION SELECT DISTINCT date_trunc('month',fecha AT TIME ZONE 'America/Lima')::date FROM public.hu028_consumo) x),'[]'),
 'calculado_en',now()) INTO r;
 RETURN r;
END;$$;

-- Páginas exactas de la cohorte del dashboard: sin arrastre de pendientes de otro mes.
CREATE OR REPLACE FUNCTION public.detalle_dashboard_hu028(p_tipo text,p_inicio date,p_fin date,p_area text DEFAULT NULL,
 p_estado text DEFAULT NULL,p_desde integer DEFAULT 0)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='America/Lima' AS $$
DECLARE r jsonb; desde timestamptz; hasta timestamptz;
BEGIN
 PERFORM public.validar_dashboard_hu028();
 IF p_inicio IS NULL OR p_fin IS NULL OR p_inicio>p_fin OR p_desde IS NULL OR p_desde<0 OR p_tipo IS NULL OR p_tipo NOT IN ('FICHAS','ABASTECIMIENTO','COMPRAS','CONSUMO','CRITICO','FEFO','VENCIDOS') THEN RAISE EXCEPTION 'Consulta inválida.'; END IF;
 desde:=p_inicio::timestamp AT TIME ZONE 'America/Lima'; hasta:=(p_fin+1)::timestamp AT TIME ZONE 'America/Lima';
 WITH datos AS (
 SELECT f.id,f.numero_ficha codigo,coalesce(ar.nombre,f.area_origen) nombre,f.fecha_creacion fecha,f.estado,
 u.nombre responsable,f.origen_registro origen,NULL::numeric importe,NULL::bigint cantidad,NULL::uuid medicamento_id,NULL::text detalle
 FROM public.dispensaciones f LEFT JOIN public.profiles u ON u.id=f.solicitado_por LEFT JOIN public.areas ar ON ar.codigo=f.area_origen
 WHERE p_tipo='FICHAS' AND f.fecha_creacion>=desde AND f.fecha_creacion<hasta AND (p_area IS NULL OR f.area_origen=p_area) AND (p_estado IS NULL OR f.estado=p_estado)
 UNION ALL
 SELECT p.id,p.codigo,'Farmacia → Almacén',p.fecha_solicitud,p.estado,u.nombre,p.iniciativa,NULL,NULL,NULL,NULL
 FROM public.pedidos_abastecimiento p LEFT JOIN public.profiles u ON u.id=p.solicitante_id
 WHERE p_tipo='ABASTECIMIENTO' AND p.iniciativa='SOLICITUD_FARMACIA' AND p.fecha_solicitud>=desde AND p.fecha_solicitud<hasta
 AND (p_estado IS NULL OR CASE WHEN p.estado IN ('CANCELADO','RECHAZADO') THEN 'CANCELADOS' WHEN p.estado='COMPLETADO' THEN 'COMPLETADOS' WHEN p.estado='LISTO' AND NOT p.confirmado_farmacia THEN 'POR_RECIBIR' ELSE p.estado END=p_estado)
 UNION ALL
 SELECT c.lote_id,c.numero_lote,c.nombre,c.fecha,'Compra',NULL,NULL,c.cantidad*c.costo,c.cantidad::bigint,c.medicamento_id,c.documento
 FROM public.hu028_compras c WHERE p_tipo='COMPRAS' AND c.fecha>=desde AND c.fecha<hasta
 UNION ALL
 SELECT c.ficha_id,c.codigo,c.nombre,c.fecha,c.evento,NULL,c.area,c.cantidad*c.costo,c.cantidad::bigint,c.medicamento_id,NULL
 FROM public.hu028_consumo c WHERE p_tipo='CONSUMO' AND c.fecha>=desde AND c.fecha<hasta AND (p_area IS NULL OR c.area=p_area)
 UNION ALL
 SELECT coalesce(a.lote_id,a.medicamento_id),a.numero_lote,a.nombre,NULL,a.tipo,NULL,a.ubicacion,NULL,a.cantidad,a.medicamento_id,
 CASE WHEN a.tipo='CRITICO' THEN 'Umbral: '||a.umbral::text ELSE 'Vence: '||to_char(a.vence,'DD/MM/YYYY') END
 FROM public.hu028_alertas a WHERE a.tipo=p_tipo
 ), pagina AS (SELECT * FROM datos ORDER BY fecha DESC NULLS LAST,nombre,id OFFSET p_desde LIMIT 30)
 SELECT jsonb_build_object('total',(SELECT count(*) FROM datos),'registros',coalesce((SELECT jsonb_agg(to_jsonb(p) ORDER BY fecha DESC NULLS LAST,nombre,id) FROM pagina p),'[]')) INTO r;
 RETURN r;
END;$$;
REVOKE ALL ON FUNCTION public.dashboard_jefatura_hu028(date,date,text),public.detalle_dashboard_hu028(text,date,date,text,text,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.dashboard_jefatura_hu028(date,date,text),public.detalle_dashboard_hu028(text,date,date,text,text,integer) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
