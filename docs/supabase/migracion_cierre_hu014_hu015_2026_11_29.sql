-- HU-014/HU-015: rotación segura y registro completo en una transacción.
BEGIN;
CREATE OR REPLACE FUNCTION public.credenciales_gemini_rotacion_servidor()
RETURNS TABLE(id uuid,clave text) LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role' THEN
  RAISE EXCEPTION 'Acceso reservado al servidor.' USING ERRCODE='42501'; END IF;
 -- La activa es la preferida; las demás son alternativas guardadas, no deshabilitadas.
 RETURN QUERY SELECT c.id,s.decrypted_secret FROM public.claves_ia c
  JOIN vault.decrypted_secrets s ON s.id=c.id
  ORDER BY c.activa DESC,c.creado_en,c.id;
END;
$fn$;
REVOKE ALL ON FUNCTION public.credenciales_gemini_rotacion_servidor() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.credenciales_gemini_rotacion_servidor() TO service_role;

-- Disponible con cualquier llave guardada, aun si se eliminó la preferida.
CREATE OR REPLACE FUNCTION public.estado_clave_ia() RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=auth.uid() AND activo AND rol IN ('ADMINISTRADOR','ALMACEN')) THEN
  RAISE EXCEPTION 'Sin permiso para consultar el servicio IA.' USING ERRCODE='42501'; END IF;
 RETURN EXISTS(SELECT 1 FROM public.claves_ia);
END;
$fn$;
REVOKE ALL ON FUNCTION public.estado_clave_ia() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.estado_clave_ia() TO authenticated;

CREATE OR REPLACE FUNCTION public.registrar_ingreso_lote_hu024(p_operacion_id uuid, p_datos jsonb, p_medicamento jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_actor UUID:=auth.uid();v_rol TEXT;v_med UUID;v_lote public.lotes%ROWTYPE;
 v_op RECORD;v_cantidad INTEGER;v_datos JSONB;v_numero TEXT;v_frio BOOLEAN;v_anterior JSONB;v_gtin TEXT;v_categoria TEXT;
BEGIN
 SELECT rol INTO v_rol FROM public.profiles WHERE id=v_actor AND activo;
 IF v_actor IS NULL OR v_rol IS NULL OR v_rol NOT IN ('ALMACEN','ADMINISTRADOR') THEN
  RAISE EXCEPTION 'Solo Almacén puede registrar ingresos.'; END IF;
 IF p_operacion_id IS NULL OR p_datos IS NULL OR jsonb_typeof(p_datos)<>'object' THEN RAISE EXCEPTION 'Ingreso no válido.'; END IF;
 v_datos:=jsonb_build_object('ingreso',p_datos,'medicamento',p_medicamento);
 PERFORM pg_advisory_xact_lock(hashtextextended(v_actor::text||p_operacion_id::text,0));
 SELECT * INTO v_op FROM public.operaciones_ingreso_lote WHERE usuario_id=v_actor AND operacion_id=p_operacion_id;
 IF FOUND THEN
  IF v_op.datos<>v_datos OR v_op.accion<>'INGRESO' THEN RAISE EXCEPTION 'La clave de envío corresponde a otro contenido.'; END IF;
  RETURN v_op.resultado;
 END IF;
 IF COALESCE(p_datos->>'cantidad','') !~ '^[0-9]+$' OR (p_datos->>'cantidad')::numeric NOT BETWEEN 1 AND 2147483647 THEN
  RAISE EXCEPTION 'La cantidad debe ser un entero positivo.'; END IF;
 v_cantidad:=(p_datos->>'cantidad')::integer;v_numero:=upper(btrim(p_datos->>'numero_lote'));
 IF v_numero IS NULL OR length(v_numero) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Ingrese un número de lote válido.'; END IF;
 IF p_datos->>'fecha_vencimiento' IS NULL OR (p_datos->>'fecha_vencimiento')::date<=CURRENT_DATE THEN
  RAISE EXCEPTION 'El vencimiento debe ser posterior a hoy.'; END IF;
 IF NULLIF(p_datos->>'fecha_fabricacion','')::date>(p_datos->>'fecha_vencimiento')::date THEN RAISE EXCEPTION 'Fabricación posterior al vencimiento.'; END IF;
 IF p_datos->>'justificacion' IS NULL OR p_datos->>'justificacion' NOT IN ('Compra','Donacion') THEN RAISE EXCEPTION 'Seleccione Compra o Donación.'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_each(p_datos) e WHERE e.key IN ('precio_compra','precio_venta') AND e.value<>'null'
  AND (jsonb_typeof(e.value)<>'number' OR e.value::numeric<0 OR e.value::numeric>99999999.99)) THEN
  RAISE EXCEPTION 'El precio debe ser un número entre cero y 99999999.99.'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.areas WHERE codigo='ALMACEN' AND activo) THEN RAISE EXCEPTION 'Almacén no está habilitado.'; END IF;
 IF p_medicamento IS NOT NULL THEN
  IF jsonb_typeof(p_medicamento)<>'object' OR NULLIF(btrim(p_medicamento->>'gtin'),'') IS NULL
   OR NULLIF(btrim(p_medicamento->>'nombre_comercial'),'') IS NULL OR NULLIF(btrim(p_medicamento->>'principio_activo'),'') IS NULL
   OR NULLIF(btrim(p_medicamento->>'presentacion'),'') IS NULL THEN RAISE EXCEPTION 'Complete los datos del medicamento nuevo.'; END IF;
  IF COALESCE((p_medicamento->>'cantidad_por_presentacion')::integer,1)<=0
   OR COALESCE((p_medicamento->>'precio_kairos')::numeric,0)<0
   OR COALESCE((p_medicamento->>'temperatura_min')::numeric,2)>COALESCE((p_medicamento->>'temperatura_max')::numeric,8) THEN
   RAISE EXCEPTION 'Revise presentación, precio y rango de temperatura del medicamento.'; END IF;
  v_gtin:=btrim(p_medicamento->>'gtin');
  v_categoria:=COALESCE(p_medicamento->>'categoria','MEDICAMENTO');
  IF v_categoria NOT IN ('MEDICAMENTO','DISPOSITIVO_MEDICO') THEN RAISE EXCEPTION 'Categoría no válida.'; END IF;
  -- Serializa también códigos equivalentes EAN-13 / GTIN-14 con cero inicial.
  PERFORM pg_advisory_xact_lock(hashtextextended('medicamento:'||CASE WHEN length(v_gtin)=14 AND left(v_gtin,1)='0' THEN substr(v_gtin,2) ELSE v_gtin END,0));
  v_med:=NULLIF(p_datos->>'medicamento_id','')::uuid;
  IF v_med IS NULL THEN
   SELECT id INTO v_med FROM public.medicamentos WHERE gtin=v_gtin
    OR (length(v_gtin)=13 AND gtin='0'||v_gtin)
    OR (length(v_gtin)=14 AND left(v_gtin,1)='0' AND gtin=substr(v_gtin,2));
  END IF;
  IF v_med IS NOT NULL THEN
   SELECT to_jsonb(m) INTO v_anterior FROM public.medicamentos m WHERE id=v_med AND activo FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'El medicamento no existe o está inhabilitado.'; END IF;
   IF v_anterior->>'gtin' NOT IN (v_gtin,CASE WHEN length(v_gtin)=13 THEN '0'||v_gtin WHEN length(v_gtin)=14 AND left(v_gtin,1)='0' THEN substr(v_gtin,2) ELSE v_gtin END) THEN
    RAISE EXCEPTION 'El GTIN no corresponde al medicamento seleccionado.'; END IF;
   UPDATE public.medicamentos SET
    nombre_comercial=btrim(p_medicamento->>'nombre_comercial'),principio_activo=btrim(p_medicamento->>'principio_activo'),
    presentacion=btrim(p_medicamento->>'presentacion'),laboratorio=NULLIF(btrim(p_medicamento->>'laboratorio'),''),
    cod_art=NULLIF(btrim(p_medicamento->>'cod_art'),''),registro_sanitario=NULLIF(btrim(p_medicamento->>'registro_sanitario'),''),
    unidad_presentacion=COALESCE(NULLIF(btrim(p_medicamento->>'unidad_presentacion'),''),'unidad'),
    cantidad_por_presentacion=COALESCE((p_medicamento->>'cantidad_por_presentacion')::integer,1),
    requiere_cadena_frio=COALESCE((p_medicamento->>'requiere_cadena_frio')::boolean,false),
    temperatura_min=COALESCE((p_medicamento->>'temperatura_min')::numeric,2),temperatura_max=COALESCE((p_medicamento->>'temperatura_max')::numeric,8),
    precio_kairos=(p_medicamento->>'precio_kairos')::numeric,categoria=v_categoria WHERE id=v_med;
  ELSE
  INSERT INTO public.medicamentos(gtin,nombre_comercial,principio_activo,presentacion,laboratorio,cod_art,
   registro_sanitario,unidad_presentacion,cantidad_por_presentacion,requiere_cadena_frio,temperatura_min,temperatura_max,precio_kairos,categoria)
  VALUES(btrim(p_medicamento->>'gtin'),btrim(p_medicamento->>'nombre_comercial'),btrim(p_medicamento->>'principio_activo'),
   btrim(p_medicamento->>'presentacion'),NULLIF(btrim(p_medicamento->>'laboratorio'),''),NULLIF(btrim(p_medicamento->>'cod_art'),''),
   NULLIF(btrim(p_medicamento->>'registro_sanitario'),''),COALESCE(NULLIF(btrim(p_medicamento->>'unidad_presentacion'),''),'unidad'),
   COALESCE((p_medicamento->>'cantidad_por_presentacion')::integer,1),COALESCE((p_medicamento->>'requiere_cadena_frio')::boolean,false),
   COALESCE((p_medicamento->>'temperatura_min')::numeric,2),COALESCE((p_medicamento->>'temperatura_max')::numeric,8),
   (p_medicamento->>'precio_kairos')::numeric,v_categoria) RETURNING id INTO v_med;
  END IF;
 ELSE v_med:=(p_datos->>'medicamento_id')::uuid;
 END IF;
 SELECT requiere_cadena_frio INTO v_frio FROM public.medicamentos WHERE id=v_med AND activo FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'El medicamento no existe o está inhabilitado.'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(v_med::text||':'||v_numero,0));
 IF EXISTS(SELECT 1 FROM public.lotes WHERE medicamento_id=v_med AND upper(btrim(numero_lote))=v_numero) THEN
  RAISE EXCEPTION 'Este lote ya existe para el producto. Consulte Ingresos y correcciones; no registre otro ingreso.'; END IF;
 INSERT INTO public.lotes(medicamento_id,numero_lote,fecha_fabricacion,fecha_vencimiento,laboratorio,proveedor,
  precio_compra,precio_venta,num_boleta,justificacion,temperatura_recepcion,observaciones)
 VALUES(v_med,v_numero,NULLIF(p_datos->>'fecha_fabricacion','')::date,(p_datos->>'fecha_vencimiento')::date,
  NULLIF(btrim(p_datos->>'laboratorio'),''),NULLIF(btrim(p_datos->>'proveedor'),''),
  (p_datos->>'precio_compra')::numeric,(p_datos->>'precio_venta')::numeric,NULLIF(btrim(p_datos->>'num_boleta'),''),
  p_datos->>'justificacion',(p_datos->>'temperatura_recepcion')::numeric,NULLIF(btrim(p_datos->>'observaciones'),'')) RETURNING * INTO v_lote;
 INSERT INTO public.inventario_stock(lote_id,area_codigo,cantidad) VALUES(v_lote.id,'ALMACEN',v_cantidad);
 INSERT INTO public.ingresos_lote(lote_id,cantidad_original,cantidad_registrada,datos_originales)
  VALUES(v_lote.id,v_cantidad,v_cantidad,to_jsonb(v_lote));
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,
  medicamento_id,lote_id,area_destino,cantidad,descripcion,estado_nuevo,detalles_extra)
 VALUES('INGRESO_ALMACEN',v_lote.id,'lotes',v_actor,v_med,v_lote.id,'ALMACEN',v_cantidad,
  'Ingreso completo de lote y stock en Almacén',to_jsonb(v_lote),jsonb_build_object('cantidad',v_cantidad,
  'documento',v_lote.num_boleta,'precio_compra',v_lote.precio_compra,'justificacion',v_lote.justificacion,
  'medicamento_anterior',v_anterior,'medicamento_nuevo',(SELECT to_jsonb(m) FROM public.medicamentos m WHERE id=v_med)));
 INSERT INTO public.operaciones_ingreso_lote(usuario_id,operacion_id,lote_id,accion,datos,resultado)
 VALUES(v_actor,p_operacion_id,v_lote.id,'INGRESO',v_datos,to_jsonb(v_lote));
 RETURN to_jsonb(v_lote);
END $function$
;
COMMIT;
