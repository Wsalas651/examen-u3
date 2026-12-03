# Instrucciones del proyecto

Antes de crear o modificar interfaces, leer
[las reglas de uniformidad y colores](docs/contexto/REGLAS_UNIFORMIDAD_Y_COLORES.md).
Son acuerdos explícitos del usuario y se aplican también a cambios pequeños,
formularios, filtros, modales y vistas compartidas.

- Resolver la apariencia según el módulo abierto; no confundirla con el rol
  autenticado que determina permisos. Administración entrando a Farmacia debe
  ver el módulo verde, conservando sus permisos reales.
- Reutilizar componentes y temas compartidos. No reintroducir colores fijos
  rojos/azules en controles que deben seguir el color del módulo.
- Conservar datos, validaciones, estados, stock, justificaciones y auditoría
  durante cambios visuales. Documentar cualquier cambio de alcance necesario.
- Uniformar combobox y checkbox con los componentes compartidos y el color del
  módulo: `SelectorCatalogo` y `OpcionMultiple`. Más de cuatro opciones en un
  combobox abren modal con búsqueda. Los filtros editables conservan sugerencias
  en el campo. Checkbox de selección usan tarjetas; confirmaciones, recuadro
  suave. El pastel depende del módulo. Revisar también formularios y modales.
- En gestión administrativa usar `AccionGestion`: ojo, lápiz, papelera y estado
  junto al nombre y sin etiqueta Activo duplicada. Sus botones toman el color
  de su tarjeta: editar/ver en pastel con icono fuerte; estado en interruptor
  (activo del color de la tarjeta, inactivo gris, perilla blanca); eliminar en sólido
  con icono blanco, deshabilitado en gris. Papelera
  bloqueada según vínculos del servidor; detalle/confirmación muestran cantidades
  por tipo y área, nunca registros clínicos individuales. Excepción: ocultar
  ese resumen en Ver detalle de Usuarios; mantenerlo en confirmación y auditoría.
- En Administración (menú y vistas), encabezados, iconos y botones principales
  comparten `PaletaAdministracion` (rojo oscuro); secundarios pastel. Conservar
  las paletas propias de tarjetas y sus acciones, y los colores de otros módulos.
- Enfermería/Técnico usa celeste (`AppColors.enfermeriaColor`, #0277BD), no
  rojo ni lavanda; aplicar también a fichas y kits compartidos, conservando
  colores semánticos y permisos. Ver `TemaArea.enfermeria`.
- Excepción acordada para el detalle de un pedido: usar el color del área
  solicitante en todos los roles, incluidos Enfermería y Jefatura. Los menús,
  listados, filtros y el formulario Nueva ficha conservan el color de su módulo.
- Cerrar sesión y eliminar: modales/acción principal del color del módulo
  abierto, Cancelar en pastel; conservar advertencias, confirmaciones y permisos.
- Mantener espacio suficiente, texto legible y desplazamiento en celulares.
- Ejecutar `flutter analyze --no-pub` desde `app` para cambios de Flutter. Las
  pruebas funcionales las realiza el usuario salvo que autorice otras pruebas.
- Agrupar cambios importantes en commits; no crear un commit por cada retoque.
- Respetar cambios locales ajenos, especialmente `app/android/gradle.properties`.

Los acuerdos nuevos y explícitos del usuario prevalecen. Actualizar el documento
de diseño cuando cambien estas preferencias, indicando qué acuerdo se sustituye.
