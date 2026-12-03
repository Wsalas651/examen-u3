# Productos y cantidades en fichas y kits — 29/11/2026

## Acuerdo implementado

Nueva ficha: pestañas Desde un kit / Pedido individual. La primera se deshabilita
si el área elegida no tiene kits activos. Cambiar pestaña solo cambia el método
de incorporación: no borra productos ni modifica el kit original.

Desde un kit abre la lista existente de kits del área; se mantiene la confirmación
para kit incompleto. Si hay productos y se desmarca Conservar existentes, pide
confirmación antes de reemplazar. Pedido individual abre Agregar productos,
con pestañas Medicamentos / Insumos y dispositivos en el mismo modal.
Ambas pestañas muestran el mismo catálogo; el usuario elige la sección de destino.
No filtrar ni forzar esa elección usando el tipo del catálogo maestro.

`ProductoEditable` comparte nombre completo, presentación y laboratorio pequeño,
stock/información y acciones en menú de opciones. `CantidadProducto` comparte
una fila − / cantidad escrita / +. Retirar y mover de sección están fuera de esa
fila: ya no hay intercambio mezclado con los controles numéricos. Mínimo 1;
para retirar se usa explícitamente la opción del producto. Texto ampliable y
pestañas que se apilan con poco ancho; no se bloquea escala tipográfica.

En crear/editar kits se usan las mismas tarjetas y controles, agrupados en dos
secciones visuales. Consultar composición también muestra ambos encabezados.
No se cambia stock, flujo de solicitud, variantes ni reglas de permisos.
Farmacia verde, Enfermería celeste y demás módulos según las reglas vigentes.

## Datos y límites preservados

La sección del componente se guarda en `kit_items.seccion`, independiente de
`medicamentos.categoria`. Migración incremental
`migracion_secciones_items_kit_2026_11_29.sql` aplicada en Supabase el 29/11/2026.
Los componentes históricos quedan en Medicamentos. La RPC de guardado valida
la sección y conserva el cambio en las instantáneas de auditoría existentes;
las RPC de consulta y contexto de nueva ficha devuelven la elección guardada.
No se modifican productos maestros, existencias ni fichas anteriores.

Ficha: producto individual no supera el stock disponible en Farmacia. Un ítem
copiado de kit conserva la posibilidad de cantidad superior con la confirmación
de faltante y validación existentes. Kit: las cantidades de plantilla siguen
siendo positivas y no reservan ni consumen stock. Los precios/descuentos de la
ficha permanecen visibles. La selección individual mantiene el catálogo y límite
de carga que ya tenía la vista; esto no implementa búsqueda remota adicional.

## Comprobación pendiente con el usuario

- Enfermería/Técnico: crear ficha en celeste; Farmacia: repetir en verde.
- Sin kits activos: pestaña Kit deshabilitada; selección individual disponible.
- Añadir un medicamento y un insumo desde el mismo modal y comprobar que cada
  pestaña muestra el mismo catálogo y respeta la sección elegida. Buscar por nombre/laboratorio sigue disponible.
- Escribir cantidades, usar −/+ y retirar por Opciones; comprobar nombres largos,
  teclado y desplazamiento sin superposición. Un valor vacío se restaura al salir
  del campo y el formulario de kit conserva su validación.
- Cambiar entre las pestañas sin perder productos. Aplicar kit conservando los
  existentes; reemplazar pide confirmación y Cancelar conserva lo anterior.
- Kit incompleto: sigue exigiendo confirmación; producto individual sin stock
  sigue deshabilitado. Confirmar que el kit original no cambia por editar ficha.
- Crear/editar/duplicar un kit mixto y revisar ambas secciones en su consulta.
  Recargar para confirmar categoría y cantidades, sin tipos nuevos en Supabase.

`flutter analyze --no-pub`: sin observaciones el 29/11/2026. No se ejecutan pruebas funcionales, ni se
crean pedidos, kits o pacientes de prueba automáticamente. No cerrar historias
por esta entrega visual antes de registrar la aceptación real.


Corrección posterior del mismo día: ambas pestañas muestran el mismo catálogo.
En kits, Opciones → Mover a medicamentos / Mover a insumos cambia la sección
sin alterar cantidad. Se persiste al pulsar Guardar; cerrar sin guardar conserva
el kit anterior. Al duplicar o aplicar el kit se respeta esa separación.

Revisión manual pendiente: mover un componente, guardar, reabrir y consultar;
duplicar kit y aplicarlo a nueva ficha. Verificar sección y cantidad en todos
los casos y que el historial de edición conserve sección anterior/nueva.


## Ampliación: preparar varios productos en un solo modal

Kits y Nueva ficha reutilizan SelectorProductosMultiple y devuelven una lista
completa al formulario. Mantiene selecciones durante búsquedas y cambio de
pestaña, sin duplicar producto entre secciones ni con el formulario existente.
Cada pestaña muestra su número de productos en un círculo arriba a la izquierda.
Los seleccionados de la pestaña permiten escribir cantidad, usar −/+, quitar y
mover a la otra lista. Los nombres y laboratorio permanecen completos.
Guardar y Cancelar permanecen accesibles al desplazar el contenido. Guardar
prepara el formulario, no crea fichas ni guarda kits directamente en Supabase.
Sin migración adicional. Los controles respetan el módulo abierto; persisten
los límites de stock individual y los avisos de faltantes para plantillas.

Revisión manual pendiente del usuario, desde Enfermería o Farmacia según permiso:
- Seleccionar varios productos en ambas pestañas; comprobar ambos contadores.
- Buscar sin perder elegidos, mover, quitar y editar cantidades en las dos listas.
- Guardar y comprobar todos los productos y cantidades en el formulario.
- Abrir otra vez: los productos ya incorporados no deben duplicarse.
- Cancelar/cerrar: el formulario conserva exactamente su composición anterior.
- En ficha individual, producto sin stock deshabilitado y cantidad limitada;
  en kit, cantidad mayor al stock permitida con aviso de faltante.
- Revisar teclado, nombres largos y desplazamiento en celular.

No se ejecutaron pruebas funcionales; aceptación del usuario pendiente.
