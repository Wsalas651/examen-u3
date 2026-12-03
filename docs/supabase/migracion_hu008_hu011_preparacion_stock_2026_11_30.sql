-- Acuerdo 30/11: salida FEFO al marcar listo, recepción sin segundo descuento,
-- cancelación de listo con existencia física confirmada; recibido queda cerrado.
BEGIN;
CREATE TABLE public.operaciones_atencion_ficha(
 operacion_id uuid PRIMARY KEY, ficha_id uuid NOT NULL REFERENCES public.dispensaciones(id),
 usuario_id uuid NOT NULL REFERENCES public.profiles(id), accion text NOT NULL, datos jsonb NOT NULL,
 creado_en timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.operaciones_atencion_ficha ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.operaciones_atencion_ficha FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.operaciones_atencion_ficha TO service_role;
-- Todas las escrituras de la app usan RPC SECURITY DEFINER; impedir saltarse la transacción.
REVOKE INSERT,UPDATE,DELETE ON public.dispensaciones,public.dispensacion_items,public.dispensacion_item_lotes FROM authenticated,anon;
CREATE OR REPLACE FUNCTION public.procesar_atencion_ficha_hu008(
 p_operacion_id uuid,p_ficha_id uuid,p_accion text,p_items jsonb DEFAULT '[]',p_notas text DEFAULT NULL,
 p_motivo text DEFAULT NULL,p_receptor_id uuid DEFAULT NULL,p_recibido_por text DEFAULT NULL,
 p_confirmar_existencia boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $function$
DECLARE
  v_usuario UUID := auth.uid();
  v_rol TEXT := public.sitra_rol_actual();
  v_accion TEXT := upper(btrim(COALESCE(p_accion, '')));
  v_notas TEXT := NULLIF(btrim(COALESCE(p_notas, '')), '');
  v_motivo TEXT := NULLIF(btrim(COALESCE(p_motivo, '')), '');
  v_ficha public.dispensaciones%ROWTYPE;
  v_estado_anterior TEXT;
  v_item_json JSONB;
  v_item_id UUID;
  v_med_id UUID;
  v_cant_entregada INTEGER;
  v_obs_item TEXT;
  v_item_row RECORD;
  v_stock_disp INTEGER;
  v_total_entregado INTEGER := 0;
  v_total_solicitado INTEGER := 0;
  v_receptor_id UUID;
  v_recibido_por TEXT;
  v_receptor public.profiles%ROWTYPE;
  v_restante INTEGER;
  v_tomar INTEGER;
  v_costo_acumulado NUMERIC(14, 4);
  v_stock_lote RECORD;
  v_lote_desp RECORD;
  v_devolver INTEGER;
  v_unidades_reingresadas INTEGER := 0;
  v_lotes_afectados INTEGER := 0;
  v_operacion public.operaciones_atencion_ficha%ROWTYPE;
  v_datos jsonb;
  v_ids uuid[]:='{}';
  v_resultado jsonb;
BEGIN
 IF v_usuario IS NULL OR v_rol IS NULL OR v_rol NOT IN('ADMINISTRADOR','FARMACIA','ENFERMERIA') THEN
  RAISE EXCEPTION 'Sin permiso para operar este pedido.' USING ERRCODE='42501'; END IF;
 IF p_operacion_id IS NULL OR p_ficha_id IS NULL THEN RAISE EXCEPTION 'Falta identificar la operación y el pedido.' USING ERRCODE='22023'; END IF;
 IF v_accion NOT IN('INICIAR_PREPARACION','MARCAR_LISTO_RECOJO','CONFIRMAR_ENTREGA','ANULAR_FICHA') THEN
  RAISE EXCEPTION 'Usa Iniciar preparación o Marcar listo para recojo; no se guarda un avance separado.' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(700812,hashtext(p_operacion_id::text));
 PERFORM pg_advisory_xact_lock(700811,hashtext(p_ficha_id::text));
 SELECT * INTO STRICT v_ficha FROM public.dispensaciones WHERE id=p_ficha_id FOR UPDATE;
 IF NOT public.puede_consultar_ficha_hu006(v_ficha.area_origen) THEN RAISE EXCEPTION 'Pedido de un área no autorizada.' USING ERRCODE='42501'; END IF;
 v_datos:=jsonb_build_object('items',coalesce(p_items,'[]'),'notas',v_notas,'motivo',v_motivo,
   'receptor_id',p_receptor_id,'existencia',coalesce(p_confirmar_existencia,false));
 SELECT * INTO v_operacion FROM public.operaciones_atencion_ficha WHERE operacion_id=p_operacion_id;
 IF FOUND THEN
  IF v_operacion.ficha_id<>p_ficha_id OR v_operacion.usuario_id<>v_usuario OR v_operacion.accion<>v_accion OR v_operacion.datos<>v_datos THEN
   RAISE EXCEPTION 'El identificador ya corresponde a otra operación. Actualiza el pedido.' USING ERRCODE='40001'; END IF;
  RETURN public.obtener_detalle_ficha_hu007(p_ficha_id);
 END IF;
 IF v_ficha.estado IN('ENTREGADO','CANCELADO') THEN RAISE EXCEPTION 'El pedido está cerrado; solo permite consulta.' USING ERRCODE='22023'; END IF;
 v_estado_anterior:=v_ficha.estado;
 IF v_accion IN('INICIAR_PREPARACION','MARCAR_LISTO_RECOJO') AND v_rol NOT IN('FARMACIA','ADMINISTRADOR') THEN
  RAISE EXCEPTION 'Solo Farmacia puede preparar este pedido.' USING ERRCODE='42501'; END IF;
 IF v_accion='INICIAR_PREPARACION' THEN
  IF v_ficha.estado NOT IN('SOLICITADO','EN_PREPARACION') THEN RAISE EXCEPTION 'Este pedido ya está listo.'; END IF;
  IF v_ficha.estado='SOLICITADO' THEN
   UPDATE public.dispensacion_items SET cantidad_entregada=cantidad_solicitada WHERE dispensacion_id=p_ficha_id;
   UPDATE public.dispensaciones SET estado='EN_PREPARACION',preparado_por=v_usuario,fecha_preparacion=now(),updated_at=now() WHERE id=p_ficha_id;
  END IF;
 ELSIF v_accion='MARCAR_LISTO_RECOJO' THEN
  IF v_ficha.estado NOT IN('EN_PREPARACION','LISTO_PARA_RECOJO') OR EXISTS(SELECT 1 FROM public.dispensacion_item_lotes WHERE dispensacion_id=p_ficha_id) THEN
   RAISE EXCEPTION 'Inicia la preparación antes de marcar listo. Un pedido listo no permite editar cantidades.'; END IF;
  IF jsonb_typeof(p_items) IS DISTINCT FROM 'array' OR jsonb_array_length(p_items)<>(SELECT count(*) FROM public.dispensacion_items WHERE dispensacion_id=p_ficha_id) THEN
   RAISE EXCEPTION 'Revisa todos los productos del pedido antes de marcar listo.'; END IF;
  FOR v_item_json IN SELECT value FROM jsonb_array_elements(p_items) LOOP
   v_item_id:=nullif(v_item_json->>'item_id','')::uuid;
   IF v_item_id IS NULL OR v_item_id=ANY(v_ids) THEN RAISE EXCEPTION 'Producto duplicado o sin identificar.'; END IF;
   v_ids:=array_append(v_ids,v_item_id);
   SELECT * INTO STRICT v_item_row FROM public.dispensacion_items WHERE id=v_item_id AND dispensacion_id=p_ficha_id FOR UPDATE;
   v_cant_entregada:=(v_item_json->>'cantidad_entregada')::integer;
   v_obs_item:=nullif(btrim(v_item_json->>'observacion_item'),'');
   IF v_cant_entregada IS NULL OR v_cant_entregada<0 THEN RAISE EXCEPTION 'La cantidad a preparar no puede ser negativa.'; END IF;
   IF v_cant_entregada<>v_item_row.cantidad_solicitada AND v_obs_item IS NULL THEN
    RAISE EXCEPTION 'Cada cantidad distinta de lo solicitado requiere una observación en ese producto.'; END IF;
   IF length(v_obs_item)>500 THEN RAISE EXCEPTION 'La observación admite hasta 500 caracteres.'; END IF;
   UPDATE public.dispensacion_items SET cantidad_entregada=v_cant_entregada,observacion_item=v_obs_item WHERE id=v_item_id;
  END LOOP;
  -- Orden común de bloqueo para dos pedidos que compiten por los mismos lotes.
  PERFORM s.id FROM public.inventario_stock s JOIN public.lotes l ON l.id=s.lote_id
   WHERE s.area_codigo='FARMACIA' AND l.medicamento_id IN(SELECT medicamento_id FROM public.dispensacion_items WHERE dispensacion_id=p_ficha_id)
   ORDER BY s.lote_id FOR UPDATE OF s;
    -- Recorrer ítems, verificar totales y ejecutar descuento único FEFO por lote en FARMACIA
    FOR v_item_row IN
      SELECT
        di.*,
        m.nombre_comercial,
        m.precio_kairos
      FROM public.dispensacion_items di
      JOIN public.medicamentos m ON m.id = di.medicamento_id
      WHERE di.dispensacion_id = p_ficha_id
      ORDER BY di.id ASC
      FOR UPDATE OF di
    LOOP
      v_total_solicitado := v_total_solicitado + v_item_row.cantidad_solicitada;
      v_total_entregado := v_total_entregado + v_item_row.cantidad_entregada;

      IF v_item_row.cantidad_entregada <> v_item_row.cantidad_solicitada
         AND NULLIF(btrim(COALESCE(v_item_row.observacion_item, '')), '') IS NULL THEN
        RAISE EXCEPTION 'El ítem "%" tiene entrega parcial (% de % solicitados). Debe contar con observación justificativa.',
          v_item_row.nombre_comercial, v_item_row.cantidad_entregada, v_item_row.cantidad_solicitada;
      END IF;

      IF v_item_row.cantidad_entregada > 0 THEN
        v_restante := v_item_row.cantidad_entregada;
        v_costo_acumulado := 0;

        FOR v_stock_lote IN
          SELECT
            s.id AS stock_id,
            s.lote_id,
            s.cantidad AS cantidad_actual,
            l.numero_lote,
            l.fecha_vencimiento,
            COALESCE(l.precio_compra, 0) AS costo_lote,
            COALESCE(l.precio_venta, v_item_row.precio_unitario_aplicado, v_item_row.precio_kairos, 0) AS precio_lote
          FROM public.inventario_stock s
          JOIN public.lotes l ON l.id = s.lote_id
          WHERE l.medicamento_id = v_item_row.medicamento_id
            AND s.area_codigo = 'FARMACIA'
            AND s.cantidad > 0
            AND l.activo = true
            AND l.fecha_vencimiento >= CURRENT_DATE
          ORDER BY l.fecha_vencimiento ASC, l.created_at ASC, l.id ASC
          FOR UPDATE OF s
        LOOP
          EXIT WHEN v_restante <= 0;

          v_tomar := LEAST(v_restante, v_stock_lote.cantidad_actual);

          UPDATE public.inventario_stock
             SET cantidad = cantidad - v_tomar,
                 updated_at = now()
           WHERE id = v_stock_lote.stock_id;

          INSERT INTO public.dispensacion_item_lotes(
            dispensacion_id,
            dispensacion_item_id,
            medicamento_id,
            lote_id,
            cantidad,
            cantidad_reingresada,
            costo_compra_lote,
            precio_venta_lote
          ) VALUES (
            p_ficha_id,
            v_item_row.id,
            v_item_row.medicamento_id,
            v_stock_lote.lote_id,
            v_tomar,
            0,
            v_stock_lote.costo_lote,
            v_stock_lote.precio_lote
          );

          v_costo_acumulado := v_costo_acumulado + (v_tomar * v_stock_lote.costo_lote);
          v_restante := v_restante - v_tomar;
          v_lotes_afectados := v_lotes_afectados + 1;

          INSERT INTO public.auditoria_trazabilidad(
            tipo_evento,
            entidad_referencia_id,
            tabla_referencia,
            usuario_id,
            area_origen,
            area_destino,
            medicamento_id,
            lote_id,
            cantidad,
            descripcion,
            detalles_extra
          ) VALUES (
            'SALIDA_FARMACIA_PREPARACION',
            p_ficha_id,
            'dispensaciones',
            v_usuario,
            'FARMACIA',
            v_ficha.area_origen,
            v_item_row.medicamento_id,
            v_stock_lote.lote_id,
            v_tomar,
            'Despacho FEFO de ' || v_tomar || ' und. de ' || v_item_row.nombre_comercial || ' (Lote ' || v_stock_lote.numero_lote || ') en ficha ' || v_ficha.numero_ficha || ' hacia ' || v_ficha.area_origen,
            jsonb_build_object(
              'ficha_id', p_ficha_id,
              'numero_ficha', v_ficha.numero_ficha,
              'dispensacion_item_id', v_item_row.id,
              'tipo_ficha', v_ficha.tipo_ficha,
              'numero_lote', v_stock_lote.numero_lote,
              'fecha_vencimiento', v_stock_lote.fecha_vencimiento,
              'costo_compra_lote', v_stock_lote.costo_lote,
              'precio_venta_lote', v_stock_lote.precio_lote,
              'precio_unitario_aplicado', v_item_row.precio_unitario_aplicado
            )
          );
        END LOOP;

        IF v_restante > 0 THEN
          RAISE EXCEPTION 'Stock vigente insuficiente en Farmacia para "%" al marcar listo para recojo (faltan % unidades). Ajusta la cantidad despachada.',
            v_item_row.nombre_comercial, v_restante;
        END IF;

        UPDATE public.dispensacion_items
           SET costo_unitario_aplicado = round(v_costo_acumulado / v_item_row.cantidad_entregada, 2)
         WHERE id = v_item_row.id;
      END IF;
    END LOOP;

    IF v_total_entregado <= 0 THEN
      RAISE EXCEPTION 'No se puede marcar listo con 0 unidades despachadas en total.';
    END IF;


  UPDATE public.dispensaciones SET estado='LISTO_PARA_RECOJO',fecha_listo_recojo=now(),
   preparado_por=coalesce(preparado_por,v_usuario),notas_farmacia=v_notas,updated_at=now() WHERE id=p_ficha_id;
 ELSIF v_accion='CONFIRMAR_ENTREGA' THEN
  IF v_rol<>'ENFERMERIA' OR NOT public.puede_consultar_ficha_hu006(v_ficha.area_origen) THEN
   RAISE EXCEPTION 'La recepción física la confirma el personal del área solicitante.' USING ERRCODE='42501'; END IF;
  IF v_ficha.estado<>'LISTO_PARA_RECOJO' OR NOT EXISTS(SELECT 1 FROM public.dispensacion_item_lotes WHERE dispensacion_id=p_ficha_id) THEN
   RAISE EXCEPTION 'Farmacia debe revisar y marcar listo este pedido antes de recibirlo.'; END IF;
  IF p_receptor_id IS DISTINCT FROM v_usuario THEN RAISE EXCEPTION 'Debes confirmar tu propia recepción.' USING ERRCODE='42501'; END IF;
  v_recibido_por:=public.validar_receptor_ficha_hu003(v_usuario,v_ficha.area_origen);
  UPDATE public.dispensaciones SET estado='ENTREGADO',entregado_por=v_usuario,receptor_id=v_usuario,
   recibido_por=v_recibido_por,observacion_entrega=v_notas,fecha_entrega=now(),updated_at=now() WHERE id=p_ficha_id;
 ELSIF v_accion='ANULAR_FICHA' THEN
  IF length(coalesce(v_motivo,'')) NOT BETWEEN 5 AND 500 THEN RAISE EXCEPTION 'El motivo es obligatorio (5 a 500 caracteres).'; END IF;
  IF v_rol='ENFERMERIA' AND (v_ficha.estado<>'SOLICITADO' OR v_ficha.solicitado_por<>v_usuario) THEN
   RAISE EXCEPTION 'Solo puedes cancelar tu pedido antes de que Farmacia lo tome.' USING ERRCODE='42501'; END IF;
  IF v_ficha.estado='LISTO_PARA_RECOJO' AND EXISTS(SELECT 1 FROM public.dispensacion_item_lotes WHERE dispensacion_id=p_ficha_id) THEN
   IF v_rol NOT IN('FARMACIA','ADMINISTRADOR') OR NOT coalesce(p_confirmar_existencia,false) THEN
    RAISE EXCEPTION 'Farmacia debe confirmar que conserva físicamente todos los productos antes de reincorporarlos.' USING ERRCODE='22023'; END IF;
      -- Contra-asiento: reingresar cada lote descontado al stock de FARMACIA sin borrar movimientos históricos
      FOR v_lote_desp IN
        SELECT
          dil.id,
          dil.medicamento_id,
          dil.lote_id,
          dil.cantidad,
          dil.cantidad_reingresada,
          l.numero_lote,
          m.nombre_comercial
        FROM public.dispensacion_item_lotes dil
        JOIN public.lotes l ON l.id = dil.lote_id
        JOIN public.medicamentos m ON m.id = dil.medicamento_id
        WHERE dil.dispensacion_id = p_ficha_id
          AND dil.cantidad > dil.cantidad_reingresada
        ORDER BY dil.id ASC
        FOR UPDATE OF dil
      LOOP
        v_devolver := v_lote_desp.cantidad - v_lote_desp.cantidad_reingresada;

        INSERT INTO public.inventario_stock(
          lote_id,
          area_codigo,
          cantidad,
          updated_at
        ) VALUES (
          v_lote_desp.lote_id,
          'FARMACIA',
          v_devolver,
          now()
        )
        ON CONFLICT (lote_id, area_codigo)
        DO UPDATE SET
          cantidad = public.inventario_stock.cantidad + EXCLUDED.cantidad,
          updated_at = now();

        UPDATE public.dispensacion_item_lotes
           SET cantidad_reingresada = cantidad,
               reingresado_at = now()
         WHERE id = v_lote_desp.id;

        v_unidades_reingresadas := v_unidades_reingresadas + v_devolver;
        v_lotes_afectados := v_lotes_afectados + 1;

        INSERT INTO public.auditoria_trazabilidad(
          tipo_evento,
          entidad_referencia_id,
          tabla_referencia,
          usuario_id,
          area_origen,
          area_destino,
          medicamento_id,
          lote_id,
          cantidad,
          descripcion,
          detalles_extra
        ) VALUES (
          'REINGRESO_ANULACION_FICHA',
          p_ficha_id,
          'dispensaciones',
          v_usuario,
          v_ficha.area_origen,
          'FARMACIA',
          v_lote_desp.medicamento_id,
          v_lote_desp.lote_id,
          v_devolver,
          'Contra-asiento de reingreso a Farmacia de ' || v_devolver || ' und. de ' || v_lote_desp.nombre_comercial || ' (Lote ' || v_lote_desp.numero_lote || ') por anulación de ficha ' || v_ficha.numero_ficha,
          jsonb_build_object(
            'ficha_id', p_ficha_id,
            'numero_ficha', v_ficha.numero_ficha,
            'numero_lote', v_lote_desp.numero_lote,
            'motivo_anulacion', v_motivo,
            'operacion_id', p_operacion_id
          )
        );
      END LOOP;

  END IF;
  UPDATE public.dispensaciones SET estado='CANCELADO',anulado_por=v_usuario,motivo_anulacion=v_motivo,fecha_anulacion=now(),updated_at=now() WHERE id=p_ficha_id;
 END IF;
 SELECT * INTO v_ficha FROM public.dispensaciones WHERE id=p_ficha_id;
 -- Una segunda toma con otro identificador no produce otra transición ni otro aviso.
 IF v_estado_anterior IS DISTINCT FROM v_ficha.estado THEN
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,area_origen,area_destino,cantidad,
    estado_anterior,estado_nuevo,descripcion,detalles_extra)
  VALUES(CASE v_accion WHEN 'INICIAR_PREPARACION' THEN 'FICHA_EN_PREPARACION' WHEN 'MARCAR_LISTO_RECOJO' THEN 'FICHA_LISTA_PARA_RECOJO'
    WHEN 'CONFIRMAR_ENTREGA' THEN 'FICHA_ENTREGADA' ELSE 'FICHA_ANULADA' END,p_ficha_id,'dispensaciones',v_usuario,
    'FARMACIA',v_ficha.area_origen,(SELECT sum(cantidad_entregada) FROM public.dispensacion_items WHERE dispensacion_id=p_ficha_id),
    jsonb_build_object('estado',v_estado_anterior),jsonb_build_object('estado',v_ficha.estado),
    CASE v_accion WHEN 'MARCAR_LISTO_RECOJO' THEN 'Pedido listo; unidades separadas y descontadas de Farmacia'
     WHEN 'CONFIRMAR_ENTREGA' THEN 'Recepción física confirmada por el área, sin nuevo descuento'
     WHEN 'ANULAR_FICHA' THEN v_motivo ELSE 'Farmacia inició la preparación' END,
    jsonb_build_object('ficha_id',p_ficha_id,'operacion_id',p_operacion_id,'motivo',v_motivo,
     'existencia_fisica_confirmada',coalesce(p_confirmar_existencia,false),'unidades_reintegradas',v_unidades_reingresadas,
     'accion',CASE WHEN v_accion='ANULAR_FICHA' AND v_rol='FARMACIA' AND v_estado_anterior='SOLICITADO' THEN 'RECHAZO_FARMACIA' ELSE v_accion END,
     'productos',(SELECT jsonb_agg(jsonb_build_object('medicamento_id',medicamento_id,'solicitado',cantidad_solicitada,
      'preparado',cantidad_entregada,'observacion',observacion_item)) FROM public.dispensacion_items WHERE dispensacion_id=p_ficha_id)));
 END IF;
 INSERT INTO public.operaciones_atencion_ficha(operacion_id,ficha_id,usuario_id,accion,datos) VALUES(p_operacion_id,p_ficha_id,v_usuario,v_accion,v_datos);
 UPDATE public.dispensaciones SET operacion_atencion_id=p_operacion_id WHERE id=p_ficha_id;
 RETURN public.obtener_detalle_ficha_hu007(p_ficha_id);
END;$function$;
REVOKE ALL ON FUNCTION public.procesar_atencion_ficha_hu008(uuid,uuid,text,jsonb,text,text,uuid,text,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.procesar_atencion_ficha_hu008(uuid,uuid,text,jsonb,text,text,uuid,text,boolean) TO authenticated;
CREATE OR REPLACE FUNCTION public.procesar_ficha_dispensacion_hu008_hu011(p_operacion_id uuid,p_ficha_id uuid,p_accion text,
 p_items jsonb DEFAULT '[]',p_notas text DEFAULT NULL,p_motivo text DEFAULT NULL,p_receptor_id uuid DEFAULT NULL,p_recibido_por text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $fn$
 SELECT public.procesar_atencion_ficha_hu008(p_operacion_id,p_ficha_id,p_accion,p_items,p_notas,p_motivo,p_receptor_id,p_recibido_por,false);
$fn$;
CREATE OR REPLACE FUNCTION public.consultar_kardex_medicamento_hu025(p_medicamento_id uuid, p_limite integer DEFAULT 150)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_rol TEXT := public.sitra_rol_actual();
  v_uid UUID := auth.uid();
  v_limite INTEGER := LEAST(GREATEST(COALESCE(p_limite, 150), 1), 500);
  v_resultado JSONB;
BEGIN
  IF v_uid IS NULL OR v_rol IS NULL THEN
    RAISE EXCEPTION 'Debes iniciar sesión para consultar el Kardex del producto.' USING ERRCODE = '42501';
  END IF;

  IF p_medicamento_id IS NULL THEN
    RAISE EXCEPTION 'Identificador de medicamento inválido.';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', a.id,
        'tipo_evento', a.tipo_evento,
        'naturaleza_movimiento', CASE
          WHEN a.tipo_evento IN ('INGRESO_ALMACEN', 'REGISTRO_MEDICAMENTO_LOTE', 'INGRESO_LOTE_EXISTENTE', 'REINGRESO_ANULACION_FICHA') THEN 'ENTRADA'
          WHEN a.tipo_evento IN ('CONSUMO_FICHA_AREA', 'SALIDA_FARMACIA_PREPARACION', 'DISPENSACION_AREA') THEN 'SALIDA'
          WHEN a.tipo_evento IN (
            'TRANSFERENCIA_FARMACIA',
            'TRANSFERENCIA_ALMACEN_FARMACIA',
            'ENVIO_ALMACEN_A_FARMACIA',
            'CONFIRMAR_RECEPCION_FARMACIA',
            'RECHAZAR_ENVIO_FARMACIA',
            'DESPACHO_PEDIDO_ABASTECIMIENTO',
            'CONFIRMAR_RECEPCION_PEDIDO_ABASTECIMIENTO',
            'DESPACHO_PEDIDO',
            'RECEPCION_PEDIDO'
          ) THEN 'TRANSFERENCIA'
          ELSE 'AJUSTE'
        END,
        'fecha_evento', a.fecha,
        'usuario_id', a.usuario_id,
        'usuario_nombre', COALESCE(u.nombre, 'Sistema'),
        'usuario_rol', u.rol,
        'area_origen', a.area_origen,
        'area_destino', a.area_destino,
        'lote_id', a.lote_id,
        'numero_lote', COALESCE(l.numero_lote, a.detalles_extra->>'numero_lote'),
        'fecha_vencimiento', l.fecha_vencimiento,
        'cantidad', a.cantidad,
        'entidad_referencia_id', a.entidad_referencia_id,
        'tabla_referencia', a.tabla_referencia,
        'numero_ficha', a.detalles_extra->>'numero_ficha',
        'descripcion', a.descripcion,
        'detalles_extra', a.detalles_extra
      )
      ORDER BY a.fecha DESC, a.id DESC
    ),
    '[]'::JSONB
  ) INTO v_resultado
  FROM (
    SELECT *
    FROM public.auditoria_trazabilidad a
    WHERE a.medicamento_id = p_medicamento_id
    ORDER BY a.fecha DESC, a.id DESC
    LIMIT v_limite
  ) a
  LEFT JOIN public.profiles u ON u.id = a.usuario_id
  LEFT JOIN public.lotes l ON l.id = a.lote_id;

  RETURN v_resultado;
END;
$function$
;
NOTIFY pgrst,'reload schema';
COMMIT;
