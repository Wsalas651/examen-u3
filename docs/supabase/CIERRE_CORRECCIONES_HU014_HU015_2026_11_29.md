# Correcciones HU-014/HU-015 — 29/11/2026

Verificación final: **30/11/2026**.

## Resultado vigente

Implementadas las correcciones autorizadas y desplegadas en Supabase. Este informe
sustituye los pendientes de implementación en los informes preliminares del mismo día.
No se amplió el prompt ni se añadieron campos a reconocer. Se utilizan modelos Flash.

- Rotación: preferida primero y luego las otras llaves guardadas; si no hay preferida,
  orden de registro. Un intento por llave ante rechazo, cuota, timeout o fallo temporal;
  ventana de 45 s en servidor y hasta 18 s por intento, limitada por el tiempo restante.
  Si se agota la ventana se informa el fallo conservando fotos/borrador. Modelo 404
  se devuelve a Flutter para cambiar modelo, sin gastar las otras llaves en ese modelo.
  Cada intento registra estado/tokens cuando existen; nunca secretos, prompt ni fotos.
  La preferida no cambia por una sustitución temporal. Comprobar llave seleccionada
  prueba solo esa llave. No se guardaron las claves del chat ni se cambiaron sus valores.
- Cuota y tiempo de espera tienen mensajes diferentes del rechazo de credenciales.
- GS1 offline sin fotos conserva el código compuesto, lote, fabricación y vencimiento.
- Presentación/cantidad desconocidas quedan pendientes; sin Tableta/X 1/ALTA inventadas.
  Se avisa sobre datos no reconocidos. Cantidad recibida y vencimiento del formulario
  no se rellenan con 50 unidades o una fecha futura inventada. Fechas imposibles
  rechazadas (IA y GS1), con meses/años interpretados al fin de mes según regla vigente.
- Producto nuevo/existente + categoría + lote + ingreso + stock + auditoría se guardan
  en una transacción. Fallar el lote revierte metadatos. No se silencian errores.
- Un producto mantiene varios lotes con cantidad, documento, costo y vencimiento
  propios. El mismo lote del mismo producto sigue bloqueado; corregir mediante
  Ingresos y correcciones, conservando justificaciones. Nuevo stock solo en ALMACEN.
- Idempotencia preservada; doble toque bloqueado mientras se guarda. Auditoría del
  ingreso incluye actor y fotografía de metadatos anteriores/nuevos del producto.
- Misma estética y colores de rol. Llaves se identifican como Preferida/Alternativa.

## Pruebas por consola (fuera del repositorio)

Carpeta: `C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work`.

| Evidencia | Alcance |
| --- | --- |
| `p014_015_revision_codigo_test.dart` | 8 casos: GS1, JSON, ausentes, fecha inválida, errores, una operación, fechas/bisiesto y doble toque. |
| `p014_015_flujo_errores_test.dart` | 7 casos: sin red/fotos/GS1, 401/429, timeout, catálogo, limpieza local y reintento. |
| `p015_formulario_test.dart` | 1 caso de interfaz real: corregir nombre/lote/fecha/cantidad, cancelar sin escritura, confirmar una RPC y leer inventario. Transporte simulado; no pretende ser cámara física. |
| `p015_roles_ia_test.dart` | 4 casos: mapa de rutas, vista denegada a otros roles/inactivo sin consultar llaves, error/reintento Admin y redirector real por rol. |
| `detalle_clave_ia_view_test.dart` | 4 casos del panel individual, actualización, vacío y ancho/texto ampliado. |
| `gemini_ia_uso_test.ts` | 9 casos con código Edge real y adaptadores: permisos, métricas, sustitución, todas fallan, timeout y comprobación elegida sin rotar. |
| `p015_servidor_aislado.sql` | RPC autenticada real: dos lotes con cantidades/vencimientos independientes, rechazo de duplicado revierte también metadatos/categoría, idempotencia, stock solo Almacén, auditoría y secretos protegidos. |

**Resultado:** 24 casos Flutter dirigidos (8 + 7 + 1 + 4 + 4) y 9 Deno
aprobados; SQL autenticado aprobado. Pruebas externas al repositorio.

SQL se ejecutó primero con migración en transacción revertida y después sobre la
versión instalada. Fixtures y cambios de llaves sintéticas se revierten: cero datos
de prueba persistidos, cero claves reales modificadas. Las pruebas de rotación de
proveedor usan respuestas simuladas; no se afirma una nueva extracción con Google.

Migración: `migracion_cierre_hu014_hu015_2026_11_29.sql`, incorporada a
`setup_sitra_luz.sql`. Función `gemini-ia` desplegada. Análisis Flutter y comprobación
TypeScript sin observaciones. El setup completo no se ejecutó sobre producción.

## Pendiente exclusivamente de comprobación física/revisión OCR

M1/M2/M3 del plan: cámara, permisos, galería, cancelación nativa, enfoque,
legibilidad/teclado y modo avión. No cerrar HU-014 ni P015-3 por estos tests.
Una fecha válida pero mal leída (Epinefrina: la foto dice 07-2028, antes devolvió
2029) sigue requiriendo comparar con empaque y corregir en HU-015. El validador de
calendario evita 31/02; no demuestra que un año válido coincida con la fotografía.
No se promete saldo/restablecimiento de cuota: Google puede compartir límites
por proyecto entre varias llaves.
