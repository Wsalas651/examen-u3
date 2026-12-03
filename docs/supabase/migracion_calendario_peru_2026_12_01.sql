-- Conservar UTC del servidor y timestamptz. Las reglas que usan CURRENT_DATE
-- deben evaluar el día civil peruano, no el cambio de día UTC a las 19:00 de Perú.
-- ALTER FUNCTION conserva cuerpo, permisos y search_path; no modifica datos.
BEGIN;
ALTER FUNCTION public.consultar_fichas_por_fecha_hu006(text,text,text,text,text,text,integer,integer,date,date) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.consultar_historial_farmacia_hu006(text,text,text,text,text,text,text,integer,integer,date,date) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.consultar_stock_ubicaciones(text,integer,integer) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.obtener_detalle_ficha_hu007(uuid) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.procesar_abastecimiento_sin_reporte(uuid,text,text,jsonb,text,text) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.procesar_atencion_ficha_hu008(uuid,uuid,text,jsonb,text,text,uuid,text,boolean) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.registrar_abastecimiento_interno(uuid,text,text,text,text,jsonb,text) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.registrar_ficha_hu003(uuid,uuid,jsonb) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.registrar_ingreso_lote_hu024(uuid,jsonb,jsonb) SET TimeZone TO 'America/Lima';
ALTER FUNCTION public.stock_ficha_productos_hu004(uuid[]) SET TimeZone TO 'America/Lima';
NOTIFY pgrst,'reload schema';
COMMIT;
