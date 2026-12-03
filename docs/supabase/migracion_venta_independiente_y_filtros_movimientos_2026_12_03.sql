BEGIN;
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='medicamentos' AND column_name='precio_venta') THEN
  ALTER TABLE public.medicamentos ADD COLUMN precio_venta numeric(12,2) CHECK(precio_venta>=0);
  -- Copia inicial explícita, no una regla de cálculo ni sincronización futura.
  UPDATE public.medicamentos m SET precio_venta=x.precio_venta FROM (
   SELECT DISTINCT ON(medicamento_id) medicamento_id,precio_venta FROM public.lotes ORDER BY medicamento_id,fecha_ingreso DESC,id DESC
  ) x WHERE x.medicamento_id=m.id;
 END IF;
END $$;
CREATE OR REPLACE FUNCTION public.editar_medicamento_con_precios(p_id uuid,p_datos jsonb,
 p_lote_id uuid DEFAULT NULL,p_compra numeric DEFAULT NULL,p_venta numeric DEFAULT NULL,
 p_anteriores jsonb DEFAULT NULL,p_motivo text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE antes public.medicamentos; nuevo public.medicamentos; lote public.lotes; despues public.lotes;
BEGIN
 IF coalesce(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','ALMACEN') THEN RAISE EXCEPTION 'Solo Almacén o Administración puede editar medicamentos.' USING ERRCODE='42501'; END IF;
 IF p_datos IS NULL OR jsonb_typeof(p_datos)<>'object' OR EXISTS(SELECT 1 FROM jsonb_object_keys(p_datos) k WHERE k NOT IN
 ('gtin','nombre_comercial','principio_activo','presentacion','laboratorio','cod_art','precio_venta','precio_kairos','registro_sanitario','unidad_presentacion','cantidad_por_presentacion','requiere_cadena_frio','temperatura_min','temperatura_max','categoria','activo')) THEN RAISE EXCEPTION 'Datos de medicamento inválidos.'; END IF;
 SELECT * INTO antes FROM public.medicamentos WHERE id=p_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El medicamento no está disponible.'; END IF;
 nuevo:=jsonb_populate_record(antes,p_datos);
 IF nullif(btrim(nuevo.nombre_comercial),'') IS NULL OR nullif(btrim(nuevo.gtin),'') IS NULL OR nuevo.cantidad_por_presentacion<=0 THEN RAISE EXCEPTION 'Completa el nombre, GTIN y unidades por presentación.'; END IF;
 IF nuevo.requiere_cadena_frio AND nuevo.temperatura_min>nuevo.temperatura_max THEN RAISE EXCEPTION 'La temperatura mínima debe ser menor o igual a la máxima.'; END IF;
 IF nuevo.precio_kairos<0 THEN RAISE EXCEPTION 'El precio de referencia no puede ser negativo.'; END IF;
 IF nuevo.precio_venta<0 OR nuevo.precio_venta::text IN ('NaN','Infinity','-Infinity') THEN RAISE EXCEPTION 'Precio de venta inválido.'; END IF;
 IF p_lote_id IS NULL AND p_datos ? 'precio_venta' THEN
  IF p_anteriores IS DISTINCT FROM jsonb_build_object('venta_medicamento',antes.precio_venta) THEN RAISE EXCEPTION 'El precio cambió. Actualiza antes de guardar.' USING ERRCODE='40001'; END IF;
  IF antes.precio_venta IS DISTINCT FROM nuevo.precio_venta AND (p_motivo IS NULL OR length(btrim(p_motivo)) NOT BETWEEN 1 AND 1000) THEN RAISE EXCEPTION 'Justifica el cambio de precio de venta.'; END IF;
 END IF;
 IF p_lote_id IS NOT NULL THEN
  SELECT * INTO lote FROM public.lotes WHERE id=p_lote_id AND medicamento_id=p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'El lote no pertenece a este medicamento.'; END IF;
  IF p_compra<0 OR p_venta<0 THEN RAISE EXCEPTION 'Los precios no pueden ser negativos.'; END IF;
  IF p_anteriores IS DISTINCT FROM jsonb_build_object('compra',lote.precio_compra,'venta',lote.precio_venta) THEN RAISE EXCEPTION 'Los precios cambiaron en otra sesión. Actualiza antes de guardar.' USING ERRCODE='40001'; END IF;
  IF lote.precio_compra IS DISTINCT FROM p_compra OR lote.precio_venta IS DISTINCT FROM p_venta THEN
   IF p_motivo IS NULL OR length(btrim(p_motivo)) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Indica el motivo del cambio de precios.'; END IF;
   UPDATE public.lotes SET precio_compra=p_compra,precio_venta=p_venta WHERE id=p_lote_id RETURNING * INTO despues;
   INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,lote_id,usuario_id,entidad_referencia_id,tabla_referencia,
    estado_anterior,estado_nuevo,descripcion,detalles_extra)
   VALUES('PRECIOS_LOTE_ACTUALIZADOS',p_id,p_lote_id,auth.uid(),p_lote_id,'lotes',to_jsonb(lote),to_jsonb(despues),
    'Actualización de precios del lote',jsonb_build_object('motivo',btrim(p_motivo),'numero_lote',lote.numero_lote));
  END IF;
 END IF;
 UPDATE public.medicamentos SET gtin=nuevo.gtin,nombre_comercial=nuevo.nombre_comercial,principio_activo=nuevo.principio_activo,
 presentacion=nuevo.presentacion,laboratorio=nuevo.laboratorio,cod_art=nuevo.cod_art,precio_kairos=nuevo.precio_kairos,precio_venta=nuevo.precio_venta,
 registro_sanitario=nuevo.registro_sanitario,unidad_presentacion=nuevo.unidad_presentacion,cantidad_por_presentacion=nuevo.cantidad_por_presentacion,
 requiere_cadena_frio=nuevo.requiere_cadena_frio,temperatura_min=nuevo.temperatura_min,temperatura_max=nuevo.temperatura_max,categoria=nuevo.categoria,activo=nuevo.activo
 WHERE id=p_id RETURNING * INTO nuevo;
 IF to_jsonb(antes) IS DISTINCT FROM to_jsonb(nuevo) THEN
  INSERT INTO public.auditoria_trazabilidad(tipo_evento,medicamento_id,usuario_id,entidad_referencia_id,tabla_referencia,estado_anterior,estado_nuevo,descripcion,detalles_extra)
  VALUES('MEDICAMENTO_EDITADO',p_id,auth.uid(),p_id,'medicamentos',to_jsonb(antes),to_jsonb(nuevo),'Edición de ficha técnica del medicamento',jsonb_build_object('motivo',p_motivo));
 END IF;
EXCEPTION WHEN unique_violation THEN
 RAISE EXCEPTION 'El GTIN o código interno ya está registrado.' USING ERRCODE='23505';
END;$$;
CREATE OR REPLACE FUNCTION public.pagina_movimientos_kardex(p_medicamento_id uuid,p_lote_id uuid DEFAULT NULL,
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
 SELECT * FROM base b WHERE (p_tipo IS NULL OR b.tipo_evento=p_tipo OR b.naturaleza=p_tipo)
 AND (nullif(btrim(p_busqueda),'') IS NULL OR concat_ws(' ',b.tipo_evento,b.numero_lote,b.usuario_nombre,b.codigo_pedido,b.numero_ficha,b.documento,b.area_origen,b.area_destino) ILIKE '%'||btrim(p_busqueda)||'%')
 ), pagina AS (SELECT * FROM filtrados ORDER BY fecha DESC,id DESC OFFSET p_desde LIMIT p_limite)
 SELECT jsonb_build_object('tipos',coalesce((SELECT jsonb_agg(t ORDER BY t) FROM (SELECT DISTINCT tipo_evento t FROM base b WHERE nullif(btrim(p_busqueda),'') IS NULL OR concat_ws(' ',b.tipo_evento,b.numero_lote,b.usuario_nombre,b.codigo_pedido,b.numero_ficha,b.documento,b.area_origen,b.area_destino) ILIKE '%'||btrim(p_busqueda)||'%') x),'[]'),'total',(SELECT count(*) FROM filtrados),'movimientos',coalesce((SELECT jsonb_agg(jsonb_build_object(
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

-- Al registrar un medicamento nuevo, conservar su venta manual como dato del catálogo.
DO $m$
DECLARE ddl text;
BEGIN
 ddl:=pg_get_functiondef('public.registrar_ingreso_lote_hu024(uuid,jsonb,jsonb)'::regprocedure);
 IF position('VENTA_MANUAL_CATALOGO' IN ddl)=0 THEN
  IF position('INSERT INTO public.lotes(' IN ddl)=0 THEN RAISE EXCEPTION 'Contrato de ingreso no reconocido.'; END IF;
  ddl:=replace(ddl,'INSERT INTO public.lotes(',
   '/* VENTA_MANUAL_CATALOGO */ IF p_medicamento IS NOT NULL AND v_anterior IS NULL THEN UPDATE public.medicamentos SET precio_venta=(p_datos->>''precio_venta'')::numeric WHERE id=v_med; END IF; INSERT INTO public.lotes(');
  ddl:=replace(ddl,'Consulte Ingresos y correcciones','Consulte el Kardex');
  EXECUTE ddl;
 END IF;
END $m$;
NOTIFY pgrst,'reload schema';
COMMIT;
