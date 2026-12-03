-- HU-004: consulta por identidad y paginación del catálogo antes de consultar stock.
-- Misma definición vigente de stock utilizable: excluye vencidos, inactivos y tránsito.
BEGIN;
CREATE OR REPLACE FUNCTION public.stock_ficha_productos_hu004(p_ids uuid[])
RETURNS TABLE(id uuid,nombre text,principio_activo text,presentacion text,laboratorio text,
  unidad text,categoria text,precio_kairos numeric,activo boolean,
  farmacia_disponible bigint,almacen_disponible bigint,en_transito bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $func$
BEGIN
  IF public.sitra_rol_actual() IS NULL THEN
    RAISE EXCEPTION 'Inicia sesión con un perfil activo.' USING ERRCODE='42501';
  END IF;
  IF p_ids IS NULL OR cardinality(p_ids)>500 THEN
    RAISE EXCEPTION 'Consulta entre cero y 500 productos por identidad.' USING ERRCODE='22023';
  END IF;
  RETURN QUERY
  WITH mov AS (
    SELECT d.lote_id,
      COALESCE(sum(CASE WHEN p.despacho_en_transito
        THEN d.cantidad-d.cantidad_recibida-d.cantidad_devuelta ELSE 0 END),0)::BIGINT nuevo,
      COALESCE(sum(CASE WHEN NOT p.despacho_en_transito
        THEN d.cantidad-d.cantidad_devuelta ELSE 0 END),0)::BIGINT legado
    FROM public.pedido_abastecimiento_despachos d
    JOIN public.pedidos_abastecimiento_items i ON i.id=d.item_id
    JOIN public.pedidos_abastecimiento p ON p.id=i.pedido_id
    WHERE p.estado='LISTO' AND NOT p.confirmado_farmacia GROUP BY d.lote_id
  ), saldos AS (
    SELECT s.lote_id,
      COALESCE(sum(s.cantidad) FILTER(WHERE s.area_codigo='ALMACEN'),0)::BIGINT almacen,
      COALESCE(sum(s.cantidad) FILTER(WHERE s.area_codigo='FARMACIA'),0)::BIGINT farmacia
    FROM public.inventario_stock s WHERE s.area_codigo IN ('ALMACEN','FARMACIA') GROUP BY s.lote_id
  ), por_producto AS (
    SELECT l.medicamento_id,
      COALESCE(sum(CASE WHEN l.activo AND l.fecha_vencimiento>CURRENT_DATE THEN COALESCE(s.almacen,0) ELSE 0 END),0)::BIGINT ad,
      COALESCE(sum(CASE WHEN l.activo AND l.fecha_vencimiento>CURRENT_DATE
        THEN GREATEST(COALESCE(s.farmacia,0)-COALESCE(mv.legado,0),0) ELSE 0 END),0)::BIGINT fd,
      COALESCE(sum(COALESCE(mv.nuevo,0)+COALESCE(mv.legado,0)),0)::BIGINT tr,
      COALESCE(sum(COALESCE(s.almacen,0)),0)::BIGINT af,
      COALESCE(sum(GREATEST(COALESCE(s.farmacia,0)-COALESCE(mv.legado,0),0)),0)::BIGINT ff,
      COALESCE(bool_or(COALESCE(mv.legado,0)>COALESCE(s.farmacia,0)),false) conciliar
    FROM public.lotes l LEFT JOIN saldos s ON s.lote_id=l.id LEFT JOIN mov mv ON mv.lote_id=l.id
    WHERE l.medicamento_id = ANY(p_ids)
    GROUP BY l.medicamento_id
  )
  SELECT m.id,m.nombre_comercial,m.principio_activo,m.presentacion,m.laboratorio,
    m.unidad_presentacion,m.categoria,m.precio_kairos,m.activo,
    CASE WHEN m.activo THEN COALESCE(pp.fd,0) ELSE 0 END,
    CASE WHEN m.activo THEN COALESCE(pp.ad,0) ELSE 0 END,COALESCE(pp.tr,0)
  FROM public.medicamentos m LEFT JOIN por_producto pp ON pp.medicamento_id=m.id
  WHERE m.id=ANY(p_ids) ORDER BY lower(m.nombre_comercial),m.id;
END;
$func$;
REVOKE ALL ON FUNCTION public.stock_ficha_productos_hu004(uuid[]) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.stock_ficha_productos_hu004(uuid[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.catalogo_stock_ficha_hu004(
  p_busqueda text DEFAULT '',p_desde integer DEFAULT 0,p_limite integer DEFAULT 100)
RETURNS TABLE(id uuid,nombre text,principio_activo text,presentacion text,laboratorio text,
  unidad text,categoria text,precio_kairos numeric,activo boolean,
  farmacia_disponible bigint,almacen_disponible bigint,en_transito bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $func$
DECLARE v_ids uuid[];
BEGIN
  IF public.sitra_rol_actual() IS NULL THEN
    RAISE EXCEPTION 'Inicia sesión con un perfil activo.' USING ERRCODE='42501';
  END IF;
  IF p_desde IS NULL OR p_desde<0 OR p_limite IS NULL OR p_limite<1 OR p_limite>500 THEN
    RAISE EXCEPTION 'Paginación inválida.' USING ERRCODE='22023';
  END IF;
  SELECT COALESCE(array_agg(p.id),'{}'::uuid[]) INTO v_ids FROM (
    SELECT m.id FROM public.medicamentos m
    WHERE m.activo AND (COALESCE(btrim(p_busqueda),'')=''
      OR m.nombre_comercial ILIKE '%'||btrim(p_busqueda)||'%'
      OR m.principio_activo ILIKE '%'||btrim(p_busqueda)||'%'
      OR m.presentacion ILIKE '%'||btrim(p_busqueda)||'%'
      OR m.laboratorio ILIKE '%'||btrim(p_busqueda)||'%'
      OR m.gtin ILIKE '%'||btrim(p_busqueda)||'%')
    ORDER BY lower(m.nombre_comercial),m.id OFFSET p_desde LIMIT p_limite
  ) p;
  RETURN QUERY SELECT s.* FROM public.stock_ficha_productos_hu004(v_ids) s
    ORDER BY lower(s.nombre),s.id;
END;
$func$;

DO $patch$
DECLARE
  v_firma regprocedure:='public.registrar_ficha_hu003(uuid,uuid,jsonb)'::regprocedure;
  v_def text;
  v_antes text := $old$    FROM public.consultar_stock_ubicaciones('', 0, 500) s
    WHERE s.medicamento_id = v_med_id;$old$;
  v_despues text := $new$    FROM public.stock_ficha_productos_hu004(ARRAY[v_med_id]) s
    WHERE s.id = v_med_id;$new$;
BEGIN
  SELECT replace(pg_get_functiondef(v_firma),E'\r','') INTO v_def;
  v_antes:=replace(v_antes,chr(13),'');
  v_despues:=replace(v_despues,chr(13),'');
  IF position(v_antes in v_def)>0 THEN EXECUTE replace(v_def,v_antes,v_despues);
  ELSIF position(v_despues in v_def)=0 THEN
    RAISE EXCEPTION 'Registro HU-003 no reconocido: revisar el bloque de stock antes de migrar.';
  END IF;
END;
$patch$;
NOTIFY pgrst,'reload schema';
COMMIT;
