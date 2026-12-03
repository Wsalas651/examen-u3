-- HU-006/HU-007: consultas completas, páginas y alcance clínico.
-- Incremental sobre las funciones vigentes: no modifica estados, cantidades ni movimientos.
-- Almacén conserva su abastecimiento; las fichas clínicas corresponden al área,
-- Farmacia, Jefatura y Administración. Las políticas restrictivas cubren accesos directos.
BEGIN;
CREATE OR REPLACE FUNCTION public.puede_consultar_ficha_hu006(p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=auth.uid() AND p.activo AND (
   p.rol IN ('ADMINISTRADOR','FARMACIA','JEFATURA_FARMACIA') OR (p.rol='ENFERMERIA' AND (
     EXISTS(SELECT 1 FROM unnest(COALESCE(p.areas_asignadas,'{}'::text[])) a(codigo) WHERE lower(a.codigo)=lower(btrim(p_area)))
     OR EXISTS(SELECT 1 FROM public.profile_areas pa JOIN public.areas a ON a.id=pa.area_id
       WHERE pa.profile_id=p.id AND a.activo AND lower(a.codigo)=lower(btrim(p_area)))))));
$fn$;
REVOKE ALL ON FUNCTION public.puede_consultar_ficha_hu006(text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.puede_consultar_ficha_hu006(text) TO authenticated;
CREATE OR REPLACE FUNCTION public.consultar_fichas_hu006(p_area text DEFAULT NULL::text, p_estado text DEFAULT NULL::text, p_tipo_ficha text DEFAULT NULL::text, p_prioridad text DEFAULT NULL::text, p_turno text DEFAULT NULL::text, p_busqueda text DEFAULT NULL::text, p_limite integer DEFAULT 40, p_desde integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_area TEXT := NULLIF(btrim(COALESCE(p_area, '')), '');
  v_estado TEXT := NULLIF(upper(btrim(COALESCE(p_estado, ''))), '');
  v_tipo_ficha TEXT := NULLIF(upper(btrim(COALESCE(p_tipo_ficha, ''))), '');
  v_prioridad TEXT := NULLIF(upper(btrim(COALESCE(p_prioridad, ''))), '');
  v_turno TEXT := NULLIF(upper(btrim(COALESCE(p_turno, ''))), '');
  v_busqueda TEXT := NULLIF(btrim(COALESCE(p_busqueda, '')), '');
  v_limite INTEGER := LEAST(GREATEST(COALESCE(p_limite, 40), 1), 300);
  v_resultado JSONB;
  v_desde INTEGER := GREATEST(COALESCE(p_desde,0),0);
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR','FARMACIA','JEFATURA_FARMACIA','ENFERMERIA') THEN
    RAISE EXCEPTION 'Sin permiso para consultar pedidos clínicos.' USING ERRCODE='42501'; END IF;
  IF upper(COALESCE(v_area,''))='TODAS' THEN v_area:=NULL; END IF;
  IF v_area IS NOT NULL THEN
    SELECT codigo INTO v_area FROM public.areas WHERE lower(codigo)=lower(v_area);
    IF NOT FOUND THEN RAISE EXCEPTION 'El área solicitada no existe.' USING ERRCODE='22023'; END IF;
    IF NOT public.puede_consultar_ficha_hu006(v_area) THEN
      RAISE EXCEPTION 'No tienes permiso para consultar pedidos de esa área.' USING ERRCODE='42501'; END IF;
  END IF;

  WITH stock_farmacia AS (
    SELECT
      l.medicamento_id,
      COALESCE(SUM(s.cantidad), 0)::INTEGER AS farmacia_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id = s.lote_id
    WHERE s.area_codigo = 'FARMACIA'
      AND s.cantidad > 0
      AND l.activo = true
      AND l.fecha_vencimiento >= CURRENT_DATE
    GROUP BY l.medicamento_id
  ),
  fichas_contexto AS (
    SELECT
      d.*,
      COALESCE(a.nombre, d.area_origen) AS area_nombre,
      COALESCE(a.tema_color, 'AZUL') AS area_tema_color,
      COALESCE(d.solicitud_datos #>> '{confirmacion_kit,kit_nombre}',k.nombre) AS kit_nombre,
      ps.nombre AS solicitado_por_nombre,
      pp.nombre AS preparado_por_nombre,
      pe.nombre AS entregado_por_nombre,
      pa.nombre AS anulado_por_nombre
    FROM public.dispensaciones d
    LEFT JOIN public.areas a ON a.codigo = d.area_origen
    LEFT JOIN public.kits k ON k.id = d.kit_id
    LEFT JOIN public.profiles ps ON ps.id = d.solicitado_por
    LEFT JOIN public.profiles pp ON pp.id = d.preparado_por
    LEFT JOIN public.profiles pe ON pe.id = d.entregado_por
    LEFT JOIN public.profiles pa ON pa.id = d.anulado_por
    WHERE public.puede_consultar_ficha_hu006(d.area_origen)
      AND (v_area IS NULL OR d.area_origen=v_area)
  ), fichas_filtradas AS (
    SELECT d.* FROM fichas_contexto d
    WHERE true
      AND (v_estado IS NULL OR v_estado = 'TODOS' OR d.estado = v_estado)
      AND (v_tipo_ficha IS NULL OR v_tipo_ficha = 'TODOS' OR d.tipo_ficha = v_tipo_ficha)
      AND (v_prioridad IS NULL OR v_prioridad = 'TODAS' OR d.prioridad = v_prioridad)
      AND (v_turno IS NULL OR v_turno = 'TODOS' OR d.turno = v_turno)
      AND (
        v_busqueda IS NULL
        OR COALESCE(d.numero_ficha, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.paciente_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.madre_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.recien_nacido_apellidos, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.doctor_nombre, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.recibido_por, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.diagnostico_motivo, '') ILIKE '%' || v_busqueda || '%'
        OR COALESCE(d.kit_nombre, '') ILIKE '%' || v_busqueda || '%'
      )
  ), pagina AS (
    SELECT * FROM fichas_filtradas ORDER BY fecha_creacion DESC,id DESC LIMIT v_limite OFFSET v_desde
  )
  SELECT jsonb_build_object('fichas', COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', f.id,
        'numero_ficha', f.numero_ficha,
        'tipo', f.tipo,
        'tipo_ficha', f.tipo_ficha,
        'kit_id', f.kit_id,
        'kit_nombre', f.kit_nombre,
        'area_origen', f.area_origen,
        'area_nombre', f.area_nombre,
        'area_tema_color', f.area_tema_color,
        'turno', f.turno,
        'prioridad', f.prioridad,
        'estado', f.estado,
        'tipo_atencion', f.tipo_atencion,
        'financiamiento_id', f.financiamiento_id,
        'financiamiento_nombre_aplicado', f.financiamiento_nombre_aplicado,
        'doctor_id', f.doctor_id,
        'doctor_nombre', f.doctor_nombre,
        'receptor_id', f.receptor_id,
        'recibido_por', f.recibido_por,
        'paciente_nombre', f.paciente_nombre,
        'procedencia', f.procedencia,
        'procedencia_detalle', f.procedencia_detalle,
        'diagnostico_motivo', f.diagnostico_motivo,
        'madre_nombre', f.madre_nombre,
        'habitacion', f.habitacion,
        'recien_nacido_apellidos', f.recien_nacido_apellidos,
        'tipo_parto', f.tipo_parto,
        'observaciones', f.observaciones,
        'notas_farmacia', f.notas_farmacia,
        'observacion_entrega', f.observacion_entrega,
        'solicitado_por', f.solicitado_por,
        'solicitado_por_nombre', f.solicitado_por_nombre,
        'preparado_por', f.preparado_por,
        'preparado_por_nombre', f.preparado_por_nombre,
        'entregado_por', f.entregado_por,
        'entregado_por_nombre', f.entregado_por_nombre,
        'anulado_por', f.anulado_por,
        'anulado_por_nombre', f.anulado_por_nombre,
        'motivo_anulacion', f.motivo_anulacion,
        'fecha_creacion', f.fecha_creacion,
        'fecha_preparacion', f.fecha_preparacion,
        'fecha_listo_recojo', f.fecha_listo_recojo,
        'fecha_entrega', f.fecha_entrega,
        'fecha_anulacion', f.fecha_anulacion,
        'updated_at', f.updated_at,
        'items', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', di.id,
              'medicamento_id', di.medicamento_id,
              'nombre_comercial', m.nombre_comercial,
              'principio_activo', m.principio_activo,
              'presentacion', m.presentacion,
              'laboratorio', m.laboratorio,
              'unidad', m.unidad_presentacion,
              'categoria_item', di.categoria_item,
              'cantidad_solicitada', di.cantidad_solicitada,
              'cantidad_entregada', di.cantidad_entregada,
              'observacion_item', di.observacion_item,
              'origen_kit', di.origen_kit,
          'kit_origen_id', di.kit_origen_id,
              'precio_kairos_aplicado', di.precio_kairos_aplicado,
              'porcentaje_descuento_aplicado', di.porcentaje_descuento_aplicado,
              'precio_unitario_aplicado', di.precio_unitario_aplicado,
              'costo_unitario_aplicado', di.costo_unitario_aplicado,
              'farmacia_disponible', COALESCE(sf.farmacia_disponible, 0)
            )
            ORDER BY di.categoria_item ASC, m.nombre_comercial ASC
          )
          FROM public.dispensacion_items di
          JOIN public.medicamentos m ON m.id = di.medicamento_id
          LEFT JOIN stock_farmacia sf ON sf.medicamento_id = di.medicamento_id
          WHERE di.dispensacion_id = f.id
        ), '[]'::JSONB)
      )
      ORDER BY f.fecha_creacion DESC, f.id DESC
    ),
    '[]'::JSONB
  ), 'total',(SELECT count(*) FROM fichas_filtradas),
    'resumen',jsonb_build_object('ACTIVAS_URGENTES',(SELECT count(*) FROM fichas_contexto WHERE prioridad='URGENTE' AND estado IN ('SOLICITADO','EN_PREPARACION','LISTO_PARA_RECOJO')),'TODOS',(SELECT count(*) FROM fichas_contexto),'SOLICITADO',(SELECT count(*) FROM fichas_contexto WHERE estado='SOLICITADO'),'EN_PREPARACION',(SELECT count(*) FROM fichas_contexto WHERE estado='EN_PREPARACION'),'LISTO_PARA_RECOJO',(SELECT count(*) FROM fichas_contexto WHERE estado='LISTO_PARA_RECOJO'),'ENTREGADO',(SELECT count(*) FROM fichas_contexto WHERE estado='ENTREGADO'),'CANCELADO',(SELECT count(*) FROM fichas_contexto WHERE estado='CANCELADO')), 'desde',v_desde,'limite',v_limite) INTO v_resultado
  FROM pagina f;

  RETURN v_resultado;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.obtener_detalle_ficha_hu007(p_ficha_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_ficha RECORD;
  v_items JSONB;
  v_historial JSONB;
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR','FARMACIA','JEFATURA_FARMACIA','ENFERMERIA') THEN
    RAISE EXCEPTION 'Debes iniciar sesión para consultar el detalle de la ficha.' USING ERRCODE = '42501';
  END IF;

  IF p_ficha_id IS NULL THEN
    RAISE EXCEPTION 'Identificador de ficha inválido.';
  END IF;

  SELECT
    d.*,
    COALESCE(a.nombre, d.area_origen) AS area_nombre,
    COALESCE(a.tema_color, 'AZUL') AS area_tema_color,
    COALESCE(d.solicitud_datos #>> '{confirmacion_kit,kit_nombre}',k.nombre) AS kit_nombre,
    ps.nombre AS solicitado_por_nombre,
    pp.nombre AS preparado_por_nombre,
    pe.nombre AS entregado_por_nombre,
    pa.nombre AS anulado_por_nombre
  INTO v_ficha
  FROM public.dispensaciones d
  LEFT JOIN public.areas a ON a.codigo = d.area_origen
  LEFT JOIN public.kits k ON k.id = d.kit_id
  LEFT JOIN public.profiles ps ON ps.id = d.solicitado_por
  LEFT JOIN public.profiles pp ON pp.id = d.preparado_por
  LEFT JOIN public.profiles pe ON pe.id = d.entregado_por
  LEFT JOIN public.profiles pa ON pa.id = d.anulado_por
  WHERE d.id = p_ficha_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'La ficha solicitada no existe.';
  END IF;

  IF NOT public.puede_consultar_ficha_hu006(v_ficha.area_origen) THEN
    RAISE EXCEPTION 'No tienes permiso para ver esta ficha.' USING ERRCODE='42501'; END IF;

  WITH stock_farmacia AS (
    SELECT
      l.medicamento_id,
      COALESCE(SUM(s.cantidad), 0)::INTEGER AS farmacia_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id = s.lote_id
    WHERE s.area_codigo = 'FARMACIA'
      AND s.cantidad > 0
      AND l.activo = true
      AND l.fecha_vencimiento >= CURRENT_DATE
    GROUP BY l.medicamento_id
  ), stock_almacen AS (
    SELECT l.medicamento_id, COALESCE(SUM(s.cantidad),0)::integer AS almacen_disponible
    FROM public.inventario_stock s
    JOIN public.lotes l ON l.id=s.lote_id
    WHERE s.area_codigo='ALMACEN' AND s.cantidad>0
      AND l.activo=true AND l.fecha_vencimiento>=CURRENT_DATE
    GROUP BY l.medicamento_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', di.id,
        'medicamento_id', di.medicamento_id,
        'nombre_comercial', m.nombre_comercial,
        'principio_activo', m.principio_activo,
        'presentacion', m.presentacion,
        'laboratorio', m.laboratorio,
        'unidad', m.unidad_presentacion,
        'categoria_item', di.categoria_item,
        'cantidad_solicitada', di.cantidad_solicitada,
        'cantidad_entregada', di.cantidad_entregada,
        'observacion_item', di.observacion_item,
        'origen_kit', di.origen_kit,
          'kit_origen_id', di.kit_origen_id,
        'precio_kairos_aplicado', di.precio_kairos_aplicado,
        'porcentaje_descuento_aplicado', di.porcentaje_descuento_aplicado,
        'precio_unitario_aplicado', di.precio_unitario_aplicado,
        'costo_unitario_aplicado', di.costo_unitario_aplicado,
        'farmacia_disponible', COALESCE(sf.farmacia_disponible, 0),
        'almacen_disponible', COALESCE(sa.almacen_disponible, 0),
        'lotes_despachados', COALESCE((
          SELECT jsonb_agg(
            jsonb_build_object(
              'id', dil.id,
              'lote_id', dil.lote_id,
              'numero_lote', l.numero_lote,
              'fecha_vencimiento', l.fecha_vencimiento,
              'cantidad', dil.cantidad,
              'cantidad_reingresada', dil.cantidad_reingresada,
              'costo_compra_lote', dil.costo_compra_lote,
              'precio_venta_lote', dil.precio_venta_lote,
              'created_at', dil.created_at,
              'reingresado_at', dil.reingresado_at
            )
            ORDER BY l.fecha_vencimiento ASC, dil.created_at ASC
          )
          FROM public.dispensacion_item_lotes dil
          JOIN public.lotes l ON l.id = dil.lote_id
          WHERE dil.dispensacion_item_id = di.id
        ), '[]'::JSONB)
      )
      ORDER BY di.categoria_item ASC, m.nombre_comercial ASC
    ),
    '[]'::JSONB
  ) INTO v_items
  FROM public.dispensacion_items di
  JOIN public.medicamentos m ON m.id = di.medicamento_id
  LEFT JOIN stock_farmacia sf ON sf.medicamento_id = di.medicamento_id
  LEFT JOIN stock_almacen sa ON sa.medicamento_id = di.medicamento_id
  WHERE di.dispensacion_id = p_ficha_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', a.id,
        'tipo_evento', a.tipo_evento,
        'fecha_evento', a.fecha,
        'usuario_id', a.usuario_id,
        'usuario_nombre', COALESCE(u.nombre, 'Sistema'),
        'usuario_rol', u.rol,
        'area_origen', a.area_origen,
        'area_destino', a.area_destino,
        'medicamento_id', a.medicamento_id,
        'medicamento_nombre', m.nombre_comercial,
        'lote_id', a.lote_id,
        'numero_lote', l.numero_lote,
        'cantidad', a.cantidad,
        'descripcion', a.descripcion,
        'detalles_extra', a.detalles_extra
      )
      ORDER BY a.fecha ASC, a.id ASC
    ),
    '[]'::JSONB
  ) INTO v_historial
  FROM public.auditoria_trazabilidad a
  LEFT JOIN public.profiles u ON u.id = a.usuario_id
  LEFT JOIN public.medicamentos m ON m.id = a.medicamento_id
  LEFT JOIN public.lotes l ON l.id = a.lote_id
  WHERE (a.tabla_referencia = 'dispensaciones' AND a.entidad_referencia_id = p_ficha_id)
     OR (a.detalles_extra->>'ficha_id' = p_ficha_id::text);

  RETURN jsonb_build_object(
    'id', v_ficha.id,
    'numero_ficha', v_ficha.numero_ficha,
    'tipo', v_ficha.tipo,
    'tipo_ficha', v_ficha.tipo_ficha,
    'kit_id', v_ficha.kit_id,
    'confirmacion_kit', v_ficha.solicitud_datos->'confirmacion_kit',
    'kit_nombre', v_ficha.kit_nombre,
    'area_origen', v_ficha.area_origen,
    'area_nombre', v_ficha.area_nombre,
    'area_tema_color', v_ficha.area_tema_color,
    'turno', v_ficha.turno,
    'prioridad', v_ficha.prioridad,
    'estado', v_ficha.estado,
    'tipo_atencion', v_ficha.tipo_atencion,
    'financiamiento_id', v_ficha.financiamiento_id,
    'financiamiento_nombre_aplicado', v_ficha.financiamiento_nombre_aplicado,
    'doctor_id', v_ficha.doctor_id,
    'doctor_nombre', v_ficha.doctor_nombre,
    'receptor_id', v_ficha.receptor_id,
    'recibido_por', v_ficha.recibido_por,
    'paciente_nombre', v_ficha.paciente_nombre,
    'procedencia', v_ficha.procedencia,
    'procedencia_detalle', v_ficha.procedencia_detalle,
    'diagnostico_motivo', v_ficha.diagnostico_motivo,
    'madre_nombre', v_ficha.madre_nombre,
    'habitacion', v_ficha.habitacion,
    'recien_nacido_apellidos', v_ficha.recien_nacido_apellidos,
    'tipo_parto', v_ficha.tipo_parto,
    'observaciones', v_ficha.observaciones,
    'notas_farmacia', v_ficha.notas_farmacia,
    'observacion_entrega', v_ficha.observacion_entrega,
    'solicitado_por', v_ficha.solicitado_por,
    'solicitado_por_nombre', v_ficha.solicitado_por_nombre,
    'preparado_por', v_ficha.preparado_por,
    'preparado_por_nombre', v_ficha.preparado_por_nombre,
    'entregado_por', v_ficha.entregado_por,
    'entregado_por_nombre', v_ficha.entregado_por_nombre,
    'anulado_por', v_ficha.anulado_por,
    'anulado_por_nombre', v_ficha.anulado_por_nombre,
    'motivo_anulacion', v_ficha.motivo_anulacion,
    'fecha_creacion', v_ficha.fecha_creacion,
    'fecha_preparacion', v_ficha.fecha_preparacion,
    'fecha_listo_recojo', v_ficha.fecha_listo_recojo,
    'fecha_entrega', v_ficha.fecha_entrega,
    'fecha_anulacion', v_ficha.fecha_anulacion,
    'updated_at', v_ficha.updated_at,
    'items', v_items,
    'historial', v_historial
  );
END;
$function$
;
CREATE OR REPLACE FUNCTION public.listar_fichas_hu006(p_area text DEFAULT NULL,p_estado text DEFAULT NULL,
 p_tipo_ficha text DEFAULT NULL,p_prioridad text DEFAULT NULL,p_turno text DEFAULT NULL,p_busqueda text DEFAULT NULL,p_limite integer DEFAULT 80)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT public.consultar_fichas_hu006(p_area,p_estado,p_tipo_ficha,p_prioridad,p_turno,p_busqueda,p_limite,0)->'fichas';
$fn$;
CREATE OR REPLACE FUNCTION public.listar_fichas_recientes_hu003(p_area text DEFAULT NULL,p_limite integer DEFAULT 30)
-- Conservar SETOF jsonb para clientes existentes; no cambiar el contrato de HU-003.
RETURNS SETOF jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT jsonb_array_elements(public.consultar_fichas_hu006(p_area,NULL,NULL,NULL,NULL,NULL,p_limite,0)->'fichas');
$fn$;
REVOKE ALL ON FUNCTION public.consultar_fichas_hu006(text,text,text,text,text,text,integer,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_fichas_hu006(text,text,text,text,text,text,integer,integer) TO authenticated;
DROP POLICY IF EXISTS hu006_alcance_clinico ON public.dispensaciones;
CREATE POLICY hu006_alcance_clinico ON public.dispensaciones AS RESTRICTIVE FOR SELECT TO authenticated USING (public.puede_consultar_ficha_hu006(area_origen));
DROP POLICY IF EXISTS hu006_alcance_clinico ON public.dispensacion_items;
CREATE POLICY hu006_alcance_clinico ON public.dispensacion_items AS RESTRICTIVE FOR SELECT TO authenticated USING (EXISTS(SELECT 1 FROM public.dispensaciones d WHERE d.id=dispensacion_items.dispensacion_id AND public.puede_consultar_ficha_hu006(d.area_origen)));
DROP POLICY IF EXISTS hu006_alcance_clinico ON public.dispensacion_item_lotes;
CREATE POLICY hu006_alcance_clinico ON public.dispensacion_item_lotes AS RESTRICTIVE FOR SELECT TO authenticated USING (EXISTS(SELECT 1 FROM public.dispensaciones d WHERE d.id=dispensacion_item_lotes.dispensacion_id AND public.puede_consultar_ficha_hu006(d.area_origen)));
DROP POLICY IF EXISTS hu007_auditoria_clinica ON public.auditoria_trazabilidad;
CREATE POLICY hu007_auditoria_clinica ON public.auditoria_trazabilidad AS RESTRICTIVE FOR SELECT TO authenticated USING (
 CASE WHEN tabla_referencia='dispensaciones' THEN EXISTS(SELECT 1 FROM public.dispensaciones d
   WHERE d.id=entidad_referencia_id AND public.puede_consultar_ficha_hu006(d.area_origen))
 WHEN detalles_extra ? 'ficha_id' THEN EXISTS(SELECT 1 FROM public.dispensaciones d
   WHERE d.id::text=detalles_extra->>'ficha_id' AND public.puede_consultar_ficha_hu006(d.area_origen))
 ELSE true END);
NOTIFY pgrst,'reload schema';
COMMIT;
