-- HU-004: procedencia por componente autorizada en servidor; no mueve stock.
BEGIN;
ALTER TABLE public.dispensacion_items ADD COLUMN IF NOT EXISTS kit_origen_id uuid
  REFERENCES public.kits(id) ON DELETE RESTRICT;
CREATE INDEX IF NOT EXISTS dispensacion_items_kit_origen_idx
  ON public.dispensacion_items(kit_origen_id) WHERE kit_origen_id IS NOT NULL;
COMMENT ON COLUMN public.dispensacion_items.kit_origen_id IS
  'Plantilla origen validada del componente; independiente de su sección y cantidad editable.';

CREATE OR REPLACE FUNCTION public.validar_origen_item_ficha_hu004(
  p_item jsonb,p_medicamento uuid,p_area text,p_ficha uuid,p_kit_cabecera uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $func$
DECLARE v_origen uuid; v_kit public.kits%ROWTYPE;
BEGIN
  IF NOT public.puede_registrar_ficha_area(p_area) THEN
    RAISE EXCEPTION 'No tienes permiso para registrar productos en esta área.' USING ERRCODE='42501';
  END IF;
  v_origen:=NULLIF(p_item->>'kit_origen_id','')::uuid;
  IF NOT COALESCE((p_item->>'origen_kit')::boolean,false) THEN
    IF v_origen IS NOT NULL THEN
      RAISE EXCEPTION 'Un producto individual no puede declarar un kit de origen.' USING ERRCODE='22023';
    END IF;
    RETURN NULL;
  END IF;
  v_origen:=COALESCE(v_origen,p_kit_cabecera);
  IF v_origen IS NULL THEN
    RAISE EXCEPTION 'El producto marcado como kit no identifica una plantilla válida.' USING ERRCODE='22023';
  END IF;
  SELECT * INTO v_kit FROM public.kits WHERE id=v_origen FOR SHARE;
  IF NOT FOUND OR v_kit.area_destino<>p_area THEN
    RAISE EXCEPTION 'El kit de origen no pertenece al área solicitante.' USING ERRCODE='22023';
  END IF;
  -- Una copia ya acreditada conserva su origen al cambiar/inactivar la plantilla.
  IF p_ficha IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.dispensacion_items i JOIN public.dispensaciones d ON d.id=i.dispensacion_id
    WHERE d.id=p_ficha AND d.area_origen=p_area AND d.estado='SOLICITADO'
      AND i.medicamento_id=p_medicamento AND i.origen_kit
      AND (i.kit_origen_id=v_origen OR (i.kit_origen_id IS NULL AND d.kit_id=v_origen
        AND EXISTS(SELECT 1 FROM public.kit_items ki WHERE ki.kit_id=v_origen AND ki.medicamento_id=p_medicamento)))
  ) THEN RETURN v_origen; END IF;
  IF NOT v_kit.activo THEN
    RAISE EXCEPTION 'El kit de origen está inactivo para incorporar nuevos productos.' USING ERRCODE='22023';
  END IF;
  PERFORM ki.id FROM public.kit_items ki
    WHERE ki.kit_id=v_origen AND ki.medicamento_id=p_medicamento FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El producto no pertenece al kit de origen declarado.' USING ERRCODE='22023';
  END IF;
  RETURN v_origen;
END;
$func$;
REVOKE ALL ON FUNCTION public.validar_origen_item_ficha_hu004(jsonb,uuid,text,uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.validar_origen_item_ficha_hu004(jsonb,uuid,text,uuid,uuid) TO authenticated;

DO $patch$
DECLARE v_def text; v_firma regprocedure;
  v_marca text:=$old$    v_origen_kit := COALESCE((v_item->>'origen_kit')::BOOLEAN, false);$old$;
  v_reemplazo text:=$new$    v_kit_origen_id := public.validar_origen_item_ficha_hu004(v_item,v_med_id,v_area.codigo,p_id,v_kit_id);
    v_origen_kit := v_kit_origen_id IS NOT NULL;
    v_items_validados := v_items_validados || jsonb_build_array(v_item ||
      jsonb_build_object('kit_origen_id',v_kit_origen_id,'origen_kit',v_origen_kit));$new$;
  v_pos integer;
BEGIN
  v_firma:='public.registrar_ficha_hu003(uuid,uuid,jsonb)'::regprocedure;
  SELECT replace(pg_get_functiondef(v_firma),chr(13),'') INTO v_def;
  v_marca:=replace(v_marca,chr(13),''); v_reemplazo:=replace(v_reemplazo,chr(13),'');
  IF position('v_items_validados JSONB' in v_def)=0 THEN
    IF position(v_marca in v_def)=0 OR position('  -- Persistencia de cabecera (INSERT o UPDATE)' in v_def)=0 THEN
      RAISE EXCEPTION 'Registro HU-003 no reconocido: revisar contrato antes de migrar.';
    END IF;
    v_def:=replace(v_def,'  v_origen_kit BOOLEAN;',E'  v_origen_kit BOOLEAN;\n  v_kit_origen_id UUID;\n  v_items_validados JSONB := ''[]''::jsonb;');
    v_pos:=position(v_marca in v_def);
    v_def:=overlay(v_def placing v_reemplazo from v_pos for length(v_marca));
    v_def:=replace(v_def,v_marca,E'    v_kit_origen_id := NULLIF(v_item->>''kit_origen_id'','''')::uuid;\n    v_origen_kit := v_kit_origen_id IS NOT NULL;');
    v_def:=replace(v_def,'  -- Persistencia de cabecera (INSERT o UPDATE)',E'  v_items := v_items_validados;\n  p_datos := jsonb_set(p_datos,''{items}'',v_items);\n\n  -- Persistencia de cabecera (INSERT o UPDATE)');
    v_def:=replace(v_def,E'      origen_kit,\n      precio_kairos_aplicado,',E'      origen_kit,\n      kit_origen_id,\n      precio_kairos_aplicado,');
    v_def:=replace(v_def,E'      v_origen_kit,\n      v_med.precio_kairos,',E'      v_origen_kit,\n      v_kit_origen_id,\n      v_med.precio_kairos,');
    IF position(E'      kit_origen_id,\n' in v_def)=0 THEN RAISE EXCEPTION 'No se pudo ampliar la persistencia por ítem.'; END IF;
    EXECUTE v_def;
  END IF;
  FOR v_firma IN SELECT oid::regprocedure FROM pg_proc
    WHERE pronamespace='public'::regnamespace AND proname IN
      ('obtener_detalle_ficha_hu007','listar_fichas_hu006','listar_fichas_recientes_hu003') LOOP
    SELECT replace(pg_get_functiondef(v_firma),chr(13),'') INTO v_def;
    IF position('''kit_origen_id''' in v_def)=0 THEN
      IF position('''origen_kit'', di.origen_kit,' in v_def)>0 THEN
        EXECUTE replace(v_def,'''origen_kit'', di.origen_kit,',E'''origen_kit'', di.origen_kit,\n          ''kit_origen_id'', di.kit_origen_id,');
      ELSIF position('to_jsonb(i)' in v_def)=0 THEN
        RAISE EXCEPTION 'Revisar respuesta de % para conservar procedencia por producto.',v_firma;
      END IF;
    END IF;
  END LOOP;
  v_firma:='public.administrar_kit_hu018(text,uuid,jsonb)'::regprocedure;
  SELECT replace(pg_get_functiondef(v_firma),chr(13),'') INTO v_def;
  IF position('kit_origen_id=p_id' in v_def)=0 THEN
    v_def:=replace(v_def,
      'IF EXISTS(SELECT 1 FROM public.dispensaciones WHERE kit_id=p_id) THEN',
      'IF EXISTS(SELECT 1 FROM public.dispensaciones WHERE kit_id=p_id) OR EXISTS(SELECT 1 FROM public.dispensacion_items WHERE kit_origen_id=p_id) THEN');
    IF position('kit_origen_id=p_id' in v_def)=0 THEN
      RAISE EXCEPTION 'Revisar protección de borrado del kit antes de migrar.';
    END IF;
    EXECUTE v_def;
  END IF;
END;
$patch$;
NOTIFY pgrst,'reload schema';
COMMIT;
