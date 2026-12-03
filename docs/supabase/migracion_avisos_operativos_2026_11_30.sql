-- Bandeja transaccional + cola duradera. FCM se envía tras commit, nunca desde Flutter.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
ALTER TABLE public.notificaciones ALTER COLUMN instalacion_id DROP NOT NULL;
ALTER TABLE public.notificaciones DROP CONSTRAINT notificaciones_tipo_check;
ALTER TABLE public.notificaciones ADD CONSTRAINT notificaciones_tipo_check CHECK(tipo IN
 ('PRUEBA','PEDIDO_AREA','PEDIDO_LISTO','ABASTECIMIENTO_SOLICITADO','ABASTECIMIENTO_LISTO'));
ALTER TABLE public.notificaciones ADD COLUMN destino_tipo text CHECK(destino_tipo IN('FICHA','ABASTECIMIENTO')),
 ADD COLUMN destino_id uuid, ADD COLUMN area_codigo text;
CREATE TABLE public.notificaciones_envios(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), notificacion_id uuid NOT NULL REFERENCES public.notificaciones(id) ON DELETE CASCADE,
 instalacion_id uuid NOT NULL REFERENCES public.dispositivos_push(instalacion_id) ON DELETE CASCADE,
 estado text NOT NULL DEFAULT 'pendiente' CHECK(estado IN('pendiente','enviando','enviado','error')),
 intentos integer NOT NULL DEFAULT 0, proximo_intento timestamptz NOT NULL DEFAULT now(),
 reclamado_en timestamptz, reclamacion uuid, enviado_en timestamptz,
 UNIQUE(notificacion_id,instalacion_id)
);
CREATE INDEX avisos_cola_pendientes ON public.notificaciones_envios(proximo_intento) WHERE estado<>'enviado';
ALTER TABLE public.notificaciones_envios ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.notificaciones_envios FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.notificaciones_envios TO service_role;

CREATE FUNCTION public.destinatario_aviso_operativo(p_usuario uuid,p_tipo text,p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=p_usuario AND p.activo AND (
  (p_tipo IN('PEDIDO_AREA','ABASTECIMIENTO_LISTO') AND p.rol='FARMACIA') OR
  (p_tipo='ABASTECIMIENTO_SOLICITADO' AND p.rol='ALMACEN') OR
  (p_tipo='PEDIDO_LISTO' AND p.rol='ENFERMERIA' AND (
   EXISTS(SELECT 1 FROM unnest(coalesce(p.areas_asignadas,'{}'::text[])) a(codigo) WHERE lower(a.codigo)=lower(p_area)) OR
   EXISTS(SELECT 1 FROM public.profile_areas pa JOIN public.areas a ON a.id=pa.area_id WHERE pa.profile_id=p.id AND lower(a.codigo)=lower(p_area))))));
$fn$;
REVOKE ALL ON FUNCTION public.destinatario_aviso_operativo(uuid,text,text) FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.solicitar_envio_avisos() RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE v_secreto text;
BEGIN
 WITH agotados AS (
  UPDATE public.notificaciones_envios SET estado='error',reclamacion=NULL
   WHERE estado='enviando' AND intentos>=5 AND reclamado_en<now()-interval '5 minutes' RETURNING notificacion_id
 ) UPDATE public.notificaciones SET envio_estado='error' WHERE id IN(SELECT notificacion_id FROM agotados);
 IF NOT EXISTS(SELECT 1 FROM public.notificaciones_envios WHERE intentos<5 AND (
  estado IN('pendiente','error') AND proximo_intento<=now()
  OR estado='enviando' AND reclamado_en<now()-interval '5 minutes')) THEN RETURN; END IF;
 SELECT decrypted_secret INTO v_secreto FROM vault.decrypted_secrets WHERE name='sitra_avisos_despacho' LIMIT 1;
 IF v_secreto IS NULL THEN RETURN; END IF;
 PERFORM net.http_post(url:='https://nedeqnvpkalrchswrapr.supabase.co/functions/v1/despachar-avisos',
  headers:=jsonb_build_object('Content-Type','application/json','x-sitra-dispatch',v_secreto),body:='{}'::jsonb,timeout_milliseconds:=5000);
END;$fn$;
REVOKE ALL ON FUNCTION public.solicitar_envio_avisos() FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.crear_aviso_operativo(p_tipo text,p_entidad uuid,p_area text,p_titulo text,p_mensaje text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE u record; v_id uuid; v_evento uuid:=md5(p_tipo||':'||p_entidad::text)::uuid;
BEGIN
 FOR u IN SELECT p.id FROM public.profiles p WHERE public.destinatario_aviso_operativo(p.id,p_tipo,p_area) LOOP
  v_id:=NULL;
  INSERT INTO public.notificaciones(usuario_id,solicitud_id,tipo,titulo,mensaje,origen,destino_tipo,destino_id,area_codigo)
   VALUES(u.id,v_evento,p_tipo,p_titulo,p_mensaje,'SITRA-Luz · Pedidos',
     CASE WHEN p_tipo IN('PEDIDO_AREA','PEDIDO_LISTO') THEN 'FICHA' ELSE 'ABASTECIMIENTO' END,p_entidad,p_area)
   ON CONFLICT(usuario_id,solicitud_id) DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NOT NULL THEN
   INSERT INTO public.notificaciones_envios(notificacion_id,instalacion_id)
    SELECT v_id,d.instalacion_id FROM public.dispositivos_push d WHERE d.usuario_id=u.id AND d.activo ON CONFLICT DO NOTHING;
  END IF;
 END LOOP;
 PERFORM public.solicitar_envio_avisos();
END;$fn$;
REVOKE ALL ON FUNCTION public.crear_aviso_operativo(text,uuid,text,text,text) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.avisar_cambio_ficha() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE v_area text;
BEGIN
 SELECT nombre INTO v_area FROM public.areas WHERE codigo=NEW.area_origen;
 IF TG_OP='INSERT' AND NEW.estado='SOLICITADO' THEN
  PERFORM public.crear_aviso_operativo('PEDIDO_AREA',NEW.id,NEW.area_origen,'Nuevo pedido de '||coalesce(v_area,NEW.area_origen),
   'Pedido '||NEW.numero_ficha||'. Revisa los productos solicitados.');
 ELSIF TG_OP='UPDATE' AND NEW.estado='LISTO_PARA_RECOJO' AND OLD.estado IS DISTINCT FROM NEW.estado THEN
  PERFORM public.crear_aviso_operativo('PEDIDO_LISTO',NEW.id,NEW.area_origen,'Pedido listo para recojo',
   'Farmacia preparó el pedido '||NEW.numero_ficha||' de '||coalesce(v_area,NEW.area_origen)||'. Confirma la recepción después de recogerlo.');
 END IF;
 RETURN NEW;
END;$fn$;
REVOKE ALL ON FUNCTION public.avisar_cambio_ficha() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER avisos_ficha AFTER INSERT OR UPDATE OF estado ON public.dispensaciones FOR EACH ROW EXECUTE FUNCTION public.avisar_cambio_ficha();

CREATE FUNCTION public.avisar_cambio_abastecimiento() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
 IF TG_OP='INSERT' AND NEW.estado='PENDIENTE' AND NEW.iniciativa='SOLICITUD_FARMACIA' THEN
  PERFORM public.crear_aviso_operativo('ABASTECIMIENTO_SOLICITADO',NEW.id,'FARMACIA','Farmacia solicita abastecimiento',
   'Solicitud '||coalesce(NEW.codigo,NEW.id::text)||'. Revisa los productos y prepara el abastecimiento.');
 ELSIF NEW.estado='LISTO' AND (TG_OP='INSERT' OR OLD.estado IS DISTINCT FROM NEW.estado) THEN
  PERFORM public.crear_aviso_operativo('ABASTECIMIENTO_LISTO',NEW.id,'FARMACIA','Abastecimiento listo desde Almacén',
   'Solicitud '||coalesce(NEW.codigo,NEW.id::text)||'. Revisa el despacho y confirma las cantidades cuando lo recibas.');
 END IF;
 RETURN NEW;
END;$fn$;
REVOKE ALL ON FUNCTION public.avisar_cambio_abastecimiento() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER avisos_abastecimiento AFTER INSERT OR UPDATE OF estado ON public.pedidos_abastecimiento FOR EACH ROW EXECUTE FUNCTION public.avisar_cambio_abastecimiento();

CREATE FUNCTION public.reclamar_envios_avisos(p_limite integer DEFAULT 20) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE v_resultado jsonb;
BEGIN
 WITH candidatos AS (
  SELECT e.id FROM public.notificaciones_envios e JOIN public.notificaciones n ON n.id=e.notificacion_id
   JOIN public.dispositivos_push d ON d.instalacion_id=e.instalacion_id AND d.usuario_id=n.usuario_id AND d.activo
   WHERE public.destinatario_aviso_operativo(n.usuario_id,n.tipo,n.area_codigo) AND e.intentos<5 AND (
    e.estado IN('pendiente','error') AND e.proximo_intento<=now() OR e.estado='enviando' AND e.reclamado_en<now()-interval '5 minutes')
   ORDER BY e.proximo_intento,e.id LIMIT least(greatest(p_limite,1),50) FOR UPDATE OF e SKIP LOCKED
 ), reclamados AS (
  UPDATE public.notificaciones_envios e SET estado='enviando',intentos=intentos+1,reclamado_en=now(),reclamacion=gen_random_uuid()
   FROM candidatos c WHERE e.id=c.id RETURNING e.*
 ) SELECT coalesce(jsonb_agg(jsonb_build_object('id',e.id,'reclamacion',e.reclamacion,'notificacion_id',n.id,
   'instalacion_id',d.instalacion_id,'usuario_id',n.usuario_id,'token',d.token,'titulo',n.titulo,'mensaje',n.mensaje,'tipo',n.tipo)),'[]')
   INTO v_resultado FROM reclamados e JOIN public.notificaciones n ON n.id=e.notificacion_id JOIN public.dispositivos_push d ON d.instalacion_id=e.instalacion_id;
 RETURN v_resultado;
END;$fn$;
REVOKE ALL ON FUNCTION public.reclamar_envios_avisos(integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.reclamar_envios_avisos(integer) TO service_role;

CREATE FUNCTION public.finalizar_envio_aviso(p_id uuid,p_reclamacion uuid,p_exito boolean,p_token_invalido boolean DEFAULT false,p_token text DEFAULT NULL) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE e public.notificaciones_envios%ROWTYPE; n public.notificaciones%ROWTYPE;
BEGIN
 SELECT * INTO e FROM public.notificaciones_envios WHERE id=p_id AND reclamacion=p_reclamacion AND estado='enviando' FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 SELECT * INTO STRICT n FROM public.notificaciones WHERE id=e.notificacion_id;
 IF p_token_invalido THEN
  UPDATE public.dispositivos_push SET activo=false WHERE instalacion_id=e.instalacion_id AND usuario_id=n.usuario_id AND token=p_token;
 END IF;
 UPDATE public.notificaciones_envios SET estado=CASE WHEN p_exito THEN 'enviado' ELSE 'error' END,
  reclamacion=NULL,enviado_en=CASE WHEN p_exito THEN now() ELSE NULL END,
  intentos=CASE WHEN p_token_invalido THEN 5 ELSE intentos END,
  proximo_intento=now()+least(e.intentos*e.intentos,30)*interval '1 minute' WHERE id=p_id;
 UPDATE public.notificaciones SET envio_estado=CASE
  WHEN NOT EXISTS(SELECT 1 FROM public.notificaciones_envios WHERE notificacion_id=n.id AND estado<>'enviado') THEN 'enviado'
  WHEN EXISTS(SELECT 1 FROM public.notificaciones_envios WHERE notificacion_id=n.id AND estado='error') THEN 'error' ELSE 'enviando' END,intento_en=now() WHERE id=n.id;
 RETURN true;
END;$fn$;
REVOKE ALL ON FUNCTION public.finalizar_envio_aviso(uuid,uuid,boolean,boolean,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.finalizar_envio_aviso(uuid,uuid,boolean,boolean,text) TO service_role;
SELECT cron.schedule('sitra-despachar-avisos','* * * * *','select public.solicitar_envio_avisos()');
DO $publication$
BEGIN
 IF EXISTS(SELECT 1 FROM pg_publication WHERE pubname='supabase_realtime')
  AND NOT EXISTS(SELECT 1 FROM pg_publication_tables WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='notificaciones') THEN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.notificaciones;
 END IF;
END;$publication$;
NOTIFY pgrst,'reload schema';
COMMIT;
