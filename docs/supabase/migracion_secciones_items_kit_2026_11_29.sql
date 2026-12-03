-- Sección manual de cada componente; no reclasifica productos del catálogo.
-- Los componentes históricos empiezan en Medicamentos por acuerdo del usuario.
BEGIN;
ALTER TABLE public.kit_items
  ADD COLUMN IF NOT EXISTS seccion text NOT NULL DEFAULT 'MEDICAMENTO';
ALTER TABLE public.kit_items DROP CONSTRAINT IF EXISTS kit_items_seccion_check;
ALTER TABLE public.kit_items ADD CONSTRAINT kit_items_seccion_check
  CHECK (seccion IN ('MEDICAMENTO','DISPOSITIVO_MEDICO'));
COMMENT ON COLUMN public.kit_items.seccion IS
  'Sección elegida en este kit; independiente del tipo del catálogo maestro.';

CREATE OR REPLACE FUNCTION public.administrar_kit_hu018(p_accion text, p_id uuid DEFAULT NULL::uuid, p_datos jsonb DEFAULT '{}'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_uid UUID:=auth.uid(); v_kit public.kits%ROWTYPE; v_area public.areas%ROWTYPE;
 v_origen public.kits%ROWTYPE; v_id UUID:=p_id; v_nombre TEXT; v_items JSONB; v_item JSONB;
 v_med UUID; v_cantidad INTEGER; v_ids UUID[]:='{}'; v_antes JSONB; v_despues JSONB; v_evento TEXT;
BEGIN
 -- Bloquea el perfil frente a una revocación concurrente y rechaza explícitamente NULL/inactivos.
 PERFORM 1 FROM public.profiles WHERE id=v_uid AND activo FOR SHARE;
 IF NOT FOUND OR public.sitra_rol_actual() IS NULL THEN
   RAISE EXCEPTION 'Inicia sesión con un perfil activo.' USING ERRCODE='42501'; END IF;
 IF p_accion IS NULL OR p_accion NOT IN ('GUARDAR','ESTADO','ELIMINAR') OR p_datos IS NULL
 OR jsonb_typeof(p_datos)<>'object' THEN RAISE EXCEPTION 'Operación de kit inválida.'; END IF;
 IF p_id IS NOT NULL THEN
   SELECT * INTO v_kit FROM public.kits WHERE id=p_id FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'El kit ya no existe.'; END IF;
   IF NOT public.puede_gestionar_area_kits(v_kit.area_destino) THEN
     RAISE EXCEPTION 'No tienes permisos para gestionar kits de esta área.' USING ERRCODE='42501'; END IF;
   SELECT to_jsonb(v_kit)||jsonb_build_object('items',COALESCE(jsonb_agg(to_jsonb(ki)),'[]'))
   INTO v_antes FROM public.kit_items ki WHERE ki.kit_id=p_id;
 ELSIF p_accion<>'GUARDAR' THEN RAISE EXCEPTION 'Indica el kit.';
 END IF;
 IF p_accion='ELIMINAR' THEN
   IF EXISTS(SELECT 1 FROM public.dispensaciones WHERE kit_id=p_id) THEN
     RAISE EXCEPTION 'El kit tiene fichas y dispensaciones históricas asociadas. Inhabilítalo para conservarlo.'; END IF;
   DELETE FROM public.kit_items WHERE kit_id=p_id;
   DELETE FROM public.kits WHERE kits.id=p_id;
   v_evento:='KIT_ELIMINADO';
 ELSIF p_accion='ESTADO' THEN
   IF jsonb_typeof(p_datos->'activo') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Estado inválido.'; END IF;
   SELECT * INTO STRICT v_area FROM public.areas WHERE codigo=v_kit.area_destino FOR SHARE;
   IF (p_datos->>'activo')::BOOLEAN AND NOT v_area.activo THEN RAISE EXCEPTION 'Habilita primero el área del kit.'; END IF;
   UPDATE public.kits SET activo=(p_datos->>'activo')::BOOLEAN,updated_at=now() WHERE kits.id=p_id;
   v_evento:='KIT_ESTADO';
 ELSE
   v_nombre:=regexp_replace(btrim(COALESCE(p_datos->>'nombre','')),'\s+',' ','g');
   IF length(v_nombre) NOT BETWEEN 3 AND 120 THEN RAISE EXCEPTION 'El nombre debe tener de 3 a 120 caracteres.'; END IF;
   IF length(COALESCE(p_datos->>'descripcion',''))>300 THEN RAISE EXCEPTION 'La descripción admite hasta 300 caracteres.'; END IF;
   -- Coincidencia exacta: nunca convertir UUID/alias operativos a mayúsculas.
   SELECT * INTO v_area FROM public.areas WHERE codigo=p_datos->>'area_destino' FOR SHARE;
   IF NOT FOUND THEN RAISE EXCEPTION 'El área indicada no existe.'; END IF;
   IF NOT public.puede_gestionar_area_kits(v_area.codigo) THEN
     RAISE EXCEPTION 'No tienes permisos para gestionar kits de esta área.' USING ERRCODE='42501'; END IF;
   IF NOT v_area.activo AND (p_id IS NULL OR v_kit.area_destino IS DISTINCT FROM v_area.codigo) THEN
     RAISE EXCEPTION 'No se pueden asignar nuevos kits a un área deshabilitada.'; END IF;
   -- Serializa la comprobación de nombre por área sin imponer cambios a datos históricos.
   PERFORM pg_advisory_xact_lock(hashtextextended(v_area.id::TEXT,171819));
   IF EXISTS(SELECT 1 FROM public.kits k WHERE k.area_destino=v_area.codigo
     AND lower(btrim(k.nombre))=lower(v_nombre) AND k.id IS DISTINCT FROM p_id) THEN
     RAISE EXCEPTION 'Ya existe un kit con el nombre indicado en esta área.'; END IF;
   IF p_datos->>'kit_origen_id' IS NOT NULL THEN
     IF p_id IS NOT NULL THEN RAISE EXCEPTION 'Una variante debe crearse como otro kit.'; END IF;
     SELECT * INTO v_origen FROM public.kits WHERE kits.id=(p_datos->>'kit_origen_id')::UUID FOR SHARE;
     IF NOT FOUND OR NOT public.puede_gestionar_area_kits(v_origen.area_destino)
        OR v_origen.area_destino<>v_area.codigo THEN
       RAISE EXCEPTION 'La variante debe pertenecer al área del kit original.' USING ERRCODE='42501'; END IF;
   END IF;
   v_items:=p_datos->'items';
   IF jsonb_typeof(v_items) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Indica la composición del kit.'; END IF;
   IF jsonb_array_length(v_items) NOT BETWEEN 1 AND 500 THEN RAISE EXCEPTION 'Incluye entre 1 y 500 medicamentos.'; END IF;
   FOR v_item IN SELECT * FROM jsonb_array_elements(v_items) LOOP
     v_med:=(v_item->>'medicamento_id')::UUID;
     IF COALESCE(v_item->>'seccion','MEDICAMENTO') NOT IN ('MEDICAMENTO','DISPOSITIVO_MEDICO') THEN
       RAISE EXCEPTION 'Sección del producto inválida.'; END IF;
     IF jsonb_typeof(v_item->'cantidad') IS DISTINCT FROM 'number' OR COALESCE(v_item->>'cantidad','') !~ '^[0-9]+$' THEN
       RAISE EXCEPTION 'La cantidad debe ser un entero positivo.'; END IF;
     v_cantidad:=(v_item->>'cantidad')::INTEGER;
     IF v_cantidad<=0 OR v_med IS NULL OR v_med=ANY(v_ids) THEN RAISE EXCEPTION 'Cantidad inválida o medicamento repetido.'; END IF;
     -- Permite conservar un componente histórico inactivo; no incorporarlo a un kit nuevo.
     IF NOT EXISTS(SELECT 1 FROM public.medicamentos m WHERE m.id=v_med AND (m.activo OR
       EXISTS(SELECT 1 FROM public.kit_items ki WHERE ki.kit_id=p_id AND ki.medicamento_id=v_med AND ki.cantidad=v_cantidad))) THEN
       RAISE EXCEPTION 'Un medicamento está inactivo o ya no existe. Retíralo o conserva su cantidad histórica.'; END IF;
     v_ids:=array_append(v_ids,v_med);
   END LOOP;
   IF p_id IS NULL THEN
     INSERT INTO public.kits(nombre,descripcion,area_destino,activo)
     VALUES(v_nombre,NULLIF(btrim(p_datos->>'descripcion'),''),v_area.codigo,true) RETURNING kits.id INTO v_id;
     v_evento:=CASE WHEN v_origen.id IS NULL THEN 'KIT_CREADO' ELSE 'KIT_DUPLICADO' END;
   ELSE
     UPDATE public.kits SET nombre=v_nombre,descripcion=NULLIF(btrim(p_datos->>'descripcion'),''),
       area_destino=v_area.codigo,updated_at=now() WHERE kits.id=p_id;
     DELETE FROM public.kit_items WHERE kit_id=p_id;
     v_evento:='KIT_ACTUALIZADO';
   END IF;
   INSERT INTO public.kit_items(kit_id,medicamento_id,cantidad,seccion)
     SELECT v_id,(x->>'medicamento_id')::UUID,(x->>'cantidad')::INTEGER,COALESCE(x->>'seccion','MEDICAMENTO') FROM jsonb_array_elements(v_items) x;
 END IF;
 IF p_accion<>'ELIMINAR' THEN
   SELECT to_jsonb(k)||jsonb_build_object('items',(SELECT COALESCE(jsonb_agg(to_jsonb(ki)),'[]')
     FROM public.kit_items ki WHERE ki.kit_id=v_id)) INTO v_despues FROM public.kits k WHERE k.id=v_id;
 END IF;
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
   estado_anterior,estado_nuevo,descripcion)
 VALUES(v_evento,v_id,'kits',v_uid,v_antes,v_despues||jsonb_build_object('kit_origen_id',v_origen.id),
   'Gestión de plantilla por área; no mueve stock ni modifica fichas anteriores.');
 RETURN v_id;
END; $function$
;
CREATE OR REPLACE FUNCTION public.listar_kits_hu017(p_area text DEFAULT NULL::text, p_solo_activos boolean DEFAULT NULL::boolean)
 RETURNS TABLE(id uuid, nombre text, descripcion text, area_destino text, area_nombre text, area_codigo_interno text, activo boolean, created_at timestamp with time zone, updated_at timestamp with time zone, total_items bigint, items jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 PERFORM public.contexto_kits_por_area();
 RETURN QUERY SELECT k.id,k.nombre,k.descripcion,k.area_destino,COALESCE(a.nombre,k.area_destino),
 COALESCE(a.codigo_interno,k.area_destino),k.activo,k.created_at,k.updated_at,count(ki.id),
 COALESCE(jsonb_agg(jsonb_build_object('id',ki.id,'medicamento_id',ki.medicamento_id,
 'nombre_comercial',m.nombre_comercial,'presentacion',m.presentacion,'laboratorio',m.laboratorio,
 'seccion',ki.seccion,'cantidad',ki.cantidad,'activo',m.activo) ORDER BY m.nombre_comercial,ki.id)
 FILTER(WHERE ki.id IS NOT NULL),'[]')
 FROM public.kits k LEFT JOIN public.areas a ON a.codigo=k.area_destino
 LEFT JOIN public.kit_items ki ON ki.kit_id=k.id LEFT JOIN public.medicamentos m ON m.id=ki.medicamento_id
 WHERE public.puede_consultar_area_kits(k.area_destino)
 AND (p_area IS NULL OR a.codigo=p_area OR a.id::TEXT=p_area)
 AND (p_solo_activos IS NULL OR k.activo=p_solo_activos)
 GROUP BY k.id,a.nombre,a.codigo_interno ORDER BY k.activo DESC,lower(k.nombre),k.id;
END; $function$
;
CREATE OR REPLACE FUNCTION public.contexto_registro_ficha_hu003(p_area text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_perfil public.profiles%ROWTYPE;
  v_areas JSONB;
  v_financiamientos JSONB;
  v_doctores JSONB;
  v_receptores JSONB;
  v_kits JSONB;
BEGIN
  SELECT * INTO v_perfil FROM public.profiles WHERE id = auth.uid() AND activo;
  IF NOT FOUND OR v_perfil.rol IS NULL OR v_perfil.rol NOT IN ('ADMINISTRADOR', 'ENFERMERIA', 'FARMACIA', 'JEFATURA_FARMACIA') THEN
    RAISE EXCEPTION 'No tienes permisos para acceder al registro de fichas.' USING ERRCODE = '42501';
  END IF;

  -- Áreas clínicas activas autorizadas para el usuario
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', a.id,
        'codigo', a.codigo,
        'codigo_interno', a.codigo_interno,
        'nombre', a.nombre,
        'tema_color', a.tema_color,
        'activo', a.activo
      ) ORDER BY a.nombre
    ),
    '[]'::JSONB
  ) INTO v_areas
  FROM public.areas a
  WHERE a.activo
    AND upper(translate(btrim(a.codigo), 'ÁÉÍÓÚáéíóú', 'AEIOUaeiou')) !~ '^(FARMACIA|ALMACEN|JEFATURA)([ _-]|$)'
    AND (
      v_perfil.rol IN ('ADMINISTRADOR', 'FARMACIA', 'JEFATURA_FARMACIA')
      OR EXISTS (
        SELECT 1 FROM public.profile_areas pa
        WHERE pa.profile_id = v_perfil.id AND pa.area_id = a.id
      )
    );

  -- Financiamientos activos y su lista de medicamentos cubiertos
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', f.id,
        'nombre', f.nombre,
        'tipo', f.tipo,
        'descripcion', f.descripcion,
        'porcentaje_descuento', f.porcentaje_descuento,
        'medicamentos', COALESCE(
          (
            SELECT jsonb_agg(fm.medicamento_id)
            FROM public.financiamiento_medicamentos fm
            WHERE fm.financiamiento_id = f.id
          ),
          '[]'::JSONB
        )
      ) ORDER BY f.tipo, f.nombre
    ),
    '[]'::JSONB
  ) INTO v_financiamientos
  FROM public.financiamientos f
  WHERE f.activo;

  -- Doctores registrados activos en public.doctores
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', d.id,
        'nombre', d.nombre,
        'colegiatura', d.colegiatura,
        'especialidad', d.especialidad, 'colegio_codigo', d.colegio_codigo, 'colegio_sigla', (select c.sigla from public.colegios_profesionales c where c.codigo=d.colegio_codigo), 'areas', coalesce((select jsonb_agg(da.area_codigo) from public.doctor_areas da where da.doctor_id=d.id),'[]'::jsonb)
      ) ORDER BY lower(d.nombre), d.id
    ),
    '[]'::JSONB
  ) INTO v_doctores
  FROM public.doctores d
  WHERE d.activo;

  -- Personal receptor activo de Enfermería/Técnico asignado a las áreas clínicas
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', p.id,
        'nombre', p.nombre,
        'cargo', COALESCE(p.cargo, 'Enfermería / Técnico'),
        'areas', COALESCE(
          (
            SELECT jsonb_agg(a.codigo ORDER BY a.codigo)
            FROM public.profile_areas pa
            JOIN public.areas a ON a.id = pa.area_id
            WHERE pa.profile_id = p.id AND a.activo
          ),
          '[]'::JSONB
        )
      ) ORDER BY lower(p.nombre), p.id
    ),
    '[]'::JSONB
  ) INTO v_receptores
  FROM public.profiles p
  WHERE p.activo
    AND p.rol = 'ENFERMERIA'
    AND (
      p_area IS NULL
      OR EXISTS (
        SELECT 1 FROM public.profile_areas pa
        JOIN public.areas a ON a.id = pa.area_id
        WHERE pa.profile_id = p.id AND a.codigo = p_area
      )
    );

  -- Kits activos disponibles para el área con stock disponible actual en Farmacia por cada ítem
  WITH stock_actual AS (
    SELECT
      s.medicamento_id,
      s.farmacia_disponible,
      s.almacen_disponible,
      s.en_transito
    FROM public.consultar_stock_ubicaciones('', 0, 500) s
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', k.id,
        'nombre', k.nombre,
        'descripcion', k.descripcion,
        'area_destino', k.area_destino,
        'area_nombre', COALESCE(a.nombre, k.area_destino),
        'items', COALESCE(
          (
            SELECT jsonb_agg(
              jsonb_build_object(
                'medicamento_id', ki.medicamento_id,
                'nombre_comercial', m.nombre_comercial,
                'principio_activo', m.principio_activo,
                'presentacion', m.presentacion,
                'laboratorio', m.laboratorio,
                'unidad', m.unidad_presentacion,
                'categoria', ki.seccion,
                'precio_kairos', m.precio_kairos,
                'cantidad', ki.cantidad,
                'activo', m.activo,
                'farmacia_disponible', COALESCE(st.farmacia_disponible, 0),
                'almacen_disponible', COALESCE(st.almacen_disponible, 0),
                'en_transito', COALESCE(st.en_transito, 0)
              ) ORDER BY m.nombre_comercial, ki.id
            )
            FROM public.kit_items ki
            JOIN public.medicamentos m ON m.id = ki.medicamento_id
            LEFT JOIN stock_actual st ON st.medicamento_id = ki.medicamento_id
            WHERE ki.kit_id = k.id
          ),
          '[]'::JSONB
        )
      ) ORDER BY lower(k.nombre), k.id
    ),
    '[]'::JSONB
  ) INTO v_kits
  FROM public.kits k
  JOIN public.areas a ON a.codigo = k.area_destino
  WHERE k.activo
    AND a.activo
    AND public.puede_consultar_area_kits(k.area_destino)
    AND (p_area IS NULL OR k.area_destino = p_area);

  RETURN jsonb_build_object(
    'rol', v_perfil.rol,
    'usuario_id', v_perfil.id,
    'usuario_nombre', v_perfil.nombre,
    'areas', v_areas,
    'financiamientos', v_financiamientos,
    'doctores', v_doctores, 'procedencias', coalesce((select jsonb_agg(jsonb_build_object('codigo',p.codigo,'nombre',p.nombre) order by p.nombre) from public.procedencias_paciente p where p.activo),'[]'::jsonb),
    'receptores', v_receptores,
    'kits', v_kits
  );
END;
$function$
;
NOTIFY pgrst, 'reload schema';
COMMIT;
