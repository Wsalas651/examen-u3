# HU-008/HU-009 — preparación, stock y avisos operativos

Fecha: **30/11/2026**. Rama: **Sprint-08**.

Implementado, migrado y verificado por consola. **El usuario aprobó las pruebas
manuales de la guía el 30/11/2026**, incluida llegada y apertura de la notificación.
Ajustes posteriores implementados: justificación adaptable, botón pastel y resumen
compacto de recepción. Tono **3, Mensaje claro**, conservado en la compilación release;
verificado dentro del APK. Falta comprobar su reproducción física en el celular.
Los filtros pasan consola/interfaz; el fallo observado tras limpiar no se reprodujo.
Consultar el registro de aceptación/observaciones del plan vigente.

## Acuerdo vigente del usuario

Este acuerdo sustituye descontar al recibir y mantener Guardar avance:

1. Farmacia pulsa **Iniciar preparación**. Se guarda ese estado, sin mover stock.
2. Ajusta las cantidades. Preparar menos **o más** que lo solicitado requiere
   observación en ese producto; una nota general no la reemplaza. No superar
   existencias activas y vigentes de Farmacia. Almacén no cubre ese saldo.
3. **Marcar listo para recojo** muestra confirmación, registra cantidades/notas,
   separa las unidades y descuenta Farmacia por FEFO, guardando los lotes/costos.
   No hay Guardar avance ni edición posterior de cantidades de un pedido listo.
4. El personal del área confirma su propia **recepción física**. Registra persona,
   fecha y conformidad, sin otro descuento. Farmacia no confirma por el área.
5. Si el paciente desiste antes del recojo, Farmacia puede cancelar con motivo
   y confirmación expresa de que todos los productos siguen físicamente allí.
   Reincorpora una sola vez las unidades a sus mismos lotes, sin borrar movimientos.
6. Después de recibido queda solo consulta. No se permite anular/reintegrar un
   pedido recibido, tampoco mediante una llamada directa.

Las cantidades ajustadas antes de marcar listo todavía no están registradas:
Volver o Recargar advierten si se van a descartar; Seguir preparando las conserva
en esa pantalla. El estado En preparación sí permanece registrado. No se añadió
guardado automático ni recuperación del borrador tras cerrar la aplicación.

La salida del disponible ocurre en Listo; la recepción confirma el consumo final.
El Kardex reconoce `SALIDA_FARMACIA_PREPARACION` como salida y la reincorporación
como entrada; recibir no genera una segunda salida del inventario. No atribuir
cobro ni uso clínico efectivo a la preparación.

## Avisos conectados

| Evento | Destinatarios activos | Apertura desde la bandeja |
|---|---|---|
| Nueva solicitud de un área | Farmacia | Detalle de esa ficha |
| Ficha lista para recojo | Enfermería/Técnico asignado al área solicitante | Detalle de esa ficha |
| Farmacia solicita abastecimiento | Almacén | Esa solicitud de abastecimiento |
| Almacén deja abastecimiento listo | Farmacia | Esa solicitud de abastecimiento |

Incluye traslado iniciado por Almacén cuando se registra listo. Los textos llevan
área/número, sin nombres ni información clínica del paciente. Leer un aviso no
prepara, recibe ni completa el pedido. Cada apertura vuelve a validar permisos.

- Supabase conserva la bandeja y crea la cola dentro de la misma transacción del
  pedido; un fallo del guardado revierte también sus avisos.
- Un aviso por evento/destinatario; una entrega por dispositivo activo. Distintos
  dispositivos no duplican la tarjeta de la bandeja.
- Dentro de la app, aviso interno por Realtime/FCM con deduplicación de identidad.
  Fuera de la app, se conserva el canal Android con tono breve y vibración leve.
- Edge Function `despachar-avisos` desplegada. Endpoint privado con secreto de
  despacho en **Vault y secretos de Edge**, fuera de Flutter y Git. `verify_jwt`
  desactivado solo para permitir al programador llamar con esa autenticación
  privada; las solicitudes sin el secreto reciben HTTP 403.
- Salida inmediata tras commit mediante pg_net; recuperación cada minuto por
  `sitra-despachar-avisos`. Reintentos con espera y hasta cinco intentos;
  reclamaciones abandonadas caducan; tokens no registrados se inhabilitan.
- Firebase puede aceptar un envío cuya respuesta se pierda. Se conserva la
  identidad/tag al reintentar; no se promete entrega exactamente una vez por FCM.
  La bandeja y los movimientos sí evitan duplicar el mismo evento/operación.
- Si no hay dispositivo registrado o se rechazaron permisos, el aviso permanece
  consultable en la bandeja. No se solicita permiso desde una cuenta distinta.
- Al tocar el push se conserva la ruta de la bandeja durante el login. Un usuario
  diferente no obtiene el aviso del destinatario anterior. **Abrir pedido** conduce
  al detalle clínico o a la solicitud de abastecimiento correspondiente.

## Comprobaciones ejecutadas

| Prueba | Resultado |
|---|---|
| Estados y stock | Iniciar sin descuento; listo con salida FEFO 5+2; recibir conservando el saldo. Cabecera/historial coinciden. |
| Cantidades | Negativa, todo cero, exceso de stock, parcial y exceso sin motivo rechazados. Nota global no sustituye observación. Exceso solicitado 5/preparado 7 aceptado con motivo; parcial 3/2 y producto a cero con motivo aceptados. |
| Lotes/costos | Excluye lote vencido e inactivo aunque tengan 99 unidades. FEFO de los dos lotes válidos; costo promedio 2,57 del caso; movimiento reconocido como salida en Kardex. |
| Atomicidad | Fallo después de intentar asignar stock revierte cantidades, lotes, auditoría y stock de toda la operación. |
| Idempotencia | Repetir listo/recibir/cancelar no repite sus efectos. Reintentar un inicio antiguo devuelve el estado actual. Cambiar el contenido de un identificador ya usado se rechaza. |
| Concurrencia real | Dos operadores/sesiones pidieron preparar 4+4 con stock 5. Uno quedó listo, otro fue rechazado; saldo 1 y lotes asignados 4. Escenario retirado por sus UUID; no tocó existencias reales. |
| Cancelación | Sin confirmación física rechazada. Con motivo/confirmación devuelve al lote correcto una sola vez, con actor/motivo/unidades auditados. Después de recibir, anulación bloqueada. |
| Permisos | Farmacia no recibe por el área; área ajena no confirma. Jefatura conserva solo consulta. |
| Avisos | Los cuatro circuitos y sus destinatarios correctos; inactivos/área ajena excluidos; bandeja propia por RLS. Cola/tokens inaccesibles a clientes autenticados. |
| Cola | Dos dispositivos, sin doble reclamación, rechazo de reclamación equivocada/repetida, reintento de error, token inválido desactivado y trabajo agotado cerrado. |
| Firebase desplegado | HTTP 403 sin secreto; OAuth y FCM `validate_only` aprobados con un dispositivo registrado, **sin enviar una alerta de prueba**. |
| Flutter | Seis pruebas dirigidas de HU-008/009/010/011 aprobadas; además, doce regresiones de HU-006/007 aprobadas. Incluyen confirmaciones, observación por diferencia, cantidad mayor, recepción y aviso de cambios sin registrar. |

Los escenarios SQL se ejecutaron antes de aplicar las migraciones con rollback y
después contra las funciones instaladas. Los datos de prueba se revirtieron;
conteos de perfiles, fichas, ítems, lotes, productos, auditoría, avisos, entregas de
push y operaciones, stock y secuencia de fichas comparados antes/después sin cambios.
La prueba de dos sesiones necesitó datos de prueba con commit y se realizó **antes
de habilitar los avisos**, con limpieza posterior. El script ahora bloquea repetirla
contra esta base con avisos activos: usar una base aislada para esa repetición.

No se enviaron pedidos ficticios por push al personal real para probar llegada.
El usuario aprobó el flujo en emulador/celular y la llegada/apertura del aviso.
La reproducción física del tono actualizado y los escenarios Android no confirmados
por separado (por ejemplo, apertura tras login) no se presumen comprobados.

## Archivos y despliegue

- [Migración del flujo](../supabase/migracion_hu008_hu011_preparacion_stock_2026_11_30.sql).
- [Migración de avisos](../supabase/migracion_avisos_operativos_2026_11_30.sql).
- Edge Function: `supabase/functions/despachar-avisos/index.ts`.
- Ambas migraciones consolidadas al final de `docs/supabase/setup_sitra_luz.sql`.
  Se aplicaron solo las incrementales en la base remota, no el setup completo.
- No se recalcularon salidas de fichas históricas. No había fichas listas antiguas
  sin lotes descontados al comprobar la instalación. El código permite a Farmacia
  revisar/confirmar una ficha antigua en esa situación, y bloquea su recepción
  hasta entonces, sin inventar movimientos históricos.
- Para desplegar en otra base, configurar la misma credencial privada de despacho
  en Vault (`sitra_avisos_despacho`) y Edge (`SITRA_DISPATCH_SECRET`), además de las
  credenciales Firebase existentes. Ninguna pertenece al repositorio.

Pruebas externas en `C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/`:
`hu008_stock_pruebas_instalada.sql`, `avisos_pruebas_instalada.sql`, sus archivos
`*_resultado.json`, `hu008_concurrencia.py` y `hu008_011_interfaz_test.dart`.
`hu006_007_consulta_test.dart` contiene las regresiones de lectura.

## Guía manual ejecutada por el usuario (observaciones registradas arriba)

1. **Área → Farmacia:** enviar un pedido autorizado; Farmacia comprueba el aviso
   y que Abrir pedido conduce a la ficha correcta.
2. **Farmacia:** iniciar preparación; comprobar que el stock no cambia. Preparar
   menos o más, comprobar motivo obligatorio y revisar la confirmación de Listo.
   Después, comprobar el descuento, los lotes y el bloqueo de edición.
3. **Área:** recibir el pedido listo; comprobar identidad, cierre y que el stock
   no vuelva a descontarse. Jefatura debe poder consultar el mismo historial.
4. **Farmacia, otro pedido listo:** cancelar por desistimiento antes del recojo,
   marcar confirmación física y motivo; comprobar retorno exacto y auditoría.
5. **Farmacia ↔ Almacén:** solicitar abastecimiento y dejarlo listo; comprobar
   ambos avisos y apertura de la solicitud correspondiente.

Para comprobar la alerta Android, mantener al destinatario conectado y la app
en segundo plano mientras otro dispositivo origina el evento. Puede usarse celular
y emulador; no hacen falta dos emuladores. Cambiar cuentas en un único dispositivo
sirve para revisar flujo/bandeja, pero no acredita la llegada del push a una sesión
que ya se cerró. Con la app visible debe aparecer aviso interno, sin sonido extra
del sistema. Con sesión cerrada, comprobar login → bandeja → Abrir pedido.

## Revisión complementaria terminada — 30/11/2026

- Ocho pruebas de interfaz de preparación/recepción/cancelación y ajustes aprobadas;
  una adicional de filtros aprobada. Análisis Flutter sin observaciones.
- SQL con rollback: receptor inactivo rechazado, recepción repetida sin duplicar
  salida/historial, valores históricos de ítem y lotes conservados tras cambiar
  costo/precio actuales; cancelación propia, rechazo, bloqueo tras iniciar y
  consulta de Jefatura comprobados. Sin cambios persistentes en datos existentes.
- RPC actual de listado: tres ciclos Neonatología/limpiar aprobados. Interfaz:
  cinco selectores automáticos y tres ciclos aprobados. No se reprodujo el defecto
  informado; no afirmar que se corrigió por haber aprobado esos escenarios.
- Tono 3 elegido por el usuario, recurso protegido y APK release compilado:
  comparación binaria confirma que incluye exactamente ese WAV. Reinstalar como
  actualización para probar audio; no hace falta borrar datos ni desinstalar.

Archivos externos de evidencia: `hu010_revision_complementaria.sql`,
`hu010_revision_complementaria_resultado.json`, `ajustes_recepcion_tono_resultado.txt`,
`inspeccionar_tono_apk.py`, en la carpeta de pruebas indicada arriba.

Pendientes: escucha física del nuevo tono y distinción visible Rechazar/Cancelar
(la auditoría sí los diferencia). La aprobación manual no completa el Kardex ni
el dashboard de Sprint 8.
