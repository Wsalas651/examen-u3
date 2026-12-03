-- Métricas de SITRA-Luz: no son el saldo/cuota global del proyecto de Google.
BEGIN;
CREATE TABLE IF NOT EXISTS public.uso_claves_ia (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 clave_id uuid NOT NULL,
 usuario_id uuid NOT NULL,
 fecha timestamptz NOT NULL DEFAULT clock_timestamp(),
 accion text NOT NULL CHECK (accion IN ('modelos','generar','comprobar')),
 modelo text,
 estado_http integer NOT NULL CHECK (estado_http BETWEEN 100 AND 599),
 tokens_entrada bigint CHECK (tokens_entrada >= 0),
 tokens_salida bigint CHECK (tokens_salida >= 0),
 tokens_total bigint CHECK (tokens_total >= 0),
 duracion_ms integer NOT NULL CHECK (duracion_ms >= 0),
 reintentar_segundos integer CHECK (reintentar_segundos BETWEEN 0 AND 86400)
);
COMMENT ON TABLE public.uso_claves_ia IS
 'Métricas sin claves, fotografías ni prompts. Referencias históricas conservadas al eliminar la llave.';
CREATE INDEX IF NOT EXISTS uso_claves_ia_clave_fecha ON public.uso_claves_ia(clave_id,fecha DESC);
ALTER TABLE public.uso_claves_ia ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.uso_claves_ia FROM anon,authenticated;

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
END;
$fn$;
REVOKE ALL ON FUNCTION public.registrar_uso_clave_ia(uuid,uuid,text,text,integer,bigint,bigint,bigint,integer,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.registrar_uso_clave_ia(uuid,uuid,text,text,integer,bigint,bigint,bigint,integer,integer) TO service_role;

CREATE OR REPLACE FUNCTION public.credencial_ia_por_id_servidor(p_id uuid)
RETURNS TABLE(id uuid,clave text) LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
 IF auth.role() IS DISTINCT FROM 'service_role' THEN
  RAISE EXCEPTION 'Acceso reservado al servidor.' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT c.id,s.decrypted_secret FROM public.claves_ia c
  JOIN vault.decrypted_secrets s ON s.id=c.id WHERE c.id=p_id;
END;
$fn$;
REVOKE ALL ON FUNCTION public.credencial_ia_por_id_servidor(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.credencial_ia_por_id_servidor(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.resumen_uso_clave_ia(p_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $fn$
DECLARE v_clave public.claves_ia%ROWTYPE;v_dias jsonb;v_totales jsonb;v_ultima jsonb;v_ocr jsonb;
BEGIN
 PERFORM public.exigir_admin_claves_ia();
 SELECT * INTO v_clave FROM public.claves_ia WHERE id=p_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'La llave ya no está disponible.' USING ERRCODE='22023'; END IF;
 SELECT jsonb_build_object('solicitudes',count(*),
  'correctas',count(*) FILTER(WHERE estado_http BETWEEN 200 AND 299),
  'errores',count(*) FILTER(WHERE estado_http NOT BETWEEN 200 AND 299),
  'tokens',COALESCE(sum(tokens_total),0),
  'con_tokens',count(*) FILTER(WHERE tokens_total IS NOT NULL),
  'reconocimientos',count(*) FILTER(WHERE accion='generar')) INTO v_totales
 FROM public.uso_claves_ia WHERE clave_id=p_id AND fecha>=(((now() AT TIME ZONE 'America/Lima')::date-6)::timestamp AT TIME ZONE 'America/Lima');
 SELECT COALESCE(jsonb_agg(to_jsonb(d) ORDER BY d.fecha),'[]') INTO v_dias FROM (
  SELECT dia::date AS fecha,count(u.id) AS solicitudes,
   count(u.id) FILTER(WHERE u.estado_http NOT BETWEEN 200 AND 299) AS errores,
   COALESCE(sum(u.tokens_total),0) AS tokens
  FROM generate_series((now() AT TIME ZONE 'America/Lima')::date-6,
    (now() AT TIME ZONE 'America/Lima')::date,interval '1 day') dia
  LEFT JOIN public.uso_claves_ia u ON u.clave_id=p_id
   AND (u.fecha AT TIME ZONE 'America/Lima')::date=dia::date
  GROUP BY dia
 ) d;
 SELECT jsonb_build_object('fecha',fecha,'accion',accion,'modelo',modelo,'estado_http',estado_http,
   'reintentar_segundos',reintentar_segundos) INTO v_ultima
 FROM public.uso_claves_ia WHERE clave_id=p_id AND fecha>=v_clave.actualizado_en ORDER BY fecha DESC,id DESC LIMIT 1;
 SELECT jsonb_build_object('fecha',fecha,'estado_http',estado_http,'modelo',modelo) INTO v_ocr
 FROM public.uso_claves_ia WHERE clave_id=p_id AND fecha>=v_clave.actualizado_en AND accion='generar' ORDER BY fecha DESC,id DESC LIMIT 1;
 RETURN jsonb_build_object('clave',to_jsonb(v_clave),'totales',v_totales,'dias',v_dias,
  'ultima',v_ultima,'ultimo_ocr',v_ocr,'desde',((now() AT TIME ZONE 'America/Lima')::date-6),
  'cuota_restante',null,'alcance','SITRA-Luz');
END;
$fn$;
REVOKE ALL ON FUNCTION public.resumen_uso_clave_ia(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.resumen_uso_clave_ia(uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
