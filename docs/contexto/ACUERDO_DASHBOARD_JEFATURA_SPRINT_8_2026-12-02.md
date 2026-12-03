# Dashboard de Jefatura — diseño aprobado para desarrollar

Fecha: 02/12/2026. Historia: HU-028.
Estado: implementación de HU-028 realizada el 03/12/2026; consultas reales instaladas.
Pendiente de aceptación visual/funcional del usuario; no cerrar la historia todavía.
No marcar HU-028 completa ni usar los valores del mockup como datos de producción.

## Referencia y aspecto

El usuario aprobó la propuesta «Jefatura: actividad mensual, compras y pedidos por
área», posterior a los tres diseños iniciales. Conserva solo el bloque Pedidos del
período del primer diseño e incorpora composición económica/estadística inspirada
en las referencias móviles que adjuntó. No recuperar el primer dashboard entero.

Usar azul de Jefatura (#1A3A6B), tarjetas y paneles blancos, encabezados de sección
en franja azul con iconos y letra blanca, pasteles y tipografía de la aplicación.
Importes en soles, textos completos y composición adaptable a celular. Colores de
áreas coherentes con su identidad en otros módulos, nunca un color aleatorio por mes.

## Secciones aprobadas

1. Período mensual, conectado a la preferencia de la cuenta. El mockup presenta un
   selector para demostrarlo; integrar el calendario compartido existente al desarrollar.
2. Tarjeta destacada Compras registradas en Almacén: suma del valor de ingresos de
   compra del período (cantidad efectivamente ingresada × costo unitario histórico).
3. Tarjetas secundarias Consumo al costo y cantidad de Pedidos de áreas del período.
4. Compras por mes: barras para comparar meses. Al tocar una barra, mostrar mes e
   importe exacto en el cartel/resumen del gráfico; no depender solo de hover.
5. Pedidos de áreas del período: conservar el resumen por estados del mockup
   (Pendientes, En preparación, Listos para recoger, Entregados, Cancelados), con
   cantidades y navegación posterior al origen según permisos de solo lectura.
6. Pedidos por área: dona y resumen que muestra área, cantidad y porcentaje al
   seleccionar un área. Debajo, tabla con encabezado explícito:
   Área | Cantidad | Porcentaje. Nombres largos deben ajustar líneas.
7. Pedidos de Farmacia a Almacén del período: apartado separado, con total y
   desglose por estados del flujo de abastecimiento. Mantener la misma estructura
   visual del bloque de pedidos de áreas, con colores de Jefatura e iconos propios.
   Esta sección se aprobó después del mockup; no crear otro mockup para incorporarla.

## Aclaración de alcance de los pedidos

En el mockup, Pedidos del período representa fichas/pedidos de las áreas a Farmacia.
No representa solicitudes de Farmacia a Almacén. Ante la pregunta del usuario se
aclaró este origen y se renombró Pedidos de áreas del período.
El usuario condicionó el nombre «Pedidos de Farmacia del período» a que fueran
solicitudes hacia Almacén; no aplicar ese nombre a fichas clínicas.
No mezclar ni sumar ambas clases de pedidos. El usuario aprobó posteriormente el
bloque adicional Farmacia → Almacén, que queda definido a continuación.

## Pedidos de Farmacia a Almacén del período

- Mostrar las solicitudes iniciadas por Farmacia (SOLICITUD_FARMACIA), de todos
  sus usuarios, según el alcance de supervisión de Jefatura.
- Total: cantidad de solicitudes del período, no unidades de medicamentos.
- Desglose: Pendientes, En preparación, Por recibir, Completados y Cancelados.
  Reutilizar la clasificación vigente de abastecimiento; Cancelados agrupa
  cancelados/rechazados como en el listado, sin inventar un estado nuevo.
- Por recibir incluye pedidos despachados/listos cuya recepción Farmacia no ha
  confirmado. No llamarlo Entregados ni Completados antes de esa confirmación.
- Total y categorías deben conciliar con la misma cohorte temporal; usar fecha
  de solicitud del pedido y límites del período en America/Lima. No arrastrar
  solicitudes de otro mes como nuevas; conservar la distinción entre estadística
  mensual y arrastre operativo de los listados.
- No incluir en este contador los envíos directos iniciados por Almacén
  (TRASLADO_ALMACEN). Son otro origen y no fueron pedidos por Farmacia.
- No incluir estas solicitudes en la dona Pedidos por área ni sumarlas al total
  de fichas clínicas. Tampoco convertir su traslado en otra compra/consumo.
- Al consultar un estado, navegar al historial de abastecimiento en solo lectura,
  con origen, período y estado correspondientes, respetando permisos de Jefatura.
- Mantener consultas reales, carga/error/vacío y las reglas del resto del dashboard.

## Definición de cifras y controles pendientes de cerrar al implementar

- Compras registradas no equivalen a dinero pagado; no hay evidencia de un módulo
  de pagos/cobranza. No titularlo como flujo de caja.
- Consumo al costo usa cantidades y costos históricos de movimientos legítimos,
  descontando reversiones/devoluciones aplicables. Confirmar el evento contable de
  consumo vigente (preparación lista/entrega) y conservar lo acordado en HU-008/011.
- Traslados internos Almacén → Farmacia y su recepción no son otra compra ni otro
  consumo. Correcciones de stock no deben contarse como compras.
- Pedidos por área cuenta fichas/pedidos, no unidades de medicamentos. La suma de
  áreas debe coincidir con el total para el mismo período, origen y filtros.
- Acordar antes del SQL final el tratamiento de fichas creadas directamente por
  Farmacia con área destino y de canceladas en la distribución. No inventar un
  origen cuando los registros antiguos no lo conservan.
- Definir explícitamente la base de fecha de cada indicador: ingreso de compra,
  evento de consumo y creación del pedido; respetar America/Lima.
- Los gráficos mensuales no deben sumar pendientes del mes anterior como pedidos
  nuevos del mes elegido. El arrastre operativo acordado para los listados/home es
  distinto de la actividad estadística. Identificar cualquier arrastre por separado
  si se decide mostrarlo; no duplicar el mismo pedido en dos meses de actividad.
- No mostrar existencias actuales como si fueran saldos históricos del período.
- Los meses del gráfico, cantidad de meses y filtros adicionales por área se
  concretarán con los datos reales; no crear datos para rellenar meses vacíos.
- Si falta un costo, advertir incompletitud de valoración en lugar de convertirlo
  silenciosamente en cero. No inventar variaciones porcentuales o margen económico.
- Consultas calculadas en servidor, con permisos reales de Jefatura y solo lectura.
- Estados de carga, error y vacío; cantidades cero reales. Actualizar indicadores
  de manera coherente al cambiar período o recargar, sin borrar filtros.
- El mockup demuestra interacción local; aún no está conectado a Supabase ni
  constituye una prueba de implementación o conciliación de HU-028.

## Artefacto de referencia

Mockup de conversación: jefatura-actividad-mensual.html, mostrado en este chat.
Los datos son ilustrativos y no provienen de inventario real.
Diseño del Kardex aprobado por separado en
[el acuerdo de HU-025](ACUERDO_DISENO_KARDEX_SPRINT_8_2026-12-02.md).

## Implementación — 03/12/2026

Acceso elegido: botón **Dashboard de supervisión** en Consultas de supervisión del
inicio de Jefatura; vista independiente, azul y solo lectura. Conserva accesos del
menú y retorno de Administración. No reemplaza el inicio operativo por gráficos.

El usuario confirmó en este chat que la distribución incluye todas las fichas con
área destino, también las registradas por Farmacia y las canceladas. Cada ficha
cuenta una vez en su fecha_creacion; la dona/tabla y estados comparten esa cohorte.
Los estados son los actuales de esa cohorte, no una reconstrucción del estado
a fin de mes. No inferir origen de registros antiguos: conservar Sin origen histórico registrado.
El filtro Área clínica afecta solamente fichas y consumo; compras, abastecimiento
y alertas de stock son generales. Cambiar área no modifica la preferencia temporal.

Calendario/rango utiliza PeriodoConsultaPedidos por cuenta, con fechas de Perú y
límites inclusivos por día. Recargar conserva área y período; mantiene el mes del
gráfico si sigue en las seis barras. No agrega pendientes del mes anterior a los
indicadores ni a los listados de respaldo. Las seis barras son meses reales hasta
el final del período, con ceros reales en ausencia de compras y sin datos ficticios.
Seleccionar barra muestra importe e ingresos; dona y tabla permiten seleccionar
área y consultar sus fichas. Indicadores/estados abren páginas de 30 registros con
exactamente el mismo filtro, después detalle de ficha/pedido o Kardex en lectura.

Fuentes y reglas aplicadas:

- Compras: un evento INGRESO_ALMACEN original por lote clasificado Compra;
  cantidad × precio_compra del snapshot de auditoría. No tomar precio actual ni
  inferir compra de donación/ingreso sin clasificación. Las correcciones no son
  nuevas compras. No equivalen a pagos. No modificar eventos existentes.
- Consumo: dispensacion_item_lotes con fecha_entrega de la ficha; costo por lote
  histórico y cargo precio_unitario_aplicado del ítem. No contar la preparación ni
  traslados como consumo. Reingreso posterior a entrega revierte unidades/valor en
  reingresado_at; cancelación antes de recepción no crea consumo ni reversión de
  consumo. No sumar también SALIDA_FARMACIA_PREPARACION o CONSUMO_FICHA_AREA.
- Valoración: nulos siguen siendo desconocidos; importes conocidos se identifican
  como parciales cuando falta costo/valor/desglose/fecha. Margen solo si la
  valoración es completa. Cero registrado no se cambia por precio actual.
- Farmacia → Almacén: iniciativa SOLICITUD_FARMACIA exclusivamente, según
  fecha_solicitud. Por recibir=LISTO aún no confirmado; Cancelados agrupa rechazo
  y cancelación. Envíos TRASLADO_ALMACEN se excluyen.
- Alertas actuales, independientes de período/área clínica: stock disponible por
  producto/ubicación <= areas.stock_minimo_alerta, valores configurados existentes
  (actualmente Almacén 20 y Farmacia 15; no hardcodeados). Vencimiento <=30 días
  con existencias físicas; vencidos separados. Acceso a lotes/Kardex en lectura.

Archivos: dashboard_supervision_view.dart, detalle_dashboard_view.dart,
graficos_supervision.dart y DashboardJefaturaRepository. No requiere una biblioteca
adicional de gráficos. Migración migracion_hu028_dashboard_jefatura_2026_12_03.sql
aplicada y añadida al setup. Vistas privadas sin SELECT de cliente; RPC autorizadas
solo para cuentas activas de Jefatura/Administración. No cambia stock ni notificaciones.

Verificación del agente (solo lectura, sin insertar datos): agregados vs auditoría,
suma dona/estados/total, detalles y filtros por área, período vacío/invertido,
paginación de 30 y rechazo de Farmacia; PASS. Revisiones fuera del proyecto en
work/conciliar_dashboard_hu028.sql. No acredita aceptación de interfaz en celular.
