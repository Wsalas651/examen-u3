-- Proyección visual de Farmacia y consulta separada de Almacén.
-- Sin columnas nuevas ni movimientos de inventario; preserva permisos e idempotencia.
BEGIN;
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
  IF v_uid IS NULL OR v_rol IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión para consultar el detalle de la ficha.' USING ERRCODE = '42501';
  END IF;

  IF p_ficha_id IS NULL THEN
    RAISE EXCEPTION 'Identificador de ficha inválido.';
  END IF;

  SELECT
    d.*,
    COALESCE(a.nombre, d.area_origen) AS area_nombre,
    COALESCE(a.tema_color, 'AZUL') AS area_tema_color,
    k.nombre AS kit_nombre,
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

  IF v_rol = 'ENFERMERIA'
     AND NOT public.sitra_usuario_tiene_area(v_ficha.area_origen)
     AND v_ficha.solicitado_por IS DISTINCT FROM v_uid THEN
    RAISE EXCEPTION 'No tienes permiso para ver esta ficha del área %.', v_ficha.area_origen USING ERRCODE = '42501';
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

DO $migration$
DECLARE
  v_firma regprocedure := 'public.procesar_ficha_dispensacion_hu008_hu011(uuid,uuid,text,jsonb,text,text,uuid,text)'::regprocedure;
  v_def text;
  v_antes text := 'SET cantidad_entregada = LEAST(v_item_row.cantidad_solicitada, v_stock_disp),';
  v_despues text := 'SET cantidad_entregada = v_item_row.cantidad_solicitada,';
BEGIN
  SELECT pg_get_functiondef(v_firma) INTO v_def;
  IF position(v_antes in v_def)>0 THEN
    EXECUTE replace(v_def,v_antes,v_despues);
  ELSIF position(v_despues in v_def)=0 THEN
    RAISE EXCEPTION 'La función de atención cambió: revisar la sugerencia inicial antes de migrar.';
  END IF;
END;
$migration$;

NOTIFY pgrst, 'reload schema';
COMMIT;
