# P004-3 — interfaz automatizada sin emuladores

Fecha: **29/11/2026**. Código de aplicación probado: Sprint-08, `c1d6f79`.
Resultado: **3 pruebas aprobadas, 0 fallidas** en la ejecución final.

Script externo al proyecto:
`C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/p004_3_interfaz_stock_test.dart`
SHA-256: `8f627e22db112a24f479813d51f3d2496a32ba434ff4cf979cfc38903877a7ad`.

Comando ejecutado desde app:

```text
flutter test --no-pub --reporter expanded C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/p004_3_interfaz_stock_test.dart
```

## Qué se probó

Se monta RegistroFichaView real bajo su ruta de Enfermería, con el tema y sus
componentes de formulario, modal múltiple, cantidades y mensajes. La navegación,
selección del producto, cantidad, guardado del modal y envío se realizan sobre
widgets reales de Flutter. Solo se sustituye FichasRepository por un doble de
datos controlado, mediante la inyección ya disponible. Cualquier llamada HTTP
inesperada falla explícitamente. No se usa emulador, Supabase ni datos reales.

En cada escenario se llena una ficha General válida, se elige un producto desde
el modal y se incorpora cantidad 5 con disponibilidad inicial 5.

| Escenario | Comprobaciones | Resultado |
|---|---|---|
| Stock cambia a 2 y se pulsa Actualizar | Etiqueta muestra 2; mantiene cantidad 5 y paciente; al enviar muestra stock insuficiente; cero llamadas de guardado | PASS |
| Stock cambia a 2 y se pulsa Enviar sin actualizar manualmente | Consulta por ID antes de validar; muestra 2; rechaza cantidad antigua 5; conserva producto/paciente/cantidad; cero llamadas de guardado | PASS |
| Falla la consulta de stock al enviar | Muestra que el pedido no fue enviado; conserva borrador y cantidad; cero llamadas de guardado | PASS |

La ejecución final terminó con `+3: All tests passed!` en 12 segundos de prueba
(excluyendo preparación/compilación). Un primer intento falló por un localizador
del script que buscaba el subtipo incorrecto de FilledButton.icon; se corrigió el
localizador para pulsar Guardar. No se modificó código de la aplicación para
conseguir que los escenarios pasaran.

## Criterio de aceptación y límites

El usuario autorizó verificar por consola el comportamiento de interfaz restante
en lugar de abrir dos emuladores. Esta ejecución acredita el refresco visual y
el bloqueo preventivo de la pantalla con el cambio de disponibilidad simulado.
[La comprobación previa de servidor](RESULTADO_P004_2_3_SERVIDOR_2026_11_29.md)
acredita búsqueda/paginación más allá de 500, cambio de stock por entrega FEFO real
sobre fixtures revertidas y rechazo por Supabase de la cantidad desactualizada.

La evidencia combinada permite marcar P004-3 aprobada en ese alcance acordado.
No es una prueba integral de dos dispositivos conectados simultáneamente ni de
redes móviles reales. Esa prueba puede hacerse como comprobación adicional, pero
no se presenta como ejecutada ni como requisito pendiente de este cierre.
