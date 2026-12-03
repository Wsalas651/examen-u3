# HU-014/HU-015 — verificación de pendientes, 29/11/2026

> Informe histórico. Los defectos de código aquí descritos ya fueron corregidos;
> consultar el [cierre vigente](CIERRE_CORRECCIONES_HU014_HU015_2026_11_29.md).

Se revisaron las secciones «Por corregir/completar» y las pruebas P014/P015 del
plan, además de las comprobaciones anteriores de servidor y fotos reales.
Esta revisión verifica conductas; no desarrolla correcciones ni añade campos al
prompt. Las dos historias siguen abiertas, con resultados parciales explícitos.

## Pruebas adicionales por consola

Se ejecutó el flujo real `MedicamentoIaService.procesarEscaneoYFoto` usando
transporte simulado, sin llamadas a Google y sin datos de negocio reales.
Siete comprobaciones pasaron como pruebas/diagnósticos:

| Caso | Resultado y alcance |
| --- | --- |
| Sin red con foto | La excepción recuperable conserva fotos, GTIN, lote y vencimiento GS1; no hace peticiones. La reacción visual del formulario sigue pendiente del celular. |
| Sin red sin foto | **Defecto reproducido:** se conserva GTIN, pero se pierden lote/vencimiento de un GS1 compuesto porque se vuelve a parsear el GTIN ya normalizado. No se aprueba esa conducta; el test acredita que el defecto existe. |
| Clave rechazada 401 / cuota 429 | Mantiene fotos, lote GS1 y borrador sin un nombre ficticio; `extraidoPorIaReal=false`. Sin embargo el 429 lleva el prefijo incorrecto «Clave API rechazada por Google». |
| Tiempo de espera | Con fallo de transporte simulado, conserva fotos y borrador sin declarar éxito de IA. El aviso termina siendo genérico de conexión; no diferencia explícitamente el timeout. No se esperaron 55 segundos ni se forzó un timeout real del proveedor. |
| Catálogo tras fallo de IA | Usa el nombre existente, informa origen Catálogo Maestro Supabase y `extraidoPorIaReal=false`; conserva el aviso del fallo IA. No se confunde ese éxito de catálogo con OCR exitoso. |
| Preferencias antiguas | Se eliminan las preferencias locales antiguas de clave y visibilidad; se usó un valor sintético en memoria. |
| Reintento del repositorio de ingresos | Un corte simulado seguido de reintento conserva `p_operacion_id`; complementa la idempotencia ya verificada en la RPC real. No acredita que las actualizaciones separadas del medicamento sean atómicas. |

El reporte «All tests passed» significa que las siete verificaciones descritas
reprodujeron sus resultados esperados, incluidos diagnósticos de defectos; **no**
significa que HU-014/HU-015 estén aprobadas.

## Resumen de criterios del markdown

- **P014-1, parcial:** fotos reales extraídas con la segunda clave y datos
  transformados con el código real. Epinefrina dio 2029 aunque la foto muestra
  07-2028. Falta comprobar cámara, cancelación y corrección manual en el celular.
- **P014-2, parcial:** errores de credencial/cuota/timeout y recuperación del
  borrador verificados por consola. Pendientes el defecto offline sin fotos,
  mensaje de cuota y comportamiento visual real ante foto ilegible/sin red.
- **P015-1, servidor aprobado / móvil pendiente:** RPC guarda correcciones,
  registra stock solo en Almacén y bloquea el lote duplicado. Falta registrar
  desde el formulario del celular y volver a consultarlo.
- **P015-2, no cerrar:** la RPC y clave de reintento funcionan, pero la rama de
  producto existente actualiza sus metadatos antes de ingresar el lote. Ese
  conjunto puede dejar cambios parciales. También hay una sincronización de
  categoría por separado que captura errores.
- **P015-3, parcial:** permisos de RPC, cifrado y ausencia de lectura del secreto
  desde clientes se probaron en Supabase con datos sintéticos revertidos.
  No equivale a comprobar la función Edge desplegada con cinco sesiones reales
  ni otro celular. Almacén debe usarla sin configurar/leer la clave.

## Correcciones concretas pendientes, sin ampliar el prompt

1. Mantener el GS1 completo al construir el borrador offline sin fotografías.
2. Mostrar cuota/límite temporal como tal; no titularlo clave rechazada. Diferenciar
   el tiempo de espera en el mensaje cuando se dispone de ese diagnóstico.
3. No presentar Tableta, X 1 o ALTA como datos reconocidos cuando faltaron en la
   respuesta. Son valores predeterminados observados, no evidencia de OCR.
4. Rechazar fechas imposibles sin convertir 31/02 en marzo. La discrepancia de
   Epinefrina es distinta: el año incorrecto produce una fecha válida y exige
   revisión contra la fotografía antes de guardar.
5. Unificar la corrección del medicamento existente y su ingreso en una operación
   atómica; conservar el identificador de reintento para todo el conjunto.
6. Resuelto en el panel posterior: la comprobación de Claves de IA informa
   aceptación de conexión y separa la última respuesta OCR; ya no promete OCR
   listo únicamente por el éxito del listado de modelos.

El ejemplo 8MG ya fue corregido. Se mantiene el alcance de campos acordado.

## Última clave facilitada

Se probó en memoria con las mismas fotos agrupadas de Kalium y Epinefrina:

- Kalium: 2.5 Flash 404; 3.8 Flash agotó el tiempo de espera.
- Epinefrina: 2.5 Flash 404; 3.8 Flash 503 UNAVAILABLE.

No produjo extracción exitosa en esta prueba; no se activó ni se guardó en
SITRA-Luz. La segunda clave de la prueba anterior sigue siendo la única con
extracción exitosa comprobada en ambas cajas, con la discrepancia de año anotada.
No se publican valores de credenciales en código ni documentación.

## Panel de consumo propuesto por el usuario

Implementado posteriormente el 29/11, separado de la verificación HU-014/HU-015.
Ver [entrega del panel y capturas](../contexto/CONSUMO_Y_ESTADO_CLAVES_IA_2026_11_29.md).
El siguiente párrafo conserva el planteamiento previo. Al seleccionar
una tarjeta de clave, una vista administrativa con el mismo rojo/pastel podría
mostrar gráfico diario, solicitudes y tokens consumidos desde SITRA-Luz, errores,
última comprobación y fecha. Requiere registrar métricas sanitizadas del servidor,
sin fotos, prompts ni secretos; el sistema actual todavía no tiene ese historial.

No se puede calcular un «saldo restante por llave» a partir de sus solicitudes:
Google aplica límites **por proyecto**, no por clave. Las cuotas diarias se
restablecen a medianoche del Pacífico; límites por minuto tienen otra ventana y
el pago depende de la cuenta. Una clave adicional no aporta una cuota independiente
si pertenece al mismo proyecto. Mostrar cuota real requeriría datos/autorización
del proyecto de Google o acceso a su panel, y no debe deducirse un porcentaje
restante desde un contador local.
[Fuente oficial: límites de Gemini](https://aistudio.google.com/docs/rate-limits).
[Tokens de entrada/salida](https://aistudio.google.com/docs/tokens).

## Evidencia

Fuera del proyecto: `C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/`.

- p014_015_flujo_errores_test.dart / p014_015_flujo_errores_resultado.txt: 7 pruebas.
- p014_nueva_clave_fotos_resultado.json: resultado de la última clave, sin su valor.
- p015_servidor_aislado.sql / p015_servidor_resultado.json: RPC real, permisos,
  cifrado, stock, duplicados, reintentos; preparación y operaciones revertidas.
- p014_015_revision_codigo_test.dart: los diagnósticos anteriores de fecha,
  valores predeterminados y guardado parcial; no modifican código de aplicación.
- p014_fotos_reales_dos_claves_resultado.json: fotos reales con las dos primeras.

No se modificó Flutter, la base de datos ni las claves activas en esta sesión.
La captura real, permisos Android, cancelación, guardado desde la vista y recorrido
entre roles del celular permanecen explícitamente pendientes.
