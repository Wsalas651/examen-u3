-- Agrupación de consulta, no un estado nuevo ni una modificación del flujo.
BEGIN;
DO $m$
DECLARE firma text; ddl text;
 antiguo text := '(v_estado IS NULL OR v_estado = ''TODOS'' OR d.estado = v_estado)';
 nuevo text := '(v_estado IS NULL OR v_estado = ''TODOS'' OR d.estado = v_estado OR (v_estado = ''EN_ATENCION'' AND d.estado IN (''SOLICITADO'',''EN_PREPARACION'')))';
BEGIN
 FOREACH firma IN ARRAY ARRAY[
  'public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date)',
  'public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date)'] LOOP
  ddl := pg_get_functiondef(firma::regprocedure);
  IF position('''EN_ATENCION''' IN ddl)>0 THEN CONTINUE; END IF;
  IF position(antiguo IN ddl)=0 THEN RAISE EXCEPTION 'Filtro inesperado en %. No se modificó la consulta.',firma; END IF;
  EXECUTE replace(ddl,antiguo,nuevo);
 END LOOP;
END;$m$;
NOTIFY pgrst,'reload schema';
COMMIT;
