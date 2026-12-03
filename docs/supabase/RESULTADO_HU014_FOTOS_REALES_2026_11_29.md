# HU-014 — fotos reales y campos del formulario, 29/11/2026

Actualiza las comprobaciones previas: esta vez la **segunda clave sí respondió
con extracción real**. No se añaden campos ni se cambia el prompt.

## Prueba realizada

Carpeta: `C:/Users/ASUS/Desktop/UPT/X/MOVILES/UNIDAD II/FOTOS PARA PROBAR`.
Se inspeccionaron las cinco fotos y se separaron dos productos: Kalium (3 caras)
y Epinefrina (2 caras). No se mezclaron productos en una misma solicitud.
Se enviaron las fotos originales directamente a Gemini con el prompt vigente del
servicio, sin GTIN previo ni catálogo/laboratorios de Supabase. Solo se sustituyeron
los textos de contexto y número de fotos como hace la aplicación.

| Clave según el mensaje del usuario | Kalium | Epinefrina |
| --- | --- | --- |
| Primera | 2.5 Flash: 404; 3.8 Flash: 503 | 2.5 Flash: 404; 3.8 Flash: 503 |
| Segunda | 2.5 Flash: HTTP 200, JSON con extracción | 2.5 Flash: HTTP 200, JSON con extracción |

Las claves se usaron únicamente en memoria en cabeceras HTTPS. No se guardan ni
se publican en este informe. No se cambió la clave activa de SITRA-Luz ni se
escribieron productos, lotes o stock. Los errores de la primera no demuestran
que su formato sea inválido; no obtuvo reconocimiento exitoso en estas pruebas.
No se probaron modelos Pro ni se cambiaron los modelos configurados en la app.

## Campos reales de la vista y datos que recibe

Se tomó el JSON de la segunda clave y se ejecutó la fábrica real
`MedicamentoExtraccionIA.fromStructuredJson`, utilizada por
`RegistroMedicamentoView._aplicarExtraccionIA`. Resultado exacto transformado:

| Campo de la vista | Kalium | Epinefrina |
| --- | --- | --- |
| Categoría | MEDICAMENTO | MEDICAMENTO |
| Código GTIN / Código de Barras | 7750577000653 | 7759307007733 |
| Nombre estandarizado | KALIUM 2G/10ML AMP X 25 | EPINEFRINA 1MG/ML INY X 100 |
| Presentación | Ampolla | Solución Inyectable |
| Unidades por Caja | 25 | 100 |
| Principio Activo / Especificación | CLORURO DE POTASIO | Epinefrina |
| Unidad de Dispensación | ampolla | ampolla |
| RS / Registro Sanitario | EN-04277 | EN-07381 |
| Laboratorio | LUSA | MEDIFARMA |
| Número de Lote | 2050075 | 2070516 |
| Fecha de Caducidad recibida | 31/05/2028 | **31/07/2029, incorrecta** |

Kalium muestra 20% en el frente y 2 g por 10 mL en composición. La IA eligió el
texto 2G/10ML para su nombre; ambos textos se ven en esas fotos. El número LL031
del frente no se confundió con el lote 2050075 de la cara posterior.
Las cantidades 25 y 100 son ampollas por caja, no el volumen 10 mL/1 mL ni el
stock total recibido. Los dos GTIN leídos coincidieron con su dígito de control.

## Discrepancia comprobada

La caja de Epinefrina dice **F. Exp. 07-2028**, no 2029. De acuerdo con la regla
actual de fin de mes del formulario/prompt, corresponde **31/07/2028**.
Gemini devolvió 2029-07-31; la normalización lo conservó y no generó alerta.
No se guardó ese dato. La comprobación de transformación acredita el cableado
de datos, no la exactitud de ese vencimiento. Hay que corregirlo en la revisión
antes de guardar; no marcar P014-1 como totalmente aprobada con este ejemplo.

## Campos que estas fotos no proporcionan

- Cantidad Total de Unidades Recibidas: la indica quien registra el ingreso.
- Proveedor / Droguería, boleta/factura y justificación de ingreso.
- Costo total de caja, costo unitario, precio de venta y referencia Kairos.
  El formulario puede calcular precios desde el costo introducido; no es OCR.
- Código de artículo interno opcional, salvo que ya exista en el catálogo.

La fotografía no justifica completar esos campos de recepción/compra. Se mantiene
el formulario existente; no se añade ningún campo al prompt ni a la vista.

## Repetición en el celular

Administrador: añadir/activar la segunda clave en Claves de IA.
Almacén: abrir Escanear/Registrar medicamento y cargar las tres fotos de Kalium;
comparar la tabla y comprobar el llenado. Probar después Epinefrina como una
operación separada, verificando especialmente 07-2028 y corrigiéndolo si la IA
vuelve a devolver 2029. La aplicación admite hasta cuatro fotos por producto.

Las pruebas por consola no guardaron ingresos reales ni certifican la cámara,
permisos del celular, pérdida de red o el flujo completo a través de la función
Supabase desde otra sesión. Esas partes siguen pendientes de la prueba móvil.

## Evidencia fuera del proyecto

En `C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/`:

- p014_fotos_reales_dos_claves_resultado.json: estados, extracciones y huellas
  SHA-256 de las imágenes; sin valores de las claves.
- p014_extracciones_reales.json y p014_fotos_campos_formulario.json.
- p014_fotos_transformacion_test.dart: una prueba sobre la fábrica real, aprobada.

No se modificó código de la aplicación en esta sesión.
