BEGIN;
-- Solo lectura: mismas reglas de tránsito y disponibilidad de HU-023.
CREATE VIEW public.kardex_saldos_lote AS
WITH transito AS (
 SELECT d.lote_id,
 coalesce(sum(CASE WHEN p.despacho_en_transito THEN d.cantidad-d.cantidad_recibida-d.cantidad_devuelta ELSE 0 END),0)::bigint nuevo,
 coalesce(sum(CASE WHEN NOT p.despacho_en_transito THEN d.cantidad-d.cantidad_devuelta ELSE 0 END),0)::bigint legado
 FROM public.pedido_abastecimiento_despachos d
 JOIN public.pedidos_abastecimiento_items i ON i.id=d.item_id
 JOIN public.pedidos_abastecimiento p ON p.id=i.pedido_id
 WHERE p.estado='LISTO' AND NOT p.confirmado_farmacia GROUP BY d.lote_id
), saldos AS (
 SELECT lote_id,coalesce(sum(cantidad) FILTER(WHERE area_codigo='ALMACEN'),0)::bigint almacen,
 coalesce(sum(cantidad) FILTER(WHERE area_codigo='FARMACIA'),0)::bigint farmacia,
 bool_or(area_codigo='ALMACEN') en_almacen
 FROM public.inventario_stock GROUP BY lote_id
)
SELECT l.*,coalesce(s.almacen,0) almacen_fisico,
 greatest(coalesce(s.farmacia,0)-coalesce(t.legado,0),0) farmacia_fisico,
 coalesce(t.nuevo,0)+coalesce(t.legado,0) en_transito,
 CASE WHEN m.activo AND l.activo AND l.fecha_vencimiento>CURRENT_DATE THEN coalesce(s.almacen,0) ELSE 0 END almacen_disponible,
 CASE WHEN m.activo AND l.activo AND l.fecha_vencimiento>CURRENT_DATE THEN greatest(coalesce(s.farmacia,0)-coalesce(t.legado,0),0) ELSE 0 END farmacia_disponible,
 coalesce(t.legado,0)>coalesce(s.farmacia,0) pendiente_conciliacion,
 coalesce(s.en_almacen,false) en_almacen,
 l.fecha_vencimiento-CURRENT_DATE dias_vencimiento,
 m.requiere_cadena_frio
FROM public.lotes l JOIN public.medicamentos m ON m.id=l.medicamento_id
LEFT JOIN saldos s ON s.lote_id=l.id LEFT JOIN transito t ON t.lote_id=l.id;
REVOKE ALL ON public.kardex_saldos_lote FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.validar_consulta_kardex() RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN','JEFATURA_FARMACIA') THEN
 RAISE EXCEPTION 'Solo Almacén, Jefatura o Administración puede consultar el Kardex.' USING ERRCODE='42501'; END IF;
END;$$;
REVOKE ALL ON FUNCTION public.validar_consulta_kardex() FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.consultar_catalogo_kardex(
 p_busqueda text DEFAULT '',p_laboratorio text DEFAULT NULL,p_familia text DEFAULT NULL,
 p_filtro text DEFAULT 'TODOS',p_desde integer DEFAULT 0,p_limite integer DEFAULT 30)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='America/Lima' AS $$
DECLARE resultado jsonb;
BEGIN
 PERFORM public.validar_consulta_kardex();
 IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Paginación inválida.'; END IF;
 IF p_filtro NOT IN ('TODOS','CON_STOCK','FEFO','FRIO','BAJO_STOCK') THEN RAISE EXCEPTION 'Filtro inválido.'; END IF;
 WITH base AS (
 SELECT m.*,substring(upper(m.cod_art) from '^FARM-[A-Z]{3}') familia,
 coalesce(s.almacen,0) almacen_fisico,coalesce(s.farmacia,0) farmacia_fisico,coalesce(s.transito,0) en_transito,
 coalesce(s.ad,0) almacen_disponible,coalesce(s.fd,0) farmacia_disponible,
 coalesce(s.lotes,0) lotes,coalesce(s.fefo,0) lotes_fefo,coalesce(s.frio,0) lotes_frio,
 coalesce(s.bajo,0) lotes_bajo_stock
 FROM public.medicamentos m LEFT JOIN LATERAL (
 SELECT sum(l.almacen_fisico) almacen,sum(l.farmacia_fisico) farmacia,sum(l.en_transito) transito,
 sum(l.almacen_disponible) ad,sum(l.farmacia_disponible) fd,count(*) lotes,
 count(*) FILTER(WHERE l.en_almacen AND l.dias_vencimiento BETWEEN 1 AND 30) fefo,
 count(*) FILTER(WHERE l.en_almacen AND l.requiere_cadena_frio) frio,
 count(*) FILTER(WHERE l.en_almacen AND l.almacen_fisico<=20) bajo
 FROM public.kardex_saldos_lote l WHERE l.medicamento_id=m.id) s ON true
 ), filtrados AS (
 SELECT * FROM base b WHERE
 (nullif(btrim(p_busqueda),'') IS NULL OR concat_ws(' ',b.nombre_comercial,b.principio_activo,b.cod_art,b.gtin,b.laboratorio) ILIKE '%'||btrim(p_busqueda)||'%'
 OR EXISTS(SELECT 1 FROM public.lotes l WHERE l.medicamento_id=b.id AND l.numero_lote ILIKE '%'||btrim(p_busqueda)||'%'))
 AND (p_laboratorio IS NULL OR public.clave_laboratorio(b.laboratorio)=public.clave_laboratorio(p_laboratorio))
 AND (p_familia IS NULL OR (p_familia='SIN_GRUPO' AND b.familia IS NULL) OR b.familia=p_familia)
 AND (p_filtro='TODOS' OR (p_filtro='CON_STOCK' AND b.almacen_fisico>0) OR (p_filtro='FEFO' AND b.lotes_fefo>0)
 OR (p_filtro='FRIO' AND b.lotes_frio>0) OR (p_filtro='BAJO_STOCK' AND b.lotes_bajo_stock>0))
 ), pagina AS (SELECT * FROM filtrados ORDER BY lower(nombre_comercial),id OFFSET p_desde LIMIT p_limite)
 SELECT jsonb_build_object('productos',coalesce((SELECT jsonb_agg(to_jsonb(p) ORDER BY lower(nombre_comercial),id) FROM pagina p),'[]'),
 'total',(SELECT count(*) FROM filtrados),'desde',p_desde,
 'laboratorios',(SELECT coalesce(jsonb_agg(nombre ORDER BY nombre),'[]') FROM public.laboratorios),
 'familias',(SELECT coalesce(jsonb_agg(familia ORDER BY familia),'[]') FROM (SELECT DISTINCT familia FROM base WHERE familia IS NOT NULL) f)) INTO resultado;
 RETURN resultado;
END;$$;

CREATE FUNCTION public.consultar_lotes_kardex(p_medicamento_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='America/Lima' AS $$
DECLARE producto jsonb;
BEGIN
 PERFORM public.validar_consulta_kardex();
 SELECT to_jsonb(m) INTO producto FROM public.medicamentos m WHERE id=p_medicamento_id;
 IF producto IS NULL THEN RAISE EXCEPTION 'El medicamento no está disponible.'; END IF;
 RETURN jsonb_build_object('producto',producto,'lotes',coalesce((SELECT jsonb_agg(to_jsonb(l) ORDER BY fecha_vencimiento,numero_lote,id)
 FROM public.kardex_saldos_lote l WHERE l.medicamento_id=p_medicamento_id),'[]'),
 'meses',coalesce((SELECT jsonb_agg(mes ORDER BY mes DESC) FROM (
 SELECT DISTINCT date_trunc('month',a.fecha AT TIME ZONE 'America/Lima')::date mes
 FROM public.auditoria_trazabilidad a WHERE a.medicamento_id=p_medicamento_id) t),'[]'));
END;$$;

CREATE FUNCTION public.pagina_movimientos_kardex(p_medicamento_id uuid,p_lote_id uuid DEFAULT NULL,
 p_inicio date DEFAULT NULL,p_fin date DEFAULT NULL,p_tipo text DEFAULT NULL,p_busqueda text DEFAULT '',
 p_desde integer DEFAULT 0,p_limite integer DEFAULT 30)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' SET timezone='America/Lima' AS $$
DECLARE resultado jsonb;
BEGIN
 PERFORM public.validar_consulta_kardex();
 IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Paginación inválida.'; END IF;
 IF p_inicio>p_fin THEN RAISE EXCEPTION 'La fecha inicial no puede ser posterior a la final.'; END IF;
 WITH base AS (
 SELECT a.*,coalesce(l.numero_lote,a.detalles_extra->>'numero_lote') numero_lote,
 u.nombre usuario_nombre,u.rol usuario_rol,p.codigo codigo_pedido,
 coalesce(a.detalles_extra->>'numero_ficha',f.numero_ficha) numero_ficha,
 coalesce(a.detalles_extra->>'documento',a.detalles_extra->>'num_boleta',a.estado_nuevo->>'num_boleta') documento,
 coalesce(a.detalles_extra->>'motivo',a.detalles_extra->>'justificacion',a.detalles_extra->>'motivo_anulacion') motivo,
 coalesce(nullif(a.detalles_extra->'precio_compra','null'),nullif(a.detalles_extra->'costo_compra_lote','null'),nullif(a.estado_nuevo->'precio_compra','null')) costo,
 coalesce(nullif(a.detalles_extra->'precio_unitario_aplicado','null'),nullif(a.detalles_extra->'precio_venta_lote','null'),nullif(a.estado_nuevo->'precio_venta','null')) valor,
 CASE
 WHEN a.tipo_evento IN ('INGRESO_ALMACEN','REGISTRO_MEDICAMENTO_LOTE','INGRESO_LOTE_EXISTENTE','REGISTRO_LOTE','REINGRESO_ANULACION_FICHA') THEN 'ENTRADA'
 WHEN a.tipo_evento IN ('SALIDA_FARMACIA_PREPARACION','CONSUMO_FICHA_AREA','DISPENSACION_AREA') THEN 'SALIDA'
 WHEN a.tipo_evento IN ('SALIDA_A_TRANSITO','TRANSFERENCIA_FARMACIA','TRANSFERENCIA_ALMACEN_FARMACIA','ENVIO_ALMACEN_A_FARMACIA','CONFIRMAR_RECEPCION_FARMACIA','RECHAZAR_ENVIO_FARMACIA','DESPACHO_PEDIDO_ABASTECIMIENTO','CONFIRMAR_RECEPCION_PEDIDO_ABASTECIMIENTO','DESPACHO_PEDIDO','RECEPCION_PEDIDO') THEN 'TRANSFERENCIA'
 WHEN a.tipo_evento LIKE '%DEVOL%' OR a.tipo_evento LIKE '%REINTEGRO%' THEN 'DEVOLUCION'
 WHEN a.tipo_evento LIKE '%CORRECCION%' OR a.tipo_evento LIKE '%AJUSTE%' THEN 'AJUSTE'
 ELSE 'REGISTRO' END naturaleza
 FROM public.auditoria_trazabilidad a
 LEFT JOIN public.profiles u ON u.id=a.usuario_id LEFT JOIN public.lotes l ON l.id=a.lote_id
 LEFT JOIN public.pedidos_abastecimiento p ON p.id=a.entidad_referencia_id
 LEFT JOIN public.dispensaciones f ON f.id=a.entidad_referencia_id
 WHERE a.medicamento_id=p_medicamento_id AND (p_lote_id IS NULL OR a.lote_id=p_lote_id)
 AND (p_inicio IS NULL OR a.fecha>=p_inicio::timestamp AT TIME ZONE 'America/Lima')
 AND (p_fin IS NULL OR a.fecha<(p_fin+1)::timestamp AT TIME ZONE 'America/Lima')
 ), filtrados AS (
 SELECT * FROM base b WHERE (p_tipo IS NULL OR b.naturaleza=p_tipo)
 AND (nullif(btrim(p_busqueda),'') IS NULL OR concat_ws(' ',b.tipo_evento,b.numero_lote,b.usuario_nombre,b.codigo_pedido,b.numero_ficha,b.documento,b.area_origen,b.area_destino) ILIKE '%'||btrim(p_busqueda)||'%')
 ), pagina AS (SELECT * FROM filtrados ORDER BY fecha DESC,id DESC OFFSET p_desde LIMIT p_limite)
 SELECT jsonb_build_object('total',(SELECT count(*) FROM filtrados),'movimientos',coalesce((SELECT jsonb_agg(jsonb_build_object(
 'id',id,'tipo_evento',tipo_evento,'naturaleza',naturaleza,'fecha',fecha,'cantidad',cantidad,
 'usuario',usuario_nombre,'rol',usuario_rol,'origen',area_origen,'destino',area_destino,
 'lote_id',lote_id,'numero_lote',numero_lote,'codigo_pedido',codigo_pedido,'numero_ficha',numero_ficha,'documento',documento,'motivo',motivo,
 'costo_unitario',CASE WHEN jsonb_typeof(costo)='number' THEN costo END,
 'costo_total',CASE WHEN jsonb_typeof(costo)='number' AND cantidad IS NOT NULL THEN (costo::text)::numeric*abs(cantidad) END,
 'valor_unitario',CASE WHEN jsonb_typeof(valor)='number' THEN valor END,
 'valor_total',CASE WHEN jsonb_typeof(valor)='number' AND cantidad IS NOT NULL THEN (valor::text)::numeric*abs(cantidad) END,
 'cantidad_anterior',coalesce(estado_anterior->'cantidad',detalles_extra->'cantidad_anterior'),
 'cantidad_nueva',coalesce(estado_nuevo->'cantidad',detalles_extra->'cantidad_nueva')
 ) ORDER BY fecha DESC,id DESC) FROM pagina),'[]')) INTO resultado;
 RETURN resultado;
END;$$;

-- El endpoint anterior tampoco debe exponer metadatos clínicos a otros roles.
CREATE OR REPLACE FUNCTION public.consultar_kardex_medicamento_hu025(p_medicamento_id uuid,p_limite integer DEFAULT 150)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE datos jsonb; lista jsonb:='[]'; desde integer:=0;
 limite integer:=least(greatest(coalesce(p_limite,150),1),500); pagina jsonb;
BEGIN
 LOOP
  datos:=public.pagina_movimientos_kardex(p_medicamento_id,p_desde=>desde,p_limite=>least(limite-desde,100));
  pagina:=datos->'movimientos'; lista:=lista||pagina;
  desde:=desde+jsonb_array_length(pagina);
  EXIT WHEN desde>=limite OR jsonb_array_length(pagina)<least(limite-(desde-jsonb_array_length(pagina)),100);
 END LOOP;
 RETURN coalesce((SELECT jsonb_agg(x || jsonb_build_object('naturaleza_movimiento',x->'naturaleza','fecha_evento',x->'fecha','usuario_nombre',x->'usuario','area_origen',x->'origen','area_destino',x->'destino','descripcion',replace(x->>'tipo_evento','_',' '))) FROM jsonb_array_elements(lista) x),'[]');
END;$$;
CREATE INDEX IF NOT EXISTS auditoria_kardex_producto_fecha ON public.auditoria_trazabilidad(medicamento_id,fecha DESC,id DESC);
REVOKE ALL ON FUNCTION public.consultar_catalogo_kardex(text,text,text,text,integer,integer) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.consultar_lotes_kardex(uuid) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.pagina_movimientos_kardex(uuid,uuid,date,date,text,text,integer,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_catalogo_kardex(text,text,text,text,integer,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.consultar_lotes_kardex(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.pagina_movimientos_kardex(uuid,uuid,date,date,text,text,integer,integer) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
