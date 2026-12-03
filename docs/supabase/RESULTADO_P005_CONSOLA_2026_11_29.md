# HU-005 — comprobaciones preliminares por consola, 29/11/2026

Estado histórico: los pendientes de este informe quedaron resueltos después.
Consultar el [informe final de cierre](RESULTADO_P005_CIERRE_2026_11_29.md).

Base de código: `0e9ed51`, rama Sprint-08. Supabase: proyecto
`nedeqnvpkalrchswrapr`, funciones vigentes consultadas antes de ejecutar.
El usuario confirmó que registró su pedido correctamente en la aplicación.
Ese reporte acredita el guardado manual, sin atribuirle otras comprobaciones.

## Resultados

| Prueba | Resultado | Evidencia |
| --- | --- | --- |
| P005-1: personalizar el pedido | Aprobada en dominio real | Ajustar cantidad, mover sección, agregar un producto manual, retirar el componente del kit y conservar la referencia. No cambian el kit ni el borrador original. El payload conserva los productos elegidos. |
| P005-1: independencia histórica | Aprobada para composición | Pedido guardado con 3 unidades como insumo; plantilla cambiada después a 9 como medicamento. El pedido conserva 3, sección, origen y payload. Farmacia y Jefatura consultan composición e historial mediante RPC autenticada. |
| Nombre histórico del kit | Observación pendiente | Renombrar la plantilla cambia `kit_nombre` del detalle histórico porque se obtiene del catálogo actual. Debe conservarse el nombre al solicitar para asegurar trazabilidad también de la etiqueta. |
| P005-2: stock que disminuye | Parcial | Stock de prueba 5→1, pedido de 3: servidor rechaza sin confirmación; admite con `confirmar_faltante_kit=true` y conserva ese booleano en solicitud y auditoría. |
| P005-2: decisión final e información de faltantes | Pendiente de desarrollo | No existe modal final con solicitado/disponible/faltante antes de enviar, ni fotografía histórica de esas cantidades calculada por servidor y mostrada a Farmacia. No aprobar la prueba completa por el diálogo de selección de kit. |
| P005-3: kit inactivo o de otra área | Aprobada en servidor | Ambos rechazados para nuevas fichas con cuenta Enfermería del área de prueba. No se concede pertenencia a otra área. |
| P005-3: excepción histórica | Aprobada en servidor | Ficha SOLICITADO existente permite conservar un origen ya acreditado al inhabilitar el kit y retirar el componente de la plantilla. |

## Aislamiento y límites

Scripts y resultados permanecen fuera del repositorio, en
`C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/`:

- `p005_dominio.dart` y `p005_dominio_resultado.json`.
- `p005_servidor_aislado.sql` y `p005_resultado.json`.

El SQL usa identidades temporales y `SET LOCAL ROLE authenticated` para las RPC.
La preparación y operaciones se revierten dentro de una subtransacción; después
se comparan conteos de usuarios, asignaciones, productos, lotes, kits, fichas,
ítems, auditoría, suma de existencias y secuencia de numeración. Resultado:
**cero fixtures persistentes; stock y numeración reales sin modificación**.
Se usa edición de una cabecera temporal con número explícito para evitar consumir
la secuencia real. No se cambian funciones, esquema ni registros de negocio reales.

La variación de disponibilidad usa una existencia temporal; no representa dos
conexiones simultáneas ni una prueba visual del modal. La prueba Dart ejecuta
el dominio real de la app; no pulsa botones del emulador. No se repiten pruebas
funcionales completas ni se ejecuta flutter analyze porque no se modificó Flutter
en esta sesión de comprobaciones.

La HU-005 aún no está cerrada: falta P005-2 completa, conservar el nombre histórico
y comunicar explícitamente los componentes inactivos omitidos al seleccionar.
