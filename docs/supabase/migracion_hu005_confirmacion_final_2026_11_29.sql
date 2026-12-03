-- HU-005: confirmación final y fotografía calculada por servidor. Sin cambio de stock.
BEGIN;
CREATE OR REPLACE FUNCTION public.previsualizar_pedido_kit_hu005(p_datos jsonb,p_ficha uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE
  v_area text:=p_datos->>'area_origen'; v_kit uuid:=NULLIF(p_datos->>'kit_id','')::uuid;
  v_nombre text; v_original jsonb; v_base jsonb; v_items jsonb; v_excluidos jsonb;
  v_actual jsonb; v_item jsonb; v_med uuid; v_origen uuid; v_kit_fuentes uuid[];
BEGIN
  IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ENFERMERIA','ADMINISTRADOR')
    OR NOT public.puede_registrar_ficha_area(v_area) THEN
    RAISE EXCEPTION 'No tienes permiso para confirmar un pedido de esta área.' USING ERRCODE='42501'; END IF;
  IF p_ficha IS NOT NULL THEN
    SELECT d.solicitud_datos->'confirmacion_kit' INTO v_original FROM public.dispensaciones d
      WHERE d.id=p_ficha AND d.area_origen=v_area AND d.estado='SOLICITADO';
    IF NOT FOUND THEN RAISE EXCEPTION 'La ficha no está disponible para editar en esta área.' USING ERRCODE='42501'; END IF;
  END IF;
  IF jsonb_typeof(p_datos->'items') IS DISTINCT FROM 'array'
    OR jsonb_array_length(p_datos->'items') NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'Selecciona entre 1 y 500 productos.' USING ERRCODE='22023'; END IF;
  IF (SELECT count(DISTINCT i->>'medicamento_id') FROM jsonb_array_elements(p_datos->'items') i)
    <>jsonb_array_length(p_datos->'items') THEN
    RAISE EXCEPTION 'No se permiten productos duplicados.' USING ERRCODE='22023'; END IF;
  IF v_kit IS NOT NULL THEN
    SELECT k.nombre INTO v_nombre FROM public.kits k WHERE k.id=v_kit AND k.area_destino=v_area
      AND (k.activo OR EXISTS(SELECT 1 FROM public.dispensaciones d WHERE d.id=p_ficha AND d.kit_id=k.id));
    IF NOT FOUND THEN RAISE EXCEPTION 'Selecciona un kit activo de esta área.' USING ERRCODE='22023'; END IF;
  END IF;
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_datos->'items') LOOP
    v_med:=(v_item->>'medicamento_id')::uuid;
    IF COALESCE((v_item->>'cantidad')::integer,0)<=0 THEN
      RAISE EXCEPTION 'Las cantidades deben ser mayores que cero.' USING ERRCODE='22023'; END IF;
    v_origen:=public.validar_origen_item_ficha_hu004(v_item,v_med,v_area,p_ficha,v_kit);
    IF v_origen IS NOT NULL THEN v_kit_fuentes:=array_append(v_kit_fuentes,v_origen); END IF;
  END LOOP;
  v_kit_fuentes:=array_append(v_kit_fuentes,v_kit);
  IF v_original->>'kit_id' IS NOT DISTINCT FROM v_kit::text THEN
    v_nombre:=COALESCE(v_original->>'kit_nombre',v_nombre);
    v_base:=v_original->'contenido_base';
  END IF;
  IF v_base IS NULL THEN
    SELECT COALESCE(jsonb_agg(jsonb_build_object('medicamento_id',ki.medicamento_id,
      'cantidad',ki.cantidad,'categoria_item',ki.seccion) ORDER BY ki.medicamento_id),'[]'::jsonb)
      INTO v_base FROM public.kit_items ki JOIN public.medicamentos m ON m.id=ki.medicamento_id
      WHERE ki.kit_id=v_kit AND m.activo;
  END IF;
  SELECT jsonb_agg(jsonb_build_object('medicamento_id',m.id,'nombre',m.nombre_comercial,
      'laboratorio',m.laboratorio,'categoria_item',i->>'categoria_item','solicitado',(i->>'cantidad')::integer,
      'disponible',CASE WHEN m.activo THEN COALESCE(s.farmacia_disponible,0) ELSE 0 END,
      'faltante',GREATEST((i->>'cantidad')::integer-CASE WHEN m.activo THEN COALESCE(s.farmacia_disponible,0) ELSE 0 END,0),
      'activo',m.activo,'origen_kit',COALESCE((i->>'origen_kit')::boolean,false)) ORDER BY m.id)
    INTO v_items FROM jsonb_array_elements(p_datos->'items') i JOIN public.medicamentos m ON m.id=(i->>'medicamento_id')::uuid
    LEFT JOIN public.stock_ficha_productos_hu004(ARRAY(SELECT (x->>'medicamento_id')::uuid
      FROM jsonb_array_elements(p_datos->'items') x)) s ON s.id=m.id;
  IF jsonb_array_length(COALESCE(v_items,'[]'))<>jsonb_array_length(p_datos->'items') THEN
    RAISE EXCEPTION 'Uno de los productos ya no existe.' USING ERRCODE='22023'; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('kit_id',ki.kit_id,'medicamento_id',m.id,
    'nombre',m.nombre_comercial,'cantidad',ki.cantidad,'solicitado',ki.cantidad,'disponible',0,'faltante',ki.cantidad,'motivo','Producto deshabilitado')
    ORDER BY ki.kit_id,m.id),'[]'::jsonb) INTO v_excluidos
    FROM public.kit_items ki JOIN public.medicamentos m ON m.id=ki.medicamento_id
    WHERE ki.kit_id=ANY(v_kit_fuentes) AND NOT m.activo;
  SELECT jsonb_agg(jsonb_build_object('medicamento_id',(i->>'medicamento_id')::uuid,
    'cantidad',(i->>'cantidad')::integer,'categoria_item',i->>'categoria_item') ORDER BY (i->>'medicamento_id')::uuid)
    INTO v_actual FROM jsonb_array_elements(p_datos->'items') i;
  RETURN jsonb_build_object('version',1,'kit_id',v_kit,'kit_nombre',v_nombre,
    'contenido_base',v_base,'pedido_personalizado',v_actual IS DISTINCT FROM v_base,
    'items',v_items,'excluidos',v_excluidos,'completo',
    NOT EXISTS(SELECT 1 FROM jsonb_array_elements(v_items) i WHERE (i->>'faltante')::integer>0)
      AND jsonb_array_length(v_excluidos)=0,'generada_en',clock_timestamp());
END;
$fn$;
REVOKE ALL ON FUNCTION public.previsualizar_pedido_kit_hu005(jsonb,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.previsualizar_pedido_kit_hu005(jsonb,uuid) TO authenticated;

DO $patch$
DECLARE v_def text; v_firma regprocedure;
  v_marca text:=$old$  p_datos := jsonb_set(p_datos,'{items}',v_items);$old$;
  v_nuevo text:=$new$  p_datos := jsonb_set(p_datos,'{items}',v_items);
  -- HU005_CONFIRMACION_FINAL: recomputar y comparar antes de persistir.
  IF v_kit_id IS NOT NULL OR EXISTS(SELECT 1 FROM jsonb_array_elements(v_items) i WHERE (i->>'origen_kit')::boolean) THEN
    v_confirmacion_hu005:=public.previsualizar_pedido_kit_hu005(p_datos,p_id);
    IF p_datos->'confirmacion_kit' IS NULL OR p_datos->'confirmacion_kit'='null'::jsonb THEN
      RAISE EXCEPTION 'Revisa la confirmación final del kit antes de enviar el pedido.' USING ERRCODE='22023'; END IF;
    IF ((p_datos->'confirmacion_kit')-'generada_en') IS DISTINCT FROM (v_confirmacion_hu005-'generada_en') THEN
      RAISE EXCEPTION 'La disponibilidad o el kit cambió. Revisa y confirma nuevamente el pedido.' USING ERRCODE='40001'; END IF;
    v_confirmacion_hu005:=v_confirmacion_hu005||jsonb_build_object('confirmada_en',clock_timestamp(),'confirmada_por',auth.uid());
    p_datos:=jsonb_set(p_datos,'{confirmacion_kit}',v_confirmacion_hu005);
  ELSE
    p_datos:=p_datos-'confirmacion_kit';
  END IF;$new$;
BEGIN
  v_firma:='public.registrar_ficha_hu003(uuid,uuid,jsonb)'::regprocedure;
  SELECT replace(pg_get_functiondef(v_firma),chr(13),'') INTO v_def;
  v_marca:=replace(v_marca,chr(13),''); v_nuevo:=replace(v_nuevo,chr(13),'');
  IF position('HU005_CONFIRMACION_FINAL' in v_def)=0 THEN
    IF position(v_marca in v_def)=0 OR position('  v_items JSONB;' in v_def)=0 THEN
      RAISE EXCEPTION 'Revisar contrato de registro antes de aplicar HU-005'; END IF;
    v_def:=replace(v_def,'  v_items JSONB;',E'  v_items JSONB;\n  v_confirmacion_hu005 JSONB;');
    v_def:=replace(v_def,v_marca,v_nuevo);
  END IF;
  IF position('''confirmacion_kit'', p_datos->''confirmacion_kit''' in v_def)=0 THEN
    IF position('''total_items'', jsonb_array_length(v_items)' in v_def)=0 THEN
      RAISE EXCEPTION 'Revisar contrato de auditoría HU-005'; END IF;
    v_def:=replace(v_def,'''total_items'', jsonb_array_length(v_items)',
      '''total_items'', jsonb_array_length(v_items), ''confirmacion_kit'', p_datos->''confirmacion_kit''');
  END IF;
  EXECUTE v_def;
  FOR v_firma IN SELECT oid::regprocedure FROM pg_proc WHERE pronamespace='public'::regnamespace
    AND proname IN ('obtener_detalle_ficha_hu007','listar_fichas_hu006','listar_fichas_recientes_hu003') LOOP
    SELECT replace(pg_get_functiondef(v_firma),chr(13),'') INTO v_def;
    v_def:=replace(v_def,'COALESCE(k.nombre, '''') ILIKE',
      'COALESCE(d.solicitud_datos #>> ''{confirmacion_kit,kit_nombre}'',k.nombre, '''') ILIKE');
    v_def:=replace(v_def,'k.nombre AS kit_nombre',
      'COALESCE(d.solicitud_datos #>> ''{confirmacion_kit,kit_nombre}'',k.nombre) AS kit_nombre');
    v_def:=replace(v_def,'''kit_nombre'', k.nombre,',
      '''kit_nombre'', COALESCE(d.solicitud_datos #>> ''{confirmacion_kit,kit_nombre}'',k.nombre),');
    IF position('''confirmacion_kit''' in v_def)=0 AND position('''kit_id'', v_ficha.kit_id,' in v_def)>0 THEN
      v_def:=replace(v_def,'''kit_id'', v_ficha.kit_id,',
        E'''kit_id'', v_ficha.kit_id,\n    ''confirmacion_kit'', v_ficha.solicitud_datos->''confirmacion_kit'',');
    END IF;
    EXECUTE v_def;
  END LOOP;
END;
$patch$;
NOTIFY pgrst,'reload schema';
COMMIT;
