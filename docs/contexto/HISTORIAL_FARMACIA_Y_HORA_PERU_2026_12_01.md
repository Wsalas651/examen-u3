# Historial personal de Farmacia y hora de Perú

Implementado el **01/12/2026**, rama `Sprint-08`.

## Ampliación posterior: Jefatura y origen del registro

Jefatura tiene Historial de Almacén con solicitudes de Farmacia y envíos de
Almacén de todos los usuarios y estados, solo consulta. Incluye filtros, nombres
de solicitante/iniciador y responsable de Almacén. No permite tomar, rechazar,
despachar, recibir ni crear envíos; las diferencias se abren también en consulta.
Las fichas globales de Supervisar pedidos permanecen juntas, con etiquetas de
origen y responsables, independientes del historial personal de Farmacia.

`migracion_origen_registro_fichas_2026_12_01.sql` añade origen_registro y lo fija
desde el rol del registrador al crear. No puede modificarse después, ni cambiará
por actualizar el perfil. Expone el dato en las tres consultas ya existentes,
conservando sus validaciones, permisos y configuración de calendario. Los registros
anteriores permanecen sin origen confirmado: no se reconstruye desde el rol actual.

Prueba SQL con rollback: Jefatura lee fichas de distintos creadores, solicitudes
y envíos con nombres, sin poder operar; origen capturado e inmutable y antiguo
historial personal conservado. Ocho pruebas de interfaz/modelo aprobadas, incluyendo
detalle sin acciones, colores del origen y etiquetas. Evidencia externa en work:
`jefatura_global_preflight_resultado.json` y `jefatura_historial_global_resultado.txt`.

## Alcance acordado

- Almacén conserva su módulo operativo de abastecimiento: consulta, filtros,
  creación de envíos y atención. No se convirtió en un historial de solo lectura.
- Farmacia dispone de **Mi historial de fichas**, con dos pestañas:
  **Registradas por mí** y **Atendidas por mí**. Verde de Farmacia, franjas,
  tarjetas, filtros y paginación reutilizados del listado existente.
- Registradas filtra por el usuario que creó la ficha. Atendidas incluye su
  participación en preparación, listo o anulación, aunque otra persona haya
  continuado el trabajo. Una ficha puede pertenecer a ambas pestañas.
- No es el historial de todos los trabajadores de Farmacia ni un historial de
  solicitudes de abastecimiento a Almacén; estas últimas conservan su módulo.
- Enfermería conserva **Consultar y recibir pedidos**, limitado a sus áreas.
  No se añadió un botón duplicado.

## Consulta y permisos

`consultar_historial_farmacia_hu006` obtiene al actor desde `auth.uid()`, sin aceptar
un identificador arbitrario de usuario. Solo perfiles activos de Farmacia y
Administración acceden a su propio historial. Contadores, búsqueda, fechas y
paginación se calculan en servidor sobre ese alcance. Los filtros de fecha
corresponden a creación de la ficha, como en el listado de pedidos existente.

El detalle desde el historial conserva el color del área solicitante y su
trazabilidad, pero no presenta controles para registrar, preparar, recibir ni
cancelar. Las vistas operativas mantienen sus acciones y permisos originales.
Cada pestaña conserva sus filtros al cambiar a la otra.

## Fechas y calendario

La inspección remota confirmó `timestamptz` en fechas de fichas, abastecimiento
y auditoría, y servidor en UTC. Se mantiene ese almacenamiento sin desplazar
datos históricos. Es la configuración [recomendada por Supabase](https://supabase.com/docs/guides/database/postgres/configuration#managing-timezones).

`FechaPeru` centraliza la presentación de instantes y los rangos por día de Perú,
independientemente de la zona configurada en el teléfono. Ejemplo: 01/12/2026
04:59 UTC se presenta como 30/11/2026 23:59 en Perú. Se aplica a pedidos,
abastecimiento, confirmación de kits, avisos, auditoría de ingresos/diferencias
y fechas administrativas. Los vencimientos y los días elegidos en calendarios
son fechas civiles: no se les resta cinco horas.

Las diez funciones de negocio que usan `CURRENT_DATE` ahora ejecutan con
`TimeZone=America/Lima`, conservando cuerpos, permisos y `search_path`. Esto evita
que el día de stock/vencimiento cambie a las 19:00 de Perú por el calendario UTC.
El servidor sigue en UTC y las funciones restauran la configuración del llamador
al terminar. No se recalcularon movimientos ni se editaron lotes.

## Migraciones aplicadas

1. `docs/supabase/migracion_historial_personal_farmacia_2026_12_01.sql`:
   consulta personal nueva y permisos, sin cambiar la RPC operativa anterior.
2. `docs/supabase/migracion_calendario_peru_2026_12_01.sql`:
   calendario peruano en las funciones de negocio con fechas civiles.

Ambas se aplicaron incrementalmente en Supabase y se consolidaron al final de
`docs/supabase/setup_sitra_luz.sql`; no se ejecutó el setup completo remotamente.

## Verificación

- SQL remoto con datos temporales revertidos: dos usuarios de Farmacia ven
  historiales distintos; 35 registros en páginas de 20/15, sin repetidos;
  siete participaciones reconocidas por responsable, auditoría u operaciones,
  sin duplicar pedidos. Roles ajenos/inactivos y modo inválido rechazados.
- Límite de medianoche Perú: 04:59:59 UTC queda en el día anterior;
  05:00:00 UTC inicia el siguiente. Totales y filtros correctos.
- Verificada configuración peruana en diez funciones y servidor todavía UTC.
- Regresión SQL de preparación, FEFO, recepción, costos históricos, cancelación
  y filtros aprobada después del ajuste de calendario. Sin cambios persistentes
  en datos, existencias ni avisos de los escenarios revertidos.
- Siete pruebas dirigidas Flutter/modelo aprobadas: offsets equivalentes, rangos,
  endpoint personal, pestañas, detalle solo lectura y filtros de abastecimiento.
- Aceptación visual del usuario pendiente.

Las pruebas y resultados permanecen fuera del proyecto en
`C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/`:
`historial_fecha_peru_resultado.txt`, `historial_farmacia_preflight_resultado.json`
y `calendario_peru_regresion_stock_resultado.json`.
