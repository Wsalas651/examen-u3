BEGIN;
CREATE OR REPLACE FUNCTION public.resumen_inicio_admin() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE r jsonb;
BEGIN
 PERFORM public.exigir_admin_claves_ia();
 WITH asignados AS (
 SELECT DISTINCT p.id,a.id area_id FROM public.profiles p JOIN public.areas a ON EXISTS(
 SELECT 1 FROM unnest(p.areas_asignadas) token WHERE lower(btrim(token)) IN (lower(a.codigo),lower(a.nombre),a.id::text)) WHERE p.activo
 ), grupos AS (
 SELECT a.id::text codigo,a.nombre,count(x.id) cantidad FROM public.areas a LEFT JOIN asignados x ON x.area_id=a.id
 WHERE a.activo OR x.id IS NOT NULL GROUP BY a.id,a.nombre
 UNION ALL SELECT 'SIN_AREA','Sin área registrada',count(*) FROM public.profiles p WHERE p.activo AND NOT EXISTS(SELECT 1 FROM asignados x WHERE x.id=p.id)
 )
 SELECT jsonb_build_object('activos',(SELECT count(*) FROM public.profiles WHERE activo),
 'inactivos',(SELECT count(*) FROM public.profiles WHERE NOT activo),
 'areas_activas',(SELECT count(*) FROM public.areas WHERE activo),
 'claves',(SELECT count(*) FROM public.claves_ia),
 'usuarios_por_area',coalesce((SELECT jsonb_agg(to_jsonb(g) ORDER BY g.cantidad DESC,g.nombre) FROM grupos g),'[]'),
 'estado_claves',coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'nombre',c.nombre,'activa',c.activa,
 'creado_en',c.creado_en,'actualizado_en',c.actualizado_en,'estado_http',u.estado_http,'fecha_comprobacion',u.fecha) ORDER BY c.activa DESC,c.creado_en DESC)
 FROM public.claves_ia c LEFT JOIN LATERAL(SELECT estado_http,fecha FROM public.uso_claves_ia WHERE clave_id=c.id AND accion='comprobar' ORDER BY fecha DESC,id DESC LIMIT 1) u ON true),'[]')) INTO r;
 RETURN r;
END;$$;
REVOKE ALL ON FUNCTION public.resumen_inicio_admin() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.resumen_inicio_admin() TO authenticated;
CREATE OR REPLACE FUNCTION public.registrar_uso_clave_ia(
 p_clave uuid,p_usuario uuid,p_accion text,p_modelo text,p_estado integer,
 p_entrada bigint,p_salida bigint,p_total bigint,p_duracion integer,p_reintento integer DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role' THEN
  RAISE EXCEPTION 'Registro reservado al servidor.' USING ERRCODE='42501'; END IF;
 INSERT INTO public.uso_claves_ia(clave_id,usuario_id,accion,modelo,estado_http,
  tokens_entrada,tokens_salida,tokens_total,duracion_ms,reintentar_segundos)
 VALUES(p_clave,p_usuario,p_accion,left(p_modelo,100),p_estado,p_entrada,p_salida,p_total,
  GREATEST(p_duracion,0),p_reintento);
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,entidad_referencia_id,tabla_referencia,usuario_id,descripcion,detalles_extra)
 VALUES(CASE p_accion WHEN 'comprobar' THEN 'IA_COMPROBAR_CLAVE' WHEN 'generar' THEN 'IA_RECONOCIMIENTO' ELSE 'IA_LISTAR_MODELOS' END,
 p_clave,'claves_ia',p_usuario,'Solicitud de IA: '||p_accion,
 jsonb_build_object('estado_http',p_estado,'modelo',left(p_modelo,100),'duracion_ms',p_duracion,'tokens_total',p_total));
END;
$fn$;
NOTIFY pgrst,'reload schema';
COMMIT;
