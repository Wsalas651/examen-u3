-- Preferencia visual de la cuenta; no es un movimiento clínico ni de inventario.
BEGIN;
CREATE TABLE IF NOT EXISTS public.preferencias_periodo_pedidos (
 usuario_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
 fecha_inicio date,
 fecha_fin date,
 actualizado_en timestamptz NOT NULL DEFAULT now(),
 CHECK (fecha_inicio IS NULL OR fecha_fin IS NULL OR fecha_inicio<=fecha_fin),
 CHECK (fecha_inicio IS NOT NULL OR fecha_fin IS NOT NULL)
);
ALTER TABLE public.preferencias_periodo_pedidos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.preferencias_periodo_pedidos FROM PUBLIC,anon,authenticated;
CREATE OR REPLACE FUNCTION public.obtener_periodo_pedidos_usuario()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE resultado jsonb;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','ENFERMERIA','JEFATURA_FARMACIA') THEN
  RAISE EXCEPTION 'Sin permiso para consultar preferencias.' USING ERRCODE='42501'; END IF;
 SELECT jsonb_build_object('inicio',fecha_inicio,'fin',fecha_fin) INTO resultado
 FROM public.preferencias_periodo_pedidos WHERE usuario_id=auth.uid();
 RETURN resultado;
END;$$;
CREATE OR REPLACE FUNCTION public.guardar_periodo_pedidos_usuario(p_inicio date,p_fin date,p_usuario_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE inicio date:=p_inicio; fin date:=p_fin;
BEGIN
 IF auth.uid() IS NULL OR COALESCE(public.sitra_rol_actual(),'') NOT IN ('ADMINISTRADOR','FARMACIA','ALMACEN','ENFERMERIA','JEFATURA_FARMACIA') THEN
  RAISE EXCEPTION 'Sin permiso para guardar preferencias.' USING ERRCODE='42501'; END IF;
 IF p_usuario_id IS DISTINCT FROM auth.uid() THEN
  RAISE EXCEPTION 'La sesión cambió. Vuelve a seleccionar el período.' USING ERRCODE='42501'; END IF;
 IF inicio IS NULL AND fin IS NULL THEN
  inicio:=date_trunc('month',now() AT TIME ZONE 'America/Lima')::date;
  fin:=(inicio+interval '1 month'-interval '1 day')::date;
 END IF;
 IF (inicio IS NOT NULL AND (inicio<date '1900-01-01' OR inicio>date '2100-12-31'))
  OR (fin IS NOT NULL AND (fin<date '1900-01-01' OR fin>date '2100-12-31'))
  OR (inicio IS NOT NULL AND fin IS NOT NULL AND inicio>fin) THEN
  RAISE EXCEPTION 'El período de consulta no es válido.' USING ERRCODE='22023'; END IF;
 INSERT INTO public.preferencias_periodo_pedidos(usuario_id,fecha_inicio,fecha_fin)
 VALUES(auth.uid(),inicio,fin) ON CONFLICT(usuario_id) DO UPDATE
 SET fecha_inicio=excluded.fecha_inicio,fecha_fin=excluded.fecha_fin,actualizado_en=clock_timestamp();
END;$$;
REVOKE ALL ON FUNCTION public.obtener_periodo_pedidos_usuario() FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.guardar_periodo_pedidos_usuario(date,date,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.obtener_periodo_pedidos_usuario() TO authenticated;
GRANT EXECUTE ON FUNCTION public.guardar_periodo_pedidos_usuario(date,date,uuid) TO authenticated;
NOTIFY pgrst,'reload schema';
COMMIT;
