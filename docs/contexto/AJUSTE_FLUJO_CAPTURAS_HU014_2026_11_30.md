# Captura de fotografías HU-014 — 30/11/2026

## Flujo y presentación

Tras ingresar o escanear GTIN/GS1 se muestran hasta cuatro fotografías separadas.
Una foto es el mínimo para IA; se recomiendan tres caras de la misma caja.

- **Tomar foto N:** cámara para la siguiente ranura libre. Se oculta al completar
  cuatro; cada tarjeta conserva Cámara/Repetir, Galería y Quitar. Cancelar la
  captura mantiene las fotos anteriores. Bloqueo mientras se abre cámara/galería.
- **Analizar fotos:** deshabilitado sin imágenes válidas; el requisito se muestra
  como ayuda separada. Con fotos indica su cantidad. Al pulsar muestra carga,
  bloquea acciones y lleva los resultados al formulario de revisión. Sin conexión
  recupera opciones, código e imágenes y permite reintentar o continuar manualmente.
- **Continuar con llenado manual:** conserva código GS1, lote/vencimiento cuando
  existan e imágenes. Consulta catálogo o prepara borrador local; **no llama a IA**.
  Corregido el defecto anterior que podía analizar al haber fotos. La carga manual
  indica consulta del catálogo, sin presentarla como análisis de fotografías.

Color de Almacén: naranja #E65100, acción principal sólida/blanco; captura pastel
con icono fuerte; manual secundario con borde/pastel. Tipografía y medidas táctiles
compartidas, separación de 12 px y textos breves. Diálogo GTIN y Galería también
siguen el tema del módulo. Ninguna acción de esta pantalla guarda stock: la revisión
posterior mantiene confirmación y transacción de HU-015.

## Verificación

Seis pruebas externas al proyecto aprobadas en
`C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/p014_acciones_captura_test.dart`:
servicio manual con fotos sin IA y GS1 offline; análisis deshabilitado/contador/
cancelación/quitar/límite cuatro; navegación manual con fotos conservadas;
bloqueo y recuperación ante fallo sin red; análisis exitoso y revisión; ancho
320 con texto ampliado. Se usaron selectores/servicio simulados y widgets reales;
no equivale a cámara ni permisos físicos Android. `flutter analyze --no-pub`
sin observaciones. Sin cambios de base de datos ni migración nueva.

## Guardado en galería opcional — acuerdo posterior del 30/11

Sustituye el guardado automático anterior. Interruptor **Guardar fotos en galería**
apagado por defecto, antes de las acciones, dentro de su mismo recuadro blanco.
Reutiliza la forma del interruptor de gestión con el color naranja de Almacén.
Se aplica solo a las próximas capturas de cámara; no copia imágenes elegidas desde
Galería ni fotos tomadas antes de activarlo. Las fotografías permanecen adjuntas
para IA/revisión aunque esté apagado. La elección se conserva al pasar entre captura
y formulario; un nuevo flujo independiente empieza apagado.

Misma opción en el panel de fotografías del formulario, sin guardar automáticamente
por otro acceso. Resultado de copia visible dentro del recuadro, sin aviso flotante
que tape las acciones. Fallo de copia no elimina la foto ni impide analizarla.
Seis pruebas dirigidas reejecutadas: incluyen apagado inicial, activación y elección
conservada en el formulario, navegación y ancho 320. La copia física a MediaStore
requiere la comprobación Android; no se certifica con un selector simulado.

## Registro: selectores, confirmación y salida — 30/11

- Registro utiliza el tema de Almacén en campos, iconos, botones y confirmación.
  El componente de guardado en galería hereda el color del tema del módulo; no
  fija naranja internamente. Comprobado con naranja, verde y celeste.
- Acción junto a GTIN: sin fotos muestra búsqueda de catálogo; con fotos brillos
  para extracción IA. Tooltip correspondiente; el escáner conserva su acceso QR.
- Los selectores del registro muestran marco y pastel también vacíos. Nueva opción
  `mostrarBorde` en SelectorCatalogo, apagada por defecto en las demás vistas.
  Presentación indica selección obligatoria y mantiene búsqueda por catálogo.
- Panel opcional de fotos ocupa todo el ancho; tarjetas en dos columnas flexibles,
  descripción continua de frente, lote/vencimiento y laboratorio/RS. El guardado
  público sigue siendo opcional y no duplica imágenes seleccionadas de Galería.
- Acción breve Registrar medicamento (producto nuevo) / Registrar lote (existente).
  Modal explica medicamento/lote/costos/vencimiento/cantidad en Almacén y auditoría;
  Seguir editando o Registrar medicamento/Registrar lote. Sin escrituras previas
  a la confirmación y sin cambiar la RPC ni reglas de stock.
- Flecha y Atrás de Android: confirmar salida con Seguir editando / Cancelar registro.
  Seguir editando conserva datos; cancelar vuelve sin guardar. No se borran las
  copias públicas de galería. Salida tras guardado exitoso no pregunta otra vez;
  salida bloqueada durante guardado/análisis para evitar abandonar la operación.

Tres comprobaciones dirigidas externas aprobadas: formulario/confirmación/envío
único/recarga, flecha/Atrás con conservación o cancelación sin escritura y herencia
por colores del toggle. `flutter analyze --no-pub` sin observaciones. Sin migración.

## Nombre completo, tarjetas y revisión final — 30/11

Nombre estandarizado editable al ancho completo, mínimo dos líneas y crecimiento
según contenido; sin recortes ni reducir tipografía. Varita separada debajo como
Aplicar formato (modifica el nombre con presentación/unidades, no es una etiqueta).
Ejemplo de concentración corregido a 8MG también en el campo de ayuda.

Por aclaración del usuario, las cuatro tarjetas de fotos del formulario sustituyen
las dos columnas anteriores por filas de ancho completo: miniatura, título y
explicación, marco naranja, fondo pastel, botones Cámara/Repetir foto y Galería
adaptables. Sin cambiar el guardado opcional ni el contenido de las fotografías.

Después de extracción IA exitosa (incluida la recibida desde la captura), el botón
indica Volver a analizar fotos. Tanto ese botón como el acceso junto al GTIN pasan
por la misma confirmación: Seguir editando / Volver a analizar, en naranja Almacén.
Cancelar no llama al servicio ni altera campos; un reanálisis fallido o respuesta
solo de catálogo conserva las correcciones anteriores. Una extracción exitosa
confirmada sí aplica el nuevo resultado y mantiene su revisión. El primer análisis
sigue disponible sin esta segunda confirmación.

Confirmar registro rediseñado como diálogo con cabecera de rol y tres tarjetas:
Medicamento, Lote e Ingreso a Almacén. Etiquetas/valores al mismo margen, nombre
completo, cantidad/unidad/costos/documento y nota de auditoría. Resumen desplazable;
acciones Seguir editando y Registrar medicamento/Registrar lote fuera del scroll,
en fila cuando caben y apiladas en celular, pastel y sólido según su importancia.

Tres pruebas externas dirigidas aprobadas: formulario/confirmación/envío único y
lectura posterior; cancelar o fallar reanálisis preserva correcciones sin llamadas
al cancelar; solo confirmar un reanálisis exitoso aplica sus datos. Se usó servicio
simulado, sin nuevas llamadas reales a Google. Análisis Flutter sin observaciones.
Sin cambios SQL, stock, permisos o campos del prompt.

## Consulta automática al capturar GTIN — 30/11, decisión posterior a la aprobación

Flujo acordado por el usuario: quitar el acceso de estrella junto al GTIN y
concentrar IA en el panel de fotografías. El campo GTIN ya no dispara IA al enviar
el teclado. QR abre el escáner; la lectura real, el ingreso del diálogo GTIN y la
selección de catálogo pasan por la misma consulta autenticada automática.

- Existente: modal naranja Medicamento ya registrado con nombre completo, GTIN,
  presentación y laboratorio. Cancelar vuelve al escáner; Ingresar nuevo lote abre
  directamente el formulario precargado, saltando la etapa de fotos. GS1 conserva
  lote/vencimiento/fabricación si venían en el código. No llama IA ni crea producto.
- Nuevo confirmado por consulta: continúa a fotos. Ir al formulario explícito del
  diálogo manual conserva el acceso a llenado manual sin IA.
- Deshabilitado: informa la condición y no ofrece ingreso de lote ni duplicación.
- Fallo/timeout de consulta: conserva el código e imágenes; no afirma que sea nuevo.
  Permite reintentar catálogo o continuar manualmente. Captura/IA conserva sus
  recuperaciones anteriores; reintentar análisis no se confunde con consultar GTIN.
- Cancelar lectura deja dos segundos para retirar la caja antes de volver a detectar
  el mismo código con la cámara. Reanudación nativa con errores controlados.

Once pruebas dirigidas externas aprobadas: cinco del nuevo flujo (existente con
GS1/precarga/sin IA, nuevo, cancelar, deshabilitado, fallo y reintento) más las seis
de captura previas. Mismos widgets reales y proveedor/selector simulados; no
certifican una nueva prueba física del lector. Archivo externo:
`work/p014_consulta_automatica_test.dart`. Flutter analyze sin observaciones.
Sin migraciones ni cambios en reglas de lotes duplicados, stock o auditoría.
