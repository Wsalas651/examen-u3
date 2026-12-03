# HU-005 — implementación y cierre de comprobaciones, 29/11/2026

Este informe sustituye el resultado parcial de
[la primera comprobación](RESULTADO_P005_CONSOLA_2026_11_29.md).
El usuario autorizó desarrollar los pendientes y completar las pruebas por consola.

## Comportamiento entregado

- Nueva ficha consulta a Supabase antes de presentar la confirmación del kit.
  El modal informa pedido completo/incompleto y solicitado, disponible en Farmacia
  y faltante por producto. Permite Volver a editar o Confirmar y enviar/Enviar
  incompleto. Volver conserva el formulario y no registra una ficha.
- Productos deshabilitados se identifican por nombre al seleccionar y en el
  diagnóstico final, con cantidad excluida. No se acreditan como disponibles.
- La confirmación aceptada guarda una fotografía JSON en `solicitud_datos` con
  el nombre del kit, composición base, personalización, cantidades, exclusiones,
  usuario y fecha del servidor. La auditoría conserva la misma fotografía en
  estado nuevo y detalles del evento.
- Farmacia y Jefatura reciben esa fotografía en la RPC de detalle. La aplicación
  la muestra separada del stock actual; cada evento correspondiente del historial
  permite abrir Ver confirmación, conservando sus datos de ese momento.
- Guardar vuelve a calcular y compara lo mostrado: cambios de stock, kit o
  diagnóstico requieren una confirmación nueva. Rechaza fotografías manipuladas.
  Se mantienen permisos por área, origen por producto, estados, stock y la
  idempotencia de creación. Los pedidos individuales conservan sus validaciones.
- El nombre se conserva desde este cambio para solicitudes con fotografía;
  no se inventa el nombre original ni el stock de fichas antiguas sin fotografía.
- Modal, franjas, iconos Material y acciones siguen el tema del módulo. Volver
  usa pastel del rol; envío usa color fuerte y blanco. No modifica las plantillas.

## Migración

Aplicada en `nedeqnvpkalrchswrapr`:
[migración HU-005](migracion_hu005_confirmacion_final_2026_11_29.sql).
Se comprobó primero dentro de una transacción revertida y se incluyó la versión
final en `setup_sitra_luz.sql` para nuevas instalaciones.
No añade tablas ni columnas: utiliza el JSON existente y amplía las RPC.
El acceso a la previsualización requiere identidad activa y permiso del área.

## Pruebas aprobadas

| Prueba | Evidencia y resultado |
| --- | --- |
| P005-1 | Dominio real: personalizar no cambia plantilla ni otro borrador. Servidor: cantidades/sección/origen conservados al modificar la plantilla de 1 a 9, con pedido personalizado de 3. El nombre anterior se mantiene al renombrar. Farmacia y Jefatura consultan el historial. Guardado móvil confirmado previamente por el usuario. |
| P005-2 | Confirmación completa inicial; stock temporal 5→1 y solicitado 3 produce disponible 1/faltante 2, aunque Almacén tenga 100. Confirma exclusión de un componente deshabilitado. Rechaza ausencia de confirmación, fotografía antigua, datos manipulados y faltante sin consentimiento. Fotografía, actor y fecha coinciden en solicitud, auditoría e historial. Luego stock 4 no cambia el disponible histórico 1. Reintento de creación devuelve la ficha existente sin reemplazar la fotografía. |
| P005-3 | Kits de otra área e inactivos rechazados para nuevas fichas. Una ficha SOLICITADO conserva un origen ya acreditado al retirar el componente de la plantilla e inhabilitar el kit. |
| Interfaz 1 | RegistroFichaView real: no envía antes de confirmar; Volver conserva formulario; al confirmar se transmite la fotografía completa. |
| Interfaz 2 | RegistroFichaView real: stock actualizado, faltantes y producto excluido visibles; solo la aceptación explícita envía incompleto. |
| Interfaz 3 | Error de previsualización impide enviar y conserva el formulario. |
| Interfaz 4 | Lectura desde FichaRegistrada y resumen histórico en teléfono de 320 px con escala de texto 1.3, sin desbordamientos. |

Resultado: **P005-1, P005-2 y P005-3 aprobadas mediante la alternativa por consola
solicitada; cuatro pruebas de widgets aprobadas; flutter analyze --no-pub sin
observaciones**. No quedan los pendientes de desarrollo enumerados para HU-005.

## Aislamiento, reproducción y límites

Pruebas fuera del proyecto, en
`C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/`:

- `p005_cierre_servidor.sql` / `p005_cierre_servidor_resultado.json`.
- `p005_confirmacion_interfaz_test.dart` / `p005_confirmacion_interfaz_resultado.txt`.
- `p005_dominio.dart` / `p005_dominio_resultado.json` (personalización previamente comprobada).

Las RPC se ejecutaron bajo `authenticated` alternando perfiles temporales de
Enfermería, Farmacia y Jefatura. La preparación y las operaciones se revirtieron.
Se compararon conteos, existencias y secuencia de fichas: **cero fixtures
persistentes; stock y numeración reales sin modificar**. Se usa una cabecera
con número explícito y una clave de solicitud temporal para comprobar el camino
idempotente sin consumir la secuencia real. El cambio de stock se hace únicamente
sobre una existencia temporal.

Los widgets usan la vista real y repositorio simulado sin acceso de red; capturan
la decisión y payload, simulando un fallo de respuesta para evitar navegación a
repositorios reales. La persistencia y lectura real se comprueban por las RPC.
No equivale a dos teléfonos físicos simultáneos ni a una nueva aceptación manual
del aspecto del modal. La revisión visual en emulador sigue disponible al usuario,
sin bloquear el avance con la alternativa por consola autorizada.

Huellas SHA-256 de los scripts ejecutados:

- `p005_cierre_servidor.sql`: `54f86d5931bd37d33935b91a279fcaea9fd0df92c7d3d7eace9a370181ce5038`.
- `p005_confirmacion_interfaz_test.dart`: `4054b6c9fe5cab22c8381c839b9e9bd48f2621b4dc27c3d0349182156057fcdd`.
