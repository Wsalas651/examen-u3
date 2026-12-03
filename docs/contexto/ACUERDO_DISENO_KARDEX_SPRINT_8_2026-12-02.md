# Diseño acordado del Kardex — Sprint 8

Fecha: 02/12/2026. Historia principal: HU-025.
Estado actualizado 03/12/2026: implementación integrada, migración aplicada y
contratos de consulta comprobados. Pendiente aceptación visual/funcional del
usuario; HU-025 no se declara cerrada.

Se conservan los acuerdos siguientes como referencia histórica. La entrada actual
es Kardex en Almacén y Jefatura, sobre la vista de inventario reutilizada; incluye
filtros combinables por laboratorio y prefijo FARM-, búsqueda y paginación.
Los nombres no confirmados de familias se muestran como prefijos, sin expandirlos.
Corrección de cantidades del ingreso: se reutiliza HU-024 con motivo y auditoría.
No se añade edición libre de movimientos históricos ni se cambian sus importes.

## Referencia elegida y recorrido

El usuario eligió el Kardex del mockup «Prioridad clínica»: tarjetas de lotes
ordenadas por vencimiento. El dashboard se aprobó después por separado; ver
[su acuerdo](ACUERDO_DASHBOARD_JEFATURA_SPRINT_8_2026-12-02.md).

Recorrido: lista/búsqueda de medicamentos → Kardex del producto → botón para
abrir una vista independiente de movimientos con línea cronológica vertical.
Reutilizar Gestionar inventario como entrada según el acuerdo previo; revisar su
implementación antes de sustituirla. No crear accesos redundantes en los menús.

## Cabecera del producto

Última precisión 03/12/2026: nombre | etiqueta de laboratorio en una misma lectura.
Debajo, icono de barras + GTIN: + código y R.S. a la derecha (ajuste si no cabe).
Esta precisión sustituye Laboratorio: como campo separado. Mantener fondo blanco,
icono grande tenue, etiquetas y códigos copiables. Buscador con cámara para
colocar GTIN escaneado y filtrar, sin abrir el registro con IA en ese modo.

Actualización visual explícita 03/12/2026: en el detalle y cronología, el usuario
pidió icono grande de medicamento de fondo y campos Laboratorio:, GTIN: y R.S.:.
Esto sustituye la instrucción anterior de no mostrar esos labels en estas vistas.
Laboratorio en etiqueta pastel con icono; códigos copiables con icono de ticket.
Las cantidades de cada lote se muestran una vez, sin repetir su identificador;
fecha de vencimiento destacada y fecha/hora de ingreso dd/MM/yyyy - HH:mm.
Ver las reglas de uniformidad para filtros y celdas de stock simétricos.

- Toda la cabecera dentro de un box blanco, respetando componentes de la app.
- Nombre completo del medicamento, separador «·» y laboratorio en etiqueta.
- GTIN en otra etiqueta; no anteponer labels como «Medicamento», «Laboratorio»
  o «GTIN». El código mismo debe ser visible y reconocible.
- No truncar nombres largos ni repetir la presentación si ya forma parte del nombre.
- Mantener colores del módulo abierto, tipografía, iconos y espacios acordados.

## Lotes

- Una tarjeta por lote, ordenadas por fecha de vencimiento.
- Mostrar número de lote, vencimiento, stock y precio de compra en cada tarjeta.
  La compra no debe existir únicamente en el historial de movimientos.
- Incluir también precio de venta registrado, conforme al alcance previo.
- Identificar fecha de ingreso separadamente de fecha de vencimiento.
- Distinguir cantidades de Almacén, Farmacia y tránsito; tránsito no es stock
  disponible en Farmacia. No confundir cantidad ingresada con saldo actual.
- Aclarar unidad de cantidades y precios: unidad/caja según dato real. No inventar
  valores ausentes ni representarlos como cero si se desconoce el precio.
- Puede desplegarse información secundaria dentro de la tarjeta, como en el mockup.
- Mantener los lotes agotados accesibles para trazabilidad; presentación/filtro de
  agotados y vencidos se definirá al revisar el listado.

## Vista independiente de movimientos

Botón visible para consultar movimientos del producto. La vista muestra una línea
cronológica vertical: lo más reciente arriba; al retroceder, el ingreso original
con su cantidad y costo. Debe poder consultarse el historial completo mediante
paginación, sin tratar los últimos 150/500 eventos como si fueran todo el Kardex.

Cada movimiento debe mostrar información precisa según su tipo:

- Tipo de evento y cantidad con unidad.
- Fecha/hora de Perú y lote.
- Origen/destino si corresponde.
- Código de traslado, pedido/ficha o documento relacionado, según registro real.
- Usuario que registró, despachó o recibió, según las acciones efectivamente
  realizadas. No mostrar un receptor como confirmado antes de la recepción.
- En ingresos: documento de compra, costo unitario y total cuando estén registrados.
- En correcciones/devoluciones: responsable, motivo y cantidades afectadas.
- Códigos copiables mediante una acción de copiar con icono y aviso breve.

Ejemplos aportados por el usuario (ilustrativos; no son registros reales):

**Traslado a Farmacia · 30 und.**

02 dic., 10:40 · Lote A240  
Almacén → Farmacia | TR-0008  
Despachó: José Pérez · Recibió: Ana Díaz

**Ingreso a Almacén · 160 und.**

02 dic., 09:10 · Lote A240  
Compra · F001-0082 | S/ 384.00  
Registró: José Pérez

No sintetizar actores, documentos, fechas ni precios ausentes. Conservar precios
históricos: cambiar el precio actual del lote no debe reescribir eventos anteriores.
Un traslado interno y su recepción no son dos consumos ni dos compras.

## Lista de medicamentos y familias — confirmación 03/12/2026

El usuario confirmó Laboratorio y Familia como filtros combinables, con combobox
dinámicos. Al entrar se muestran solo cinco productos; buscar consulta todo el
catálogo por código/nombre y permite paginar resultados. Tocar la tarjeta abre
el producto con sus lotes y sus botones de trazabilidad. Los códigos empiezan
por FARM- seguido del grupo; ejemplo FARM-AMP.

Prefijos indicados:

| Código | Significado confirmado por el usuario |
| --- | --- |
| FARM-AMP | Ampollas |
| FARM-SUT | Pendiente de confirmar |
| FARM-GOT | Pendiente de confirmar |
| FARM-MGE | Pendiente de confirmar |
| FARM-MCO | Pendiente de confirmar |
| FARM-VAC | Pendiente de confirmar |
| FARM-DEM | Pendiente de confirmar |
| FARM-PSI | Pendiente de confirmar |
| FARM-PSA | Pendiente de confirmar |
| FARM-DER | Pendiente de confirmar |
| FARM-MAR | Pendiente de confirmar |
| FARM-REF | Refrigerados |

No inventar las expansiones de siglas ni renombrar códigos existentes. Este grupo
de código no debe confundirse automáticamente con familia farmacológica ni con
la separación Medicamentos/Insumos de una ficha o kit.
Implementado sobre cod_art, con prefijos indicados y encontrados en la base,
y opción Sin código de familia. No se creó un catálogo de familias ni se
expandieron significados no confirmados. La migración HU-025 implementa consultas
y permisos; no altera códigos ni clasificaciones existentes.

## Alcance y controles que se conservan

- Farmacia conserva Consultar existencias sin acceso al Kardex desde ese módulo.
- Jefatura consulta sin editar movimientos; Almacén tendrá correcciones con
  justificación y auditoría conforme al flujo que se definirá al implementarlo.
- Mantener controles de permisos, cantidades, stock y auditoría existentes.
- Verificar contrato de lotes, stock actualizado y metadatos de movimientos en el
  servidor antes de decidir migraciones. No afirmar que el historial carece de
  costos: la revisión previa detectó metadatos que Dart aún no expone.
- Este acuerdo complementa el plan de revisión de HU-025; sus pendientes y pruebas
  siguen abiertos. No marcar HU-025 ni HU-028 como completos por documentar el diseño.
