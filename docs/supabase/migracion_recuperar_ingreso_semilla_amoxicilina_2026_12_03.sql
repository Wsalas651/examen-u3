BEGIN;
DO $$
DECLARE l public.lotes; saldo bigint; transit bigint; retirado bigint;
BEGIN
 LOCK TABLE public.inventario_stock IN EXCLUSIVE MODE;
 SELECT lo.* INTO l FROM public.lotes lo JOIN public.medicamentos m ON m.id=lo.medicamento_id
 WHERE lo.numero_lote='L2026-A15' AND m.gtin='7750215001234' FOR UPDATE OF lo;
 IF NOT FOUND THEN RAISE EXCEPTION 'No coincide el lote de la fuente inicial.'; END IF;
 IF EXISTS(SELECT 1 FROM public.ingresos_lote WHERE lote_id=l.id) THEN RETURN; END IF;
 SELECT coalesce(sum(cantidad),0) INTO saldo FROM public.inventario_stock WHERE lote_id=l.id;
 SELECT coalesce(en_transito,0) INTO transit FROM public.kardex_saldos_lote WHERE id=l.id;
 SELECT coalesce(sum(CASE WHEN tipo_evento IN ('SALIDA_FARMACIA_PREPARACION','CONSUMO_FICHA_AREA','DISPENSACION_AREA') THEN cantidad
 WHEN tipo_evento='REINGRESO_ANULACION_FICHA' THEN -cantidad ELSE 0 END),0) INTO retirado
 FROM public.auditoria_trazabilidad WHERE lote_id=l.id;
 IF saldo+transit+retirado<>160 THEN RAISE EXCEPTION 'Los saldos no concilian con las 160 unidades de la fuente inicial.'; END IF;
 INSERT INTO public.ingresos_lote(lote_id,cantidad_original,cantidad_registrada,datos_originales)
 VALUES(l.id,160,160,jsonb_build_object('recuperacion_historica',true,'fuente','setup_sitra_luz.sql: semillas L2026-A15, ALMACEN 120 / FARMACIA 40','cantidad_de_fuente',160,'numero_lote',l.numero_lote,'saldo_al_recuperar',saldo,'transito_al_recuperar',transit,'retirado_neto',retirado));
 INSERT INTO public.auditoria_trazabilidad(tipo_evento,lote_id,medicamento_id,entidad_referencia_id,tabla_referencia,descripcion,detalles_extra)
 VALUES('CANTIDAD_INGRESO_RECUPERADA',l.id,l.medicamento_id,l.id,'ingresos_lote',
 'Cantidad inicial recuperada desde la semilla original y conciliada con saldos y movimientos; sin modificar existencias.',
 jsonb_build_object('cantidad_original',160,'fuente','setup_sitra_luz.sql: ALMACEN 120 / FARMACIA 40','sin_cambio_stock',true,'metodo','migracion_documentada'));
END $$;
NOTIFY pgrst,'reload schema';
COMMIT;
