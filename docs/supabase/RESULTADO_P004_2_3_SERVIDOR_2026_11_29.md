# P004-2 y P004-3 — comprobación por consola

Fecha: **29/11/2026**. Autorizada por el usuario en este chat. Proyecto Supabase
`nedeqnvpkalrchswrapr`. Script fuera del proyecto:
`C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/p004_2_3_servidor_aislado.sql`.
SHA-256: `8afab2c3f18f83c0574cadad4947ab222c643aa6780d7ed006e4b256bf852588`.

## Resultados

| Prueba / control | Resultado |
|---|---|
| P004-2: origen_kit=true sin kit identificado | PASS: rechazo 22023 |
| P004-2: producto ajeno al kit declarado | PASS: rechazo 22023 |
| P004-2: kit de otra área | PASS: rechazo 22023 |
| P004-2: kit inactivo | PASS: rechazo 22023 |
| P004-2: sin fichas/ítems/auditoría/stock parciales | PASS |
| P004-3: producto después de la posición 500, búsqueda, página y registro válidos | PASS: stock 5 |
| P004-3: operación legítima de Farmacia y reconsulta | PASS: 5 → 2 |
| P004-3: solicitud con cantidad antigua 5 cuando quedan 2 | PASS: rechazada por stock insuficiente |
| Estado inicial, datos y numeración real restituidos | PASS |

## Método y alcance

Preparación temporal: dos perfiles ficticios, 502 productos activos para garantizar
que el objetivo quede fuera de la ventana antigua, lote/stock inicial de 5,
plantillas de control y una cabecera desechable con código propio. Se usa un
profesional vigente del área, sin modificarlo. Las llamadas bajo prueba usan
`authenticated`, alternando claims de Enfermería y Farmacia de prueba; nunca
postgres ni service_role al ejecutar la lógica de registro o atención.

P004-2 llama a registrar_ficha_hu003 con petición alterada y comprueba el código y
la causa exacta de rechazo. Incluye control positivo del validador de kit válido.

P004-3 consulta el producto fuera de los primeros 500 y registra una edición
válida de la cabecera temporal, sin consumir números de ficha. Farmacia ejecuta
las RPC de Iniciar preparación, Guardar preparación, Marcar listo y Confirmar
entrega de 3 unidades. El stock cambia por **entrega FEFO real del flujo**, no por
un UPDATE directo para simular el cambio. Enfermería reconsulta y ve 2; enviar
la cantidad vieja de 5 se rechaza antes de crear otra ficha.

Toda la preparación, la entrega, los lotes entregados y la auditoría de prueba
se revierten mediante subtransacción. Conteos de tablas, total de stock y valor
de la secuencia de numeración coinciden al final; no permanecen perfiles ni
productos de prueba. El COMMIT exterior solo conserva una tabla temporal de
resultados en esa conexión. No se deshabilitaron validaciones ni triggers.

Un primer intento se detuvo en la preparación porque el profesional elegido no
tenía asignación válida al área; se corrigió el selector de preparación para
usar un profesional vigente asignado. Ese intento abortó sin datos persistentes.
No se cambió código de la aplicación para permitir la prueba.

**Límite:** P004-3 acredita la revalidación del servidor y la búsqueda/paginación,
con identidades alternadas dentro de una transacción. No es una prueba de dos
conexiones HTTP simultáneas ni demuestra el refresco visual de dos dispositivos.
La parte visual de P004-3 sigue pendiente. P004-1 fue confirmada por el usuario;
no se atribuye su ejecución al agente.


Actualización posterior del 29/11: la parte de interfaz de P004-3 se verificó
con tres pruebas de widgets por consola autorizadas por el usuario, todas
aprobadas. Ver [informe de interfaz](RESULTADO_P004_3_INTERFAZ_AUTOMATIZADA_2026_11_29.md).
P004-3 queda aprobada con evidencia combinada de servidor e interfaz; no se
atribuye una prueba simultánea de dos dispositivos reales.
