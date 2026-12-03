-- Historial personal de Farmacia, solo consulta y alcance validado en servidor.
-- Conserva UTC de almacenamiento y límites de calendario America/Lima.
BEGIN;
CREATE OR REPLACE FUNCTION public.consultar_historial_farmacia_hu006(p_historial text, p_area text DEFAULT NULL::text, p_estado text DEFAULT NULL::text, p_tipo_ficha text DEFAULT NULL::text, p_prioridad text DEFAULT NULL::text, p_turno text DEFAULT NULL::text, p_busqueda text DEFAULT NULL::text, p_limite integer DEFAULT 40, p_desde integer DEFAULT 0, p_fecha_inicio date DEFAULT NULL, p_fecha_fin date DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
 SET TimeZone TO 'America/Lima'
AS $function$
DECLARE
  v_historial text := upper(btrim(coalesce(p_historial,'')));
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
  IF v_uid IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ADMINISTRADOR','FARMACIA') THEN
    RAISE EXCEPTION 'Sin permiso para consultar pedidos clínicos.' USING ERRCODE='42501'; END IF;
  IF v_historial NOT IN ('REGISTRADAS','ATENDIDAS') THEN RAISE EXCEPTION 'Seleccione un historial válido.' USING ERRCODE='22023'; END IF;
  IF upper(COALESCE(v_area,''))='TODAS' THEN v_area:=NULL; END IF;
  IF v_area IS NOT NULL THEN
    SELECT codigo INTO v_area FROM public.areas WHERE lower(codigo)=lower(v_area);
    IF NOT FOUND THEN RAISE EXCEPTION 'El área solicitada no existe.' USING ERRCODE='22023'; END IF;
    IF NOT public.puede_consultar_ficha_hu006(v_area) THEN
      RAISE EXCEPTION 'No tienes permiso para consultar pedidos de esa área.' USING ERRCODE='42501'; END IF;
  END IF;

  IF p_fecha_inicio IS NOT NULL AND p_fecha_fin IS NOT NULL AND p_fecha_inicio > p_fecha_fin THEN
    RAISE EXCEPTION 'La fecha de inicio no puede ser posterior a la fecha de fin.' USING ERRCODE='22023';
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
      AND (
        (v_historial='REGISTRADAS' AND d.solicitado_por=v_uid)
        OR (v_historial='ATENDIDAS' AND (
          d.preparado_por=v_uid OR d.anulado_por=v_uid
          OR EXISTS(SELECT 1 FROM public.operaciones_atencion_ficha op
            WHERE op.ficha_id=d.id AND op.usuario_id=v_uid
              AND op.accion IN ('INICIAR_PREPARACION','MARCAR_LISTO_RECOJO','ANULAR_FICHA'))
          OR EXISTS(SELECT 1 FROM public.auditoria_trazabilidad au
            WHERE au.entidad_referencia_id=d.id AND au.tabla_referencia='dispensaciones'
              AND au.usuario_id=v_uid AND au.tipo_evento IN
                ('FICHA_EN_PREPARACION','FICHA_DESPACHO_ACTUALIZADO','FICHA_LISTA_PARA_RECOJO',
                 'FICHA_ANULADA','FICHA_ANULADA_CON_CONTRAASIENTO'))
        ))
      )
  ), fichas_filtradas AS (
    SELECT d.* FROM fichas_contexto d
    WHERE (p_fecha_inicio IS NULL OR d.fecha_creacion >= (p_fecha_inicio::timestamp AT TIME ZONE 'America/Lima'))
      AND (p_fecha_fin IS NULL OR d.fecha_creacion < ((p_fecha_fin + 1)::timestamp AT TIME ZONE 'America/Lima'))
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
$function$;
REVOKE ALL ON FUNCTION public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date) TO authenticated;
COMMENT ON FUNCTION public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date) IS 'Historial personal de fichas registradas o atendidas. Fechas de creación inclusivas de Perú. No registra movimientos.';
NOTIFY pgrst,'reload schema';
COMMIT;
