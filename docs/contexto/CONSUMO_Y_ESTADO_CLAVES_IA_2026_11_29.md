# Estado y consumo por llave — 29/11/2026

## Entrega

En Administración → Claves de IA, tocar cualquier llave abre Detalle de llave.
Esta página sustituye el modal anterior y conserva Editar, Usar y Eliminar en
su menú de opciones, con las confirmaciones/auditoría existentes al regresar.

- Rojo oscuro de Administración, franjas con iconos blancos, tarjetas blancas,
  fondos pastel, tipografía heredada y controles adaptables a teléfono.
- Estado según última respuesta: sin comprobar, conexión aceptada, credencial
  rechazada, límite temporal, modelo no disponible, timeout o servicio no disponible.
- Última respuesta OCR separada de la comprobación de conexión. Listar modelos
  no se presenta como garantía de OCR exitoso ni de exactitud de los datos.
- Comprobar esta llave funciona también con una llave guardada/inactiva, solo
  para Administrador. No la activa ni cambia la selección global.
- Cuatro resúmenes de siete días: solicitudes, tokens informados, respuestas
  recibidas y errores; gráfico intercambiable entre solicitudes y tokens.
- Estado vacío honesto, sin inventar consumo. Si Google no informó tokens,
  se indica ausencia de datos. Cada barra tiene cantidad accesible por tooltip.
- Refrescar obtiene metadatos actuales. Si se editó la llave después de su última
  respuesta, vuelve a Sin comprobar, conservando los conteos históricos.
- Creación/edición visibles y clave siempre cifrada/oculta.

## Alcance de las métricas y la cuota

El consumo empieza a registrarse desde este despliegue y corresponde solo a
peticiones hechas por SITRA-Luz, incluidas consultas de modelos, comprobaciones
manuales e intentos de reconocimiento. No se reconstruyen solicitudes anteriores
ni las pruebas directas de Google realizadas por terminal.

Los tokens son los informados por Google en usageMetadata; un error/timeout
puede no informar tokens. Estas cifras no equivalen a factura, saldo, total
externo ni cuota restante de Google. La pantalla muestra Saldo restante: no
disponible y permite copiar el enlace oficial para consultar límites.
Google aplica cuotas por proyecto, no por clave: no se inventa un porcentaje
restante ni una cuenta atrás de recarga para una llave individual.
[Fuente oficial](https://aistudio.google.com/docs/rate-limits).

## Seguridad y despliegue

Aplicada en Supabase la migración
[consumo de claves](../supabase/migracion_consumo_claves_ia_2026_11_29.sql), agregada
al setup para futuras instalaciones. Desplegada gemini-ia mediante Supabase CLI.

La función conserva su contrato anterior para modelos/generar y añade comprobar.
Valida la sesión y perfil activo. Elegir clave_id explícitamente solo se permite
a Administrador y para comprobar. Almacén utiliza la llave activa del servidor.
Las estadísticas se consultan únicamente por una RPC administrativa. Solo
service_role puede leer una clave específica y registrar uso; no se habilitan
lectura/escritura directa de la tabla a clientes autenticados ni anónimos.

Se guardan identificadores, fecha, tipo de petición, modelo, estado HTTP,
duración y conteos de tokens. No se guardan secretos, fotos, prompts ni textos
reconocidos. Un fallo al registrar métricas no pierde un reconocimiento válido.
Las referencias históricas se conservan si posteriormente se elimina una llave.
No se cambia el prompt, la selección de modelos ni el flujo de medicamentos.

## Validación ejecutada por consola

- Flutter: **17 casos distintos aprobados**: seis de revisión HU-014/HU-015,
  siete del flujo de errores/reintentos y cuatro de la nueva vista. El grupo
  combinado inicial tenía 16 casos; posteriormente se añadió y aprobó el cuarto
  de la vista (metadatos actualizados) junto con los otros tres de pantalla.
- Función de IA: **seis pruebas Deno aprobadas** con el código real y adaptadores
  simulados: selección solo Admin, denegación por rol/sesión, registro sanitizado
  de tokens, errores 429/timeout y tolerancia al fallo de métricas.
- Supabase real: agregación de siete días, totales/último error/OCR, estado vacío,
  ausencia de cuota ficticia, reinicio de comprobación al editar y permisos.
  Preparación y datos temporales revertidos, cero fixtures persistentes.
- Reejecutado el SQL de HU-015: persistencia, lote duplicado, idempotencia, stock
  solo en Almacén, auditoría, Vault y denegación a clientes; aprobado y revertido.
- flutter analyze --no-pub y deno check: sin observaciones/errores.

Los tests de diagnóstico que reproducen defectos de HU-014/HU-015 no acreditan
que esas conductas sean correctas. Siguen pendientes: GS1 offline sin fotos,
mensajes de cuota, valores predeterminados, fecha imposible/fecha de Epinefrina,
guardado separado de medicamento existente y pruebas móviles ya documentadas.
No se marca ninguna de esas historias como cerrada por entregar este panel.

## Capturas

Renderizadas desde DetalleClaveIaView real con Inter e iconos Material, a ancho
412 px y también comprobadas a 320 px con texto ampliado 1.4 sin desbordamientos.
**Los conteos de las capturas son de ejemplo**, inyectados solo en la prueba;
no se insertaron en Supabase y no representan consumo real del usuario.

Archivos fuera del repositorio:
C:/Users/ASUS/Documents/Codex/2026-10-25/empe/outputs/detalle_llave_estado.png
C:/Users/ASUS/Documents/Codex/2026-10-25/empe/outputs/detalle_llave_consumo.png

Scripts/resultados en C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/:
uso_claves_ia_test.sql, uso_claves_ia_test_resultado.json,
gemini_ia_uso_test.ts, gemini_ia_uso_test_resultado.txt,
detalle_clave_ia_view_test.dart, detalle_clave_ia_view_resultado.txt,
pruebas_llaves_hu014_hu015_resultado.txt y p015_servidor_resultado.json.
