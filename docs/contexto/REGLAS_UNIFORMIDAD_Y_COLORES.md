# Uniformidad visual y colores de SITRA-Luz

## Resumen y estadísticas del inicio administrativo — 03/12/2026

Acción rápida Kardex reutiliza BotonModulo a ancho completo: pastel, borde blanco,
círculo blanco e icono rojo; no sustituir por FilledButton.
Resumen: tarjetas pastel muy suave, icono propio de fondo de 142px con opacidad
visible (.11), número de 32px y descripción de 13px seminegrita con contraste.
Áreas: tarjetas redondeadas con icono en recuadro blanco, nombre completo,
contador + «activos», barra proporcional y marca de agua tenue de personas.
Claves: tarjetas con degradado sutil y llave grande al fondo, nombre, distintivo
Preferida/Alternativa, franja de estado con icono semántico y fecha con reloj.
Verde conexión aceptada, ámbar espera/límite, rojo rechazo/servicio; conservar
comprobando/pendiente/sin comprobar. No confundir preferencia con validez.
Mantener navegación de tarjetas, filtros, comprobación por sesión y datos reales.
Cambios solo visuales, sin migración ni nuevas solicitudes de comprobación.


## Inicio administrativo, accesos y comprobación de claves — 03/12/2026

Resumen en cuatro tarjetas clicables: usuarios activos/deshabilitados abren
Gestión de usuarios con estado aplicado; áreas activas abren Áreas con activos;
claves registradas abren su gestión. Barras de usuarios activos por área abren
usuarios con área/estado; una persona puede contarse en varias áreas. Incluir
Sin área registrada y conservar filtros válidos incluso si el resultado es cero.
Administración contiene Usuarios/Áreas y financiamientos/Profesionales/Claves IA.
Quitar Kits/Registrar pedido/Gestionar pedidos de esta sección; usar sus módulos.
Única acción rápida Kardex. Módulos del sistema conservan la sesión real, no
suplantan cuentas/roles. Colores del módulo al entrar, permisos del usuario real.

Claves IA: tarjetas con último estado y fecha, preferida/alternativa, acceso al
detalle. RevisionClavesSesion comprueba secuencialmente todas al entrar en la
sesión administrativa, en segundo plano y sin repetir al volver de módulos.
Identidad de sesión usa claim session_id/uid, nunca persiste tokens ni claves.
Nuevo proceso con sesión restaurada también revisa una vez. Botón explícito
permite recomprobar; recargar resumen no repite llamadas a Google. 200 significa
conexión aceptada, no cuota/OCR garantizados; 429 temporal, 408 timeout y fallos de
red separados de credencial rechazada. Sin desactivar/rotar preferencia por el
chequeo. Credenciales permanecen en Vault y la consulta la hace gemini-ia.

resumen_inicio_admin restringida a Administrador activo, sin secretos en JSON.
registrar_uso_clave_ia conserva usuario identificado por servidor y añade evento
IA a auditoria_trazabilidad, sin imágenes/prompts/credenciales. Para comprobación,
si no se confirma el registro, el servidor no informa éxito de la operación;
conservar la respuesta OCR aunque fallara telemetría en un reconocimiento.
Ver REVISION_INICIO_ADMIN_Y_AUDITORIA_2026-12-03.md para evidencia y límites.


## Edición de GTIN con cámara — 03/12/2026

En Editar medicamento, Identificación, cámara al extremo derecho del GTIN,
color/pastel Almacén. Reutilizar EscanerGtinView(devolverCodigo: true) para leer
barras/GS1 y devolver únicamente el GTIN al campo, conservando el formulario.
Cancelar no cambia el código, escanear no guarda automáticamente ni abre IA/fotos.
Mantener validaciones y control de duplicados al guardar. Sin migración.


## Movimientos: solo Limpiar filtros — 03/12/2026

Por decisión del usuario se retira Historial completo, su explicación y el modo
local sin fechas. Mantener únicamente Limpiar filtros, que restablece búsqueda,
acción, lote inicial y mes actual. La cronología consulta siempre el período
seleccionado (mes o rango) y los demás filtros. Sustituye acuerdos anteriores que
conservaban dos controles para historial/limpieza. Sin cambios de servidor.


## Movimientos, consulta de lotes y precios independientes — 03/12/2026

El selector Movimiento lista tipo_evento realmente existentes en la cronología
(facetas del servidor para producto/lote/período/búsqueda, independientes del tipo
seleccionado y de la página). Nombres legibles con mayúscula inicial y acentos;
no mostrar acciones técnicas todas en minúsculas. Historial completo es un botón
con icono y estado sólido/pastel: quita solo fechas, conserva filtros y no cambia
preferencia temporal. Limpiar filtros restablece filtros y mes actual.
Un único botón Ver movimientos del producto antes de Lotes por vencimiento;
retirar botones repetidos de cada lote. Buscador por número combinado con estados,
máximo cinco lotes renderizados por consulta; buscar afina sobre todos los lotes.

Venta se almacena en medicamentos.precio_venta, independiente de existencia de
lotes. Compra permanece por lote; Kairos separado. Retirar +6%, calculadora y
cualquier relleno automático entre esos tres valores del registro. Migración
copia una sola vez la venta explícita del último lote para compatibilidad inicial,
sin cambiar precios históricos. Nuevos medicamentos conservan la venta manual
del registro; nuevos lotes de un medicamento existente no cambian su venta vigente.
Edición con justificación, control de versión de venta y auditoría, sin tocar
lotes ni stock. No cambiar descuentos de financiamiento ni cargos ya registrados.

Eliminar la vista Ingresos y correcciones y sus accesos en Almacén/Jefatura;
conservar IngresosRepository, RPC HU024 y registros originales porque el lápiz
del Kardex usa su corrección atómica/idempotente con motivo y auditoría.
Migración migracion_venta_independiente_y_filtros_movimientos_2026_12_03.sql aplicada.


## Tarjetas de identidad del medicamento en Kardex — 03/12/2026

Catálogo y cabecera del detalle comparten CabeceraProductoKardex y el fondo
FondoMedicamentoKardex: icono medication_rounded de gran formato sobre más de la
mitad del card, inclinado y tenue, con degradado blanco/pastel según módulo.
En catálogo el fondo abarca también existencias y acciones, no solo el nombre.
Código interno copiable arriba, nombre completo con guía vertical del módulo,
laboratorio sólido con letras blancas, dos campos alineados GTIN:/R.S.: con iconos,
códigos completos y opción copiar (sin elipsis). Conservar tipografía de 14px para
nombre y 12px para valores, adaptación natural al texto largo. Fondo ignora gestos
y semántica. Mantener naranja Almacén/azul Jefatura. Sustituye las etiquetas pequeñas
anteriores de identificación; sin cambios de datos, búsqueda, permisos ni stock.


## Presentación de cabecera y lotes del Kardex — 03/12/2026

Modal Editar lote: Cancelar/Revisar cambios en una fila, mismo ancho y alto,
separación 10px; secundario pastel, principal sólido, ambos con icono. Conservar
formulario, confirmación, justificación y reglas de corrección sin cambios.
Número de lote como etiqueta/título sólido del módulo con letras blancas,
copiable; lápiz sólido del módulo con icono blanco (naranja en Almacén).
Compra y Fecha y hora de ingreso usan la misma composición: icono a izquierda,
título y valor en una columna a su derecha; valor fuerte del módulo debajo del
título, no alineado desde el icono. Retirar desplegable Datos del ingreso y
presentar fabricación/proveedor/motivo directamente cuando existan.
Cabecera del producto en detalle: nombre completo, laboratorio sólido debajo,
divisor sutil y códigos copiables; fondo blanco, borde y sombra suaves e icono
grande tenue al fondo. Este orden sustituye nombre | laboratorio en la cabecera
encuadrada; conservar composición compacta del catálogo sin encuadrar. Mantener
GTIN/R.S. en una fila y tipografía habitual. Respetar azul de Jefatura en lectura.
Solo presentación, sin migración ni cambios de cantidades/precios/auditoría.


## Cantidades iniciales históricas de lotes — 03/12/2026

El campo de cantidad ingresada no representa la suma del stock restante. Los
nuevos ingresos tienen cantidad_original/cantidad_registrada. Para históricos sin
ese dato, mostrar ingreso original según documento y total correcto, editables;
justificación y confirmación obligatorias. El servidor registra la cantidad base
declarada como conciliación histórica, sin cambiar stock al establecerla, y solo
ajusta total correcto menos base mediante HU024. Auditoría diferencia recuperación
documental de ingreso original; nunca generar una compra nueva ni atribuir una
acción a un administrador que no la realizó.

L2026-A15: recuperadas 160 unidades desde setup_sitra_luz.sql (120 Almacén + 40
Farmacia), conciliadas con 57 Almacén + 67 Farmacia + 33 tránsito + 3 retiradas.
Migración puntual con guardas, sin editar stock. Evento CANTIDAD_INGRESO_RECUPERADA
sin actor humano ficticio. No extrapolar esa cifra a otros lotes. Migraciones:
migracion_conciliacion_ingreso_historico_2026_12_03.sql y
migracion_recuperar_ingreso_semilla_amoxicilina_2026_12_03.sql.


## Dashboard de supervisión de Jefatura — 03/12/2026

Botón en el inicio, vista independiente en azul #1A3A6B. Reutilizar SeccionMenu,
calendario/fechas por cuenta y selector de áreas; tarjetas blancas simétricas,
iconos de fondo tenues, compra destacada en azul con letras blancas. Barras y dona
interactivas al tocar; tabla Área/Cantidad/Porcentaje y colores reales de áreas.
Cantidades e importes salen del servidor; mostrar incompletitud histórica, carga,
error y vacío. Alertas actuales se separan del período estadístico. Accesos al
respaldo/detalle solo lectura con la cohorte exacta, sin arrastre de pendientes.
Ver ACUERDO_DASHBOARD_JEFATURA_SPRINT_8_2026-12-02.md para fuentes y alcance.


## Kardex: resumen de cuatro tarjetas y edición integral de lote — 03/12/2026

Acuerdo más reciente: cabecera blanca con relieve suave, icono de medicamento tenue,
laboratorio fuerte con letras blancas; GTIN y «R.S.: código» copiables en una fila.
Normalizar el prefijo solo al mostrarlo, sin duplicar RS ni cambiar el valor guardado.
Quitar contador de lotes de la cabecera: Lotes es la cuarta tarjeta horizontal del
resumen Existencias del producto, después de Almacén/Farmacia/En tránsito. Quitar
los textos «Stock físico · unidad» y «Disponibles…» de ese resumen. Conservar
advertencias de conciliación. Las cifras de esas tarjetas son existencias físicas.
Cada lote recupera tres tarjetas pequeñas de existencias (StockKardex compacto),
Precio de compra del lote (costo unitario registrado), sin tarjeta de venta. Venta
se edita desde Editar medicamento como acordado; no convertir costo unitario en
importe total de compra ni reescribir importes históricos.

El lápiz abre EditarLoteKardex: número, vencimiento, cantidad total ingresada y
compra; justificación obligatoria y segunda confirmación con antes/después antes
de guardar. Sustituye el modal de solo costo y el botón Corregir cantidad con motivo.
Solo Almacén/Admin editan; Jefatura conserva lectura. La RPC editar_lote_kardex
aplica todo en una transacción con versión, idempotencia, duplicados y auditoría.
Cambiar número conserva id y vínculos del lote; cantidad ajusta solo la diferencia
mediante corregir_ingreso_lote_hu024. Aumentos quedan en Almacén; descuentos requieren
ubicación físicamente verificada y stock suficiente, sin tocar áreas ni tránsito.
Sin cantidad original inequívoca se bloquea únicamente esa edición; no inferirla
del saldo actual. Conservar datos_originales y eventos anteriores. Se permiten
fechas pasadas reales para que se detecte correctamente un lote vencido, validando
fabricación. Migración migracion_edicion_integral_lote_kardex_2026_12_03.sql aplicada.


## Ajuste de precios y detalle de Kardex — 03/12/2026

Sustituye el acuerdo anterior de editar compra/venta seleccionando lote desde
Editar medicamento: allí se edita Kairos y la venta del lote de ingreso más reciente
(fecha_ingreso, desempate por id). No mostrar selector de lote ni compra en ese formulario.
Los campos Venta y Justificación siempre se muestran: no ocultarlos por carga,
error o ausencia de lotes. Venta se habilita al cargar el lote más reciente; si no
hay lote, explicar que se requiere el primer ingreso. Kairos permanece disponible
aunque no existan lotes. El costo de compra se corrige
mediante un botón de lápiz en cada tarjeta de lote, con motivo, confirmación,
control de concurrencia y auditoría; preservar venta, cantidades e importes históricos.
Se reutiliza editar_medicamento_con_precios; no necesita otra migración.

Kardex: quitar el pie «N lotes · Stock físico» del catálogo. En el detalle, colocar
cantidad de lotes abajo a la derecha de la cabecera del producto. GTIN y registro
sanitario en una fila, códigos copiables; quitar prefijo RS/R.S. solo en la
presentación, conservar valor almacenado. Códigos largos tienen tooltip/copia completos.
Mostrar las tarjetas globales de existencias una sola vez. Cada lote usa una franja
compacta de cantidades, vencimiento destacado, compra/venta simétricos, ingreso y
movimientos; información complementaria desplegable. No repetir las tarjetas grandes.

Laboratorios: barra con Volver, sin cerrar sesión ni acciones adicionales. Papelera
naranja sólida, icono blanco; al pulsar se verifican vínculos y se informa el bloqueo
si hay medicamentos activos. No permitir eliminación de vinculados activos ni
suprimir su auditoría. El color visible sustituye aquí el estado gris de la papelera.


## Kardex, escaneo, precios y eliminación de laboratorios — 03/12/2026

Acuerdo vigente que sustituye la cabecera anterior con laboratorio en otra fila:
nombre del medicamento | etiqueta de laboratorio, con salto natural si no cabe.
GTIN se presenta como icono de barras + GTIN: + código; R.S. a su derecha, adaptando
filas en pantallas estrechas. Conservar códigos copiables y el icono grande tenue.
FEFO tiene identidad ámbar; Cadena de frío celeste hielo con icono/número oscuro.
Usar PaletaAlertasStock tanto en tarjetas del inicio como en filtros del Kardex.

Buscador del Kardex y de Nuevo ingreso de lote: campo expandido + pequeño espacio
y botón de cámara. EscanerGtinView tiene modo devolverCodigo: lee GTIN/GS1 local,
devuelve el código, lo coloca en el buscador y filtra; no consulta con IA ni abre
registro de medicamento/fotografías en ese modo. Cancelar conserva la búsqueda.
El modo habitual HU-014 sigue igual, con devolverCodigo=false por defecto.

Editar medicamento: encabezado blanco sobre naranja, secciones en boxes blancos
con CabeceraMenu y campos de código interno a ancho completo. Conservar ficha
técnica, presentación, cadena de frío, estado, GTIN, R.S. y precio de referencia.
Añadir Precios por lote: seleccionar lote, compra/venta, motivo obligatorio si
cambian los precios, y recarga de sus valores. Guardar medicamento y precios de
ese lote en una sola RPC/transacción; no propagar precios a otros lotes. Control
optimista de precios anteriores, autorización de servidor y auditoría antes/después.
No reescribir costos históricos de ingresos/consumos ni mover cantidades.
Mensaje breve «Cambios guardados.» sin emojis; distinguir escritura de recarga.

Gestionar laboratorios: papelera deshabilitada si tiene medicamentos activos.
Si no tiene activos, confirmación adaptada con cantidades de activos/inactivos,
lotes y áreas; no listar registros individuales. Servidor vuelve a validar al
eliminar. Se elimina solo la entrada del catálogo: textos de medicamentos
inactivos/lotes y auditoría se conservan. Auditoría guarda quién eliminó, nombre,
estado previo y cantidades/ubicaciones vinculadas. No agregar eliminación de
medicamentos ni de lotes como parte de esta regla.
Migración: migracion_precios_y_eliminacion_laboratorios_2026_12_03.sql.

## Kardex: cabecera, simetría y lotes sin repeticiones — 03/12/2026

Acuerdo visual más reciente: sustituye la cabecera de detalle «sin labels» por un
box blanco con icono grande tenue de medicamento y campos Laboratorio:, GTIN: y
R.S.:. Etiqueta de laboratorio pastel con icono de laboratorio y contorno del rol;
códigos con icono de ticket y acción copiar. El catálogo conserva nombre completo
y etiqueta de laboratorio, sin repetir la presentación.
Filtros rápidos de catálogo y de lotes con iconos, nombres breves y botones de
igual ancho/alto; adaptación a dos columnas con poco ancho o texto grande.
Usar FiltrosKardex; no volver a chips de anchos distintos.
StockKardex muestra tres celdas independientes de igual ancho/alto y separación
de 8px para Almacén/Farmacia/En tránsito, en catálogo, resumen y cada lote.

El resumen se llama Existencias del producto (suma de lotes); cada lote muestra
sus propias existencias una sola vez. No repetirlas en texto y otra vez al
desplegar. No repetir el número de lote debajo de su encabezado copiable.
Fecha de vencimiento destacada en bloque con calendario, fecha y estado; precios
de compra/venta en dos campos simétricos con sus iconos y unidad de precio.
Fecha y hora de ingreso: dd/MM/yyyy - HH:mm, Perú, con reloj. Al desplegar quedan
solo información complementaria/documento y acciones, sin duplicar resumen.
Se conservan datos, filtros, permisos, cantidades, precios y auditoría; sin migración.

## HU-025: entrada Kardex y consulta por lotes — 03/12/2026

Almacén renombra Gestionar inventario a Kardex y conserva los accesos de las
tarjetas con sus filtros iniciales. Jefatura reemplaza Consultar existencias por
Kardex en solo lectura, en azul; Almacén usa naranja. Farmacia y Enfermería siguen
con consulta de existencias, sin botón ni permiso de servidor para Kardex.

Reutilizar la vista de inventario como catálogo paginado (5 productos iniciales sin búsqueda, 30 por página al buscar),
una tarjeta por medicamento, con edición de medicamento solo Almacén/Administración.
Filtros combinables: búsqueda dinámica por nombre/código/GTIN/lote, laboratorio,
familia por prefijo FARM- (y sin grupo), Todos/Con stock/FEFO/Frío/Bajo stock.
El servidor filtra antes de paginar; no recortar a cinco ni depender de 500 eventos.
La lista incluye productos sin lotes/inactivos para no ocultar su historia.

Producto: box blanco con nombre · etiqueta de laboratorio y códigos copiables,
sin labels duplicados. Resumen de stock físico por Almacén/Farmacia/tránsito;
mostrar disponibles aparte porque un lote vencido/deshabilitado puede conservar
existencias físicas. Tarjetas de lotes por vencimiento con compra/venta visibles,
fechas, documento y botones de movimientos del producto o de ese lote. Agotados y
vencidos consultables. Actualizar relee producto/lotes/saldos completos.
Corregir ingreso con motivo reutiliza el flujo existente HU-024, filtrado al lote,
sin quitar idempotencia, control de versión, motivo ni auditoría.

Movimientos: vista independiente con cronología vertical descendente, códigos
copiables, origen/destino y actor de cada evento, costo/valor históricos cuando
existen. No completar costos con los precios actuales del lote. No afirmar que un
despacho ya fue recibido: cada evento muestra su propio actor.
Calendario mensual y fechas usan el período persistente de la cuenta, sin arrastre
de pendientes en eventos. Limpiar vuelve al mes actual; Historial completo es una
consulta local sin fechas que permite llegar al ingreso original y no cambia la
preferencia general. Paginación sin límite acumulado de 500.

Migración aplicada: migracion_hu025_kardex_completo_2026_12_03.sql, exclusivamente
consulta/índice/permisos. Valida roles en servidor y expone campos mínimos; no
devuelve instantáneas completas de ficha, paciente, receptor ni detalles_extra.
Comprobaciones de solo lectura fuera del proyecto: contratos, paginación, saldos
contra HU-023, Jefatura autorizada y Farmacia bloqueada, con sesión revertida.
Sin crear ni corregir existencias de prueba. Pruebas visuales/funcionales P025 siguen
pendientes del usuario; no cerrar la HU solo por análisis o consultas correctas.

## Estado de Almacén y gestión de laboratorios — 03/12/2026

Estado del Almacén General usa cuatro tarjetas simétricas en dos columnas,
pasteles naranjas con icono grande de fondo y acceso completo de tarjeta:
Medicamentos con stock → Gestionar inventario / Con stock; Laboratorios →
Gestionar laboratorios; Alertas FEFO → inventario / FEFO Crítico; Cadena de frío →
inventario / Cadena de Frío. Medicamentos cuenta IDs distintos con stock positivo;
FEFO cuenta lotes en 1–30 días y frío cuenta lotes refrigerados. No confundir
productos distintos con lotes ni presentar cero cuando falla una consulta.

Añadir Gestionar laboratorios al menú de Almacén: búsqueda automática por letras
del nombre, tarjetas y edición con AccionGestion, FAB Añadir laboratorio,
formularios naranja y botones uniformes. No añadir eliminación no solicitada.
Catálogo real importado de los nombres de medicamentos/lotes, sin modificar stock.
Alta/edición solo Almacén o Administración, validación central de duplicados por
mayúsculas/espacios/acentos. Editar propaga nombre a medicamentos/lotes actuales
y registra responsable, antes/después y cantidades afectadas en auditoría, sin
reescribir instantáneas históricas. Los formularios y OCR usan el catálogo para
incluir también laboratorios aún sin medicamentos. Migración incremental:
migracion_gestion_laboratorios_2026_12_03.sql. Mantener los contratos de texto de
las tablas existentes mediante sincronización, sin un cambio masivo de IDs.
La barra compartida debe funcionar también en MaterialPageRoute: no usar
GoRouterState.of en esas vistas. Gestionar laboratorios incluye Volver. La consulta
del contador se inicia también con una pantalla ya abierta durante hot reload,
evitando solicitudes simultáneas duplicadas. Verificada lectura de 4 laboratorios
con rol Almacén; no representar carga/error como cero.

## Dashboard de Jefatura aprobado para desarrollar — 02/12/2026

Leer [el acuerdo del dashboard](ACUERDO_DASHBOARD_JEFATURA_SPRINT_8_2026-12-02.md).
Propuesta aprobada: compras registradas, consumo al costo, actividad mensual,
pedidos de áreas por estado y dona por área con tabla Área | Cantidad | Porcentaje.
Añadir un apartado independiente Pedidos de Farmacia a Almacén del período, con
total y estados propios de abastecimiento. Incluye solo solicitudes de Farmacia,
no envíos directos iniciados por Almacén; no mezclar con pedidos de áreas.
Los pedidos del mockup son de áreas a Farmacia; no denominarlos pedidos de Farmacia
a Almacén ni mezclar ambos flujos. La sección nueva queda en Markdown, sin otro
mockup. Cifras de ejemplo: solo diseño, no HU-028 completa.

## Kardex: diseño elegido para desarrollar — 02/12/2026

Leer [el acuerdo de diseño del Kardex](ACUERDO_DISENO_KARDEX_SPRINT_8_2026-12-02.md)
antes de abordar HU-025: cabecera blanca con nombre y etiquetas de laboratorio/GTIN,
tarjetas de lotes por vencimiento con precio de compra y venta, y movimientos en
vista independiente con cronología descendente y códigos copiables.
El documento conserva los prefijos FARM- indicados por el usuario y distingue los
acuerdos del diseño de lista/filtros aún pendiente. Solo documentado, no implementado.

## Resúmenes de Almacén y Enfermería — 02/12/2026

Almacén: sustituir Total Unidades por Medicamentos con stock, contando IDs distintos
con cantidad positiva en ALMACEN; varios lotes del mismo medicamento cuentan una
vez. Quitar Lotes registrados. Son existencias actuales, no stock histórico del
mes seleccionado; reconstruir existencias históricas corresponde al futuro Kardex.
El calendario de actividad no debe presentar el stock actual como histórico.
Enfermería: quitar Resumen del servicio y las consultas exclusivas para sus tarjetas
En Farmacia/Fichas entregadas. Conservar Pedidos de mis áreas, una tarjeta por área
asignada con su nombre, color y contadores propios: Pendientes (SOLICITADO),
En preparación y Listos para recoger, cada uno abre su área y estado exactos.
Usar los mismos iconos de área de Farmacia mediante el mapa compartido de
TarjetaPendientesArea. Añadir al final una tarjeta Total por completar, celeste
sólido con icono de fondo blanco: suma los tres estados de todas las áreas,
incluidos los listos para recoger (confirmación explícita del usuario).
La tarjeta total también muestra el desglose de Pendientes, En preparación y
Listos para recoger con las mismas filas e iconos de las áreas, en blanco sobre
celeste. Cada estado abre el listado filtrado de todas las áreas autorizadas.
No contar entregados ni anulados; no añadir un total dentro de cada tarjeta de
área. Con tres áreas son cuatro tarjetas; con otra cantidad, una por área más total.

## Menú de Farmacia: consulta de existencias — 02/12/2026

Quitar los accesos Consultar kits por área y Reportes y diferencias del menú de
Farmacia. Conservar Consultar existencias como consulta de cantidades por producto
y ubicación, sin acceso al Kardex ni acciones de registro desde esa vista.
Solicitar a Almacén conserva su acceso propio. Los demás módulos conservan sus
accesos actuales hasta revisarlos con el usuario. La corrección justificada desde
el Kardex de Almacén se trabajará después; no eliminar ahora los mecanismos de
auditoría ni las validaciones o reportes de recepción existentes.

## Período general persistente por usuario — 01/12/2026

Una sola selección de mes o rango por cuenta para los listados de pedidos:
fichas de áreas, supervisión e historial personal de Farmacia, solicitudes y
recepción, y abastecimiento de Farmacia. Ambas pestañas de abastecimiento usan
las mismas fechas. Cambiar el calendario o Inicio/Fin actualiza las demás vistas
sin cambiar sus filtros propios (estado, área, búsqueda, turno, laboratorio).
La selección permanece al navegar, cerrar y volver a iniciar sesión; no cambia
automáticamente al comenzar otro mes. Limpiar filtros restablece el período general
al mes actual y limpia los otros filtros solo en el listado donde se pulsa.

Guardar por cuenta en Supabase con RPC autenticada y caché local aislada por UID;
si falla la sincronización, avisar y conservar la selección local para reenviarla
al volver a cargar la cuenta. No guardar claves ni datos clínicos en esta caché.
El servidor exige que la cuenta esperada coincida con la sesión para impedir
guardar una selección pendiente en otra cuenta al cerrar/cambiar de usuario.
Restaurar antes de consultar el listado; el detalle por ID no depende del período.
No prometer sincronización instantánea entre dispositivos: la cuenta se restaura
al iniciar sesión/abrir la app; dentro de la misma sesión las vistas sí se actualizan.

Las tarjetas del inicio mantienen el mes real actual más pendientes del anterior.
La selección general limita los listados, no cambia ese resumen operativo.
Mantener los colores de cada rol y el botón del modal llamado «Aplicar».
Migración: migracion_preferencia_periodo_usuario_2026_12_01.sql; solo preferencias,
sin cambios en stock, estados ni movimientos de pedidos.

## Punto 5: selector mensual y arrastre inmediato — 01/12/2026

Regla DEFINITIVA aclarada por el usuario: al seleccionar diciembre, listar todos
sus pedidos más SOLO los pendientes por completar de noviembre. No arrastrar
octubre ni completados/cancelados/rechazados de noviembre. La misma regla se
aplica a cada mes elegido y a las tarjetas del inicio respecto al mes real actual.
Sustituye expresamente los acuerdos anteriores de pendientes de todos los meses.

FiltroMesPedidos aparece a la izquierda de Recargar en los listados de fichas y
abastecimiento (Farmacia y Almacén); no en el detalle individual. Modal del color
de la vista, selector compartido Mes y año con meses que tienen registros según
permisos, más el actual aunque esté vacío. No añadir pestaña Todos ni opción Todos
los meses. Mes actual por defecto; elegir mes fija primer/último día y vuelve a
la primera página. Inicio/Fin actualizan la selección automáticamente; si no son
un mes completo, mostrar Rango personalizado y consultar solo ese rango, sin
arrastre. Un extremo vacío se acota al mes del otro; quitar ambos o Limpiar filtros
restablece el mes actual. Conservar los demás filtros al cambiar mes y compartir las fechas
entre vistas y pestañas de la misma cuenta, conforme al acuerdo siguiente. La ayuda del modal informa el mes de pendientes
incluido. Mantener fecha civil y límites de día en America/Lima.

Filtrar pedidos en servidor antes de transferir páginas. Abastecimiento consulta
el período elegido más su arrastre y el detalle por ID independientemente del mes;
los meses disponibles son una consulta agregada sin datos clínicos. Fichas usa
consultas de período con los permisos y ámbito personal anteriores, incluyendo
el período también en sus contadores. No modificar cantidades, estados ni auditoría.
Los resúmenes del inicio se acotan al mes actual y sus pendientes del anterior.
Evitar que una recarga del inicio de Farmacia, oculto detrás de otra ruta, cambie
el período del listado activo. Mantener período al refrescar después de acciones
y restaurarlo al volver del detalle. Refrescar historial con cada detalle recargado.

Quitar el icono Diferencias e historial en Solicitudes y recepción de Farmacia;
conservar el acceso existente en Almacén y los módulos de reportes independientes.
Migraciones aplicadas: migracion_periodos_pedidos_2026_12_01.sql y
migracion_arrastre_mensual_pedidos_2026_12_01.sql. Las firmas previas de consulta
siguen disponibles; consultas nuevas no amplían roles ni áreas autorizadas.
Verificación: flutter analyze sin observaciones; ocho comprobaciones escalares
de SQL correctas (arrastre, estados terminados, mes antiguo, cambio de año y
medianoche peruana), realizadas fuera del repositorio sin pedidos ficticios ni
movimientos. Comprobación adicional de solo lectura: contratos JSON de fichas,
historial personal, abastecimiento y meses disponibles correctos; contexto de
sesión revertido y ningún pedido modificado. La comprobación visual en la app
corresponde al usuario.

Iconos de filtros de estado: Atender pedidos de áreas ya tiene el recuadro de
referencia y se conserva. En Solicitudes y recepción y Abastecimiento de Almacén,
envolver todos los iconos de estado en recuadro pastel con esquinas redondeadas,
relleno 9, radio 10 y borde suave del mismo color. Mantener rojo semántico para
Cancelados/Anuladas, y el acento de módulo para los demás; no modificar filtros.

Estado de pedidos del listado de fichas también debe incluir su franja y todas
las tarjetas dentro de PanelFiltrosPedidos, igual que Buscar pedidos. Aplicar en
Atender pedidos de áreas y demás módulos que reutilizan FichasListadoView.
Cancelados del abastecimiento usa rojo semántico #B71C1C en icono, contador y
borde, y fondo rojo suave al seleccionarlo, como Anuladas del listado de fichas.
Conservar agrupación de cancelados/rechazados y permisos; los otros estados
continúan con el color del módulo.

## Todas las zonas de los menús dentro de su panel — 01/12/2026

SeccionMenu reutiliza el box blanco compartido y reúne CabeceraMenu, separación
12 y contenido dentro del mismo marco. Aplicar en los cinco inicios: Administración
(Administración y Vistas por rol); Farmacia (Solicitudes pendientes, Pedidos con
Almacén y Operaciones); Almacén (Solicitudes pendientes, Estado y Operaciones);
Enfermería (Pedidos de mis áreas, Resumen del servicio y Operaciones); Jefatura
(Consultas de supervisión e Historial y auditoría). También el estado inicial de
carga de avisos usa esta estructura. Quitar el doble contenedor interior de avisos;
las tarjetas individuales mantienen su diseño y las cuadrículas dos columnas.
Conservar colores de cada módulo/área, indicadores semánticos, navegación,
permisos y contadores. No envolver los banners de bienvenida degradados en otro
marco ni cambiar las barras superiores. Esta revisión abarca los menús de inicio;
no afirmar que se revisaron todos los formularios internos de la aplicación.

Estado del abastecimiento también debe estar en su box blanco: incluir encabezado,
filtro de pendientes cuando corresponda y todas las tarjetas de estado. Usar el
mismo PanelFiltrosPedidos de Buscar pedidos en Farmacia y Almacén. Bordes de cada
tarjeta de estado algo más visibles: 1.5 px al 40% del color del módulo y selección
a 2 px al 90%, conservando fondo pastel e iconos del acento correspondiente.

## Panel de filtros y paginación en una fila — 01/12/2026

PanelFiltrosPedidos contiene el encabezado Buscar pedidos, buscador, comboboxes,
fechas y Limpiar en un box blanco con relleno 16, borde suave y radio 16. Reutilizar
en Solicitudes y recepción / Abastecimiento y Atender pedidos de áreas. Mantener
separación visible 10 entre campos y quitar altura extra reservada por los
selectores de fichas (mínimo 48, dejando crecer textos largos), para igualar los
espacios con abastecimiento. No alterar formularios de registro por este ajuste.
PaginacionPedidos unifica ambos listados: Anterior, Página N de X y Siguiente
siempre en una fila, con controles flexibles, botones sólidos del acento de módulo
y contador pastel. En ancho muy reducido o texto ampliado, botones con flechas y
ayuda accesible para mantener fila y legibilidad. No reducir la escala de texto,
ni cambiar consultas/páginas/estados deshabilitados en los extremos.

## Corrección visual de filtros y fechas — 01/12/2026

En las tres vistas del punto 4, la fecha usa etiqueta flotante gris sobre el borde,
como los comboboxes. Dentro solo calendario, valor centrado horizontalmente y equis
al costado cuando hay fecha. Reservar igual espacio lateral en ambos lados para
mantener centrado el valor. Sustituye la cabecera interior con título y valor debajo.
Filtros de fichas y abastecimiento usan SelectorCatalogo compacto: relleno vertical
12, alturas mínimas 64 en lugar de 82 y separaciones de 10 entre filtros. Mantener
fuente legible y crecimiento para textos largos. Modo compacto opcional solo en
estos filtros; no compactar globalmente formularios ni cambiar sus validaciones.
Se conservan calendario español, colores de módulo, equis individuales y respuesta
automática. El selector de meses sigue pendiente como próximo paso.

## Punto 4: controles de fechas uniformes — 01/12/2026

FiltrosFechaPedidos es el componente compartido por Solicitudes y recepción de
Farmacia, Abastecimiento de Farmacia en Almacén y Atender pedidos de áreas. Se
reutiliza también donde se comparte ese listado de fichas, respetando el módulo.
Fecha de inicio / Fecha de fin en dos campos de igual ancho, calendario e icono
de quitar fecha a la derecha, valor dd/MM/yyyy completo. Dos columnas en celular
normal, una solo si el ancho o el tamaño de texto accesible lo exige. Calendario
en español y con el acento del módulo; no permitir inicio posterior al fin.
Limpiar filtros ocupa el ancho debajo, con icono y fondo pastel/borde del mismo
acento. Elegir o quitar fecha filtra automáticamente y vuelve a la primera página.
Conservar fechas civiles y calendario peruano, permisos y filtros de cada pestaña.
Este paso solo uniformiza los controles: Limpiar conserva aún su comportamiento
previo; volver al mes actual y la sincronización mensual pertenecen al próximo
punto junto al nuevo selector de mes. Inicio mantiene pendientes de todos los meses.

## Puntos 2 y 3 implementados — 01/12/2026

Corrección del usuario sobre punto 2: además de revisar los eventos, uniformizar
el historial de abastecimiento con el de fichas de Farmacia. Usar icono circular,
título y fecha, responsable en etiqueta neutra, lote/cantidad en etiquetas y
descripción/motivo debajo, con separadores finos en lugar de tarjetas grandes.
Conservar colores semánticos de rechazo, reintegro y recepción y el acento del
detalle para los demás eventos. No cambia la consulta ni inventa roles históricos.

Punto 3: en el inicio de Farmacia la cuarta tarjeta se llama Total pendiente y
suma Pendientes + En preparación + Por recibir, de solicitudes de Farmacia y
envíos directos de Almacén. Excluye completados, cancelados y rechazados; cuenta
todos los meses. Sustituye el total histórico de ajustes anteriores. Al pulsarla,
las dos pestañas abren con Solo pedidos por completar, indicado mediante una
etiqueta de filtro que se puede quitar. No reintroducir la séptima tarjeta En curso.
Seleccionar una tarjeta de estado o limpiar filtros vuelve al filtrado ordinario
de la pestaña; no cambia estados reales ni oculta el acceso a históricos. El menú
normal Solicitudes y recepción conserva su comportamiento previo.
Verificado con flutter analyze; revisión funcional/visual a cargo del usuario.
Siguientes pendientes: controles de fechas uniformes y selector mensual sincronizado
con consulta del período en servidor. Mantener inicio global de pendientes.

Punto 2 revisado por código el 01/12: el historial de abastecimiento consulta
eventos auditados de registro, preparación, despacho, recepción, cancelación,
rechazo, devoluciones y diferencias/conciliaciones vinculadas. Presenta usuario,
fecha Perú, descripción, motivo y producto/lote/cantidad cuando constan. No crea
eventos de estados que el pedido no recorrió. La petición original de este punto
era comprobar ese comportamiento; no requiere rediseño ni cambio del flujo.
Esta revisión no constituye una prueba funcional nueva. Próximo paso pendiente:
punto 3, resumen del inicio limitado a trabajo por completar de todos los meses.

Paginación del listado de abastecimiento: Anterior / Siguiente sólidos del color
principal del módulo, texto e iconos blancos (verde en Farmacia); conservar estados
deshabilitados en los extremos. Página N de X en etiqueta pastel, texto fuerte del
mismo acento a 14 px y negrita. Ajustar filas al ancho sin cortar controles.

Tarjetas de Solicitudes y recepción: código en etiqueta sólida del mismo color
que el icono de la tarjeta, con texto blanco y sin cortar el código. La acción
visible se llama Ver detalle e historial, conservando su destino y permisos.
Aplicar en el listado compartido de abastecimiento con el acento del módulo.

Etiqueta de laboratorio: sustituir el pastel con borde suave por fondo sólido
del color principal del detalle y texto blanco, manteniendo tamaño 12 y ajuste
de nombres largos. Aplicar mediante NombreProductoLaboratorio en ambos detalles;
no fijar verde si el área/origen que determina la vista usa otro color.

Aclaración visual posterior: quitar también la unidad suelta (ej. frascos) debajo
del nombre/laboratorio en el detalle de fichas. Ese dato no era presentación,
pero repetía visualmente su contenido. Mantener precios/descuentos cuando consten
y omitir por completo la fila secundaria si no hay datos de precio que mostrar.
No cambiar unidad almacenada ni cantidades.

## Notas compactas y nombre compartido — 01/12/2026

Última petición: sustituir por completo las notas de fondo verde y marco naranja,
incluida su distribución amplia en columnas. Usar aviso blanco compacto con línea
lateral de color del área de la acción (Almacén naranja / Farmacia verde); área y
fecha Perú con reloj en la primera línea adaptable, responsable debajo y motivo
completo al final. Márgenes 8, relleno 10–12, separación interna 5. No truncar notas
ni inventar responsables/fechas. Mantener la diferencia entre rechazo/cancelación
y las notas de registro, despacho y recepción mediante sus etiquetas de acción.
NombreProductoLaboratorio es el componente compartido del detalle de abastecimiento
y el detalle de fichas clínicas: nombre completo, separador y laboratorio en etiqueta
pastel del color del detalle, con ajuste natural de línea. En las fichas retirar la
presentación y laboratorio repetidos de la línea secundaria, conservando unidad,
precios/descuentos y todas las cantidades, controles, estados y distintivos de kit.
Esta petición afecta solo a esa cabecera de producto, no al flujo de preparación.

## Retoque del punto 1: etiquetas y notas — 01/12/2026

Laboratorio se presenta como etiqueta pastel con borde suave junto al nombre
del producto, manteniendo el separador y permitiendo salto natural si no cabe.
Conservar su texto completo y el color del origen del detalle. Las notas mantienen
fondo verde suave y marco naranja: Área y responsable en dos columnas adaptables,
con iconos Material y títulos pequeños; justificación a todo el ancho para evitar
columnas estrechas en textos largos; fecha/hora debajo. Pantallas estrechas o texto
ampliado pasan a una columna sin cortar valores. Sustituye la nota de cuatro filas
uniformes de texto y el laboratorio sin etiqueta del primer ajuste.

## Revisión por pasos: punto 1 — 01/12/2026

Implementado, pendiente de comprobación visual del usuario: en el detalle de
abastecimiento, nombre completo y laboratorio forman una oración Nombre -
Laboratorio, con ajuste natural de líneas y laboratorio pequeño; no separarlos
en dos bloques. Solicitado: N und. es una etiqueta completa verde de Farmacia.
Notas dentro de Datos del pedido usan un recuadro verde pastel con marco naranja
(excepción explícita del usuario), campos Área, responsable de la acción,
justificación/nota/observación y Fecha y hora de Perú. En rechazo: Área Almacén,
Rechazado por, Justificación, Fecha y hora; después de las notas previas del pedido.
Aplicar estructura a notas iniciales, despacho, cancelación y recepción cuando
existan. Mostrar identidades reales; si faltan responsable o fecha históricos,
indicarlo. La consulta incorpora el nombre del responsable de recepción mediante
la relación existente, sin migración ni cambio de acciones o permisos.

Secuencia acordada: revisar este punto antes de continuar. Pendiente para los
siguientes pasos: total del inicio como trabajo por completar (Pendientes + En
preparación + Por recibir de ambos orígenes, excluyendo completados, cancelados y
rechazados); controles compartidos de inicio/fin y Limpiar; selector de meses
disponibles, mes actual por defecto y rango personalizado sincronizado; consulta
del período en servidor. Aprobado: los resúmenes/avisos del inicio siempre incluyen
pendientes de todos los meses; el filtro mensual solo limita los listados. No
implementar esos pasos hasta avanzar con el usuario.

## Estados de solicitudes simplificados — 01/12/2026

Quitar el grupo En curso del listado de abastecimiento. En Solicitudes de Farmacia
mostrar seis tarjetas: Total, Pendientes, En preparación, Por recibir, Completados
y Cancelados. Este último sustituye el nombre visible Archivados y conserva su
agrupación de cancelaciones y rechazos, distinguidos en cada registro/detalle.
Total cuenta exclusivamente la pestaña abierta, aplicando los demás filtros de
búsqueda pero sin limitarse al estado seleccionado. Envíos de Almacén conserva
únicamente Total, Por recibir y Completados. Esto no cambia estados de negocio.

## Dos pestañas y total histórico de abastecimiento — 01/12/2026

Última corrección: quitar la pestaña combinada Todos. Mantener exclusivamente
Solicitudes de Farmacia y Envíos de Almacén, horizontales y con el mismo ancho.
La tarjeta naranja del inicio ahora se llama Total de pedidos y cuenta ambas
iniciativas en todos sus estados, incluidos completados y archivados. Sustituye
Total en curso: ya no es únicamente la suma de los otros tres contadores activos.
Al abrirla, seleccionar el filtro Total en ambas pestañas. Por recibir sigue
contando ambas iniciativas y abre con dicho filtro en las dos; si solo hay envíos
directos por recibir, seleccionar de entrada Envíos de Almacén. Los demás filtros
y la paginación se mantienen independientes al navegar, y cada pestaña conserva
sus estados aplicables. Eliminar el origen combinado del estado de navegación;
no confundirlo con el filtro Total de estados, que sí se conserva.

## Corrección del resumen de abastecimiento — 01/12/2026

Sustituye la restricción a solicitudes y el total pastel de la sección anterior:
Pedidos con Almacén en Farmacia cuenta SOLICITUD_FARMACIA y TRASLADO_ALMACEN.
Total en curso conserva la suma Pendientes + En preparación + Por recibir de
ambas iniciativas. Su tarjeta usa naranja sólido, letras/iconos blancos y marca
de fondo blanca tenue, como la inversión de Total de áreas. No cambiar fuentes.
Cada acceso abre Solicitudes y recepción, pestaña Todos, con el estado elegido.
Todos se añade solo en Farmacia; conserva las dos pestañas por origen y filtros
independientes en cada una. No cambiar roles ni permisos por este acceso combinado.
En Envíos de Almacén, los únicos estados son Total, Por recibir y Completados:
el envío directo ya se crea despachado. Quitar Pendientes, En preparación, En curso
y Archivados de esa pestaña. Quitar filtro Justificación y usar Modalidad Entrega /
Recojo; conservar turno (sí se registra), laboratorio, código/usuario y fechas de
envío. Ignorar filtros ocultos y normalizar estados incompatibles para no ocultar
envíos inadvertidamente. Las solicitudes mantienen sus filtros y estados anteriores.

## Farmacia: accesos a sus pedidos a Almacén — 01/12/2026

Retirar el aviso Recepción de Almacén / Revisar recepción debajo de las tarjetas
de áreas en el inicio de Farmacia. Conservar avisos push y el flujo de recepción.
El bloque Pedidos a Almacén sustituye Abastecimiento de Farmacia y sus contadores
mezclados con fichas de pisos. Usa encabezado, iconos y bordes naranjas de Almacén
por petición expresa; las operaciones y la navegación de Farmacia siguen verdes.
Cuatro tarjetas pulsables en dos columnas: Pendientes, En preparación, Por recibir
y Total en curso, esta última naranja pastel. Solo contar solicitudes de iniciativa
SOLICITUD_FARMACIA, de todos los usuarios; no mezclar fichas clínicas ni envíos de
iniciativa propia de Almacén. Total en curso es exactamente la suma de las otras
tres, no el total histórico. Cada tarjeta abre Solicitudes y recepción en la
pestaña Solicitudes de Farmacia y con su filtro seleccionado. EN_CURSO agrupa
Pendiente, En preparación y Listo sin confirmar; no crea un estado de negocio ni
modifica Supabase. El listado mantiene Total histórico, Completados, Archivados
y la pestaña Envíos de Almacén. Actualizar resumen al volver, recibir avisos o
retomar la app, conservando filtros dentro del listado.

## Detalle de abastecimiento y menú de Almacén — 01/12/2026

Cabecera Detalle de pedido con su código debajo para conservar legibilidad móvil.
Detalle compartido por Almacén, Farmacia y Jefatura: Datos del pedido, Medicamentos,
Insumos, Atender pedido cuando corresponde e Historial del pedido. Franjas con icono
y texto blanco, tarjetas suaves y acento del origen (Farmacia verde / envío propio
de Almacén naranja), conservando permisos y modo de solo consulta. Cada producto
presenta nombre completo y laboratorio pequeño; quitar la presentación repetida.
La sección se elige por producto en el formulario de solicitud/envío y se conserva
en el pedido, no en el catálogo. Los anteriores permanecen en Medicamentos porque
no guardaban esa distinción. No inferirla por palabras del nombre.
La nueva RPC crear_abastecimiento_secciones envuelve las operaciones existentes en
la misma transacción; respeta idempotencia e incluye las secciones en la firma local
del intento. Secciones distintas no reutilizan una misma clave. No modifica el flujo
de stock. Historial muestra eventos reales de auditoría, incluidas diferencias y
conciliaciones vinculadas, con responsable, fecha Perú, motivo y lote si constan.
Quitar exclusivamente del menú de Almacén Consultar existencias y Resolver diferencias.
Conservar Ingresos y correcciones y Gestionar inventario. Las funciones y otros
accesos a existencias/diferencias no se eliminan; abastecimiento mantiene su acceso
a reportes. No implementar ni reorganizar Kardex todavía.
Migración: migracion_detalle_abastecimiento_2026_12_01.sql, aplicada en Supabase.

## Enfermería: pedidos por área — 01/12/2026

Sustituir el aviso aislado Pedidos listos para recoger por Pedidos de mis áreas,
con franja celeste y cuadrícula adaptable de dos columnas. Una tarjeta por cada
área autorizada en el contexto del servidor, con nombre, color del área e icono
de fondo. Incluir también las áreas sin pedidos, mostrando cero real. Dentro:
En atención (Solicitado + En preparación) y Listos para recoger, ambos pulsables
para abrir Consultar y recibir pedidos filtrado por área y grupo/estado. Destacar
el contador listo con fondo fuerte del área cuando sea mayor que cero. No limitar
al usuario que creó el pedido: representar el trabajo compartido de cada área.
No duplicar estos dos contadores ni el badge de recojo en el resumen inferior o
banner. Conservar allí productos disponibles y fichas entregadas. Si tiene varias
áreas, el banner indica cuántas; no presentar solo la primera como único servicio.
Conservar datos anteriores al actualizar, avisar errores y permitir reintentar.
EN_ATENCION es solo un filtro que agrupa dos estados existentes; la migración
migracion_filtro_en_atencion_2026_12_01.sql conserva permisos, paginación y flujo.

## Carga de áreas y lectura de consumo — 01/12/2026

Farmacia muestra Solicitudes pendientes con estado de carga explícito en la
primera consulta; no ocultar temporalmente la sección y desplazar abastecimiento
hacia su lugar. Al refrescar conservar las tarjetas anteriores hasta recibir los
datos nuevos. No hay una variante antigua de tarjetas por área que deba alternarse.
En Detalle de llave, mostrar valores diarios sobre las barras y explicar que las
tarjetas resumen siete días. Solicitudes cuenta llamadas, incluidos comprobaciones
e intentos fallidos; tokens es contenido procesado informado por Google. La escala
se ajusta por métrica, por lo que no comparar alturas entre ambos modos. Cuota de
Google es informativa y enlaza a su panel; no representa saldo consultado en vivo.

## Supervisión global y responsables — 01/12/2026

Jefatura conserva Supervisar pedidos: listado global de fichas de todos los
usuarios, sin separar por pestañas de creador. Cada tarjeta muestra la etiqueta
Registro de Farmacia, Pedido del área o Registro administrativo cuando consta
el origen. Mostrar Registrado por / Solicitado por y Preparado por cuando existe.
El origen se congela en servidor al crear; no deducir el histórico a partir del
rol actual del perfil. Fichas anteriores sin constancia usan Ficha registrada;
el detalle explica que no consta el origen, conservando al usuario responsable.

Jefatura añade Historial de Almacén, azul y solo consulta. Solicitudes de Farmacia
y Envíos de Almacén incluyen todos los usuarios/estados; ambas pestañas inician
sin restricción de estado, conservan los filtros y no permiten crear ni operar.
Mostrar quién solicitó/inició y el responsable de Almacén si ya atendió. El acceso
a diferencias desde esa supervisión también es solo lectura. En el detalle de
abastecimiento el color es el del origen: Farmacia verde y envío propio de Almacén
naranja, incluso consultándolo desde Jefatura u otro módulo.

## Regreso al menú de Administración — 01/12/2026

Los accesos del menú administrativo abren con push, conservando Administración
debajo: Atrás regresa sin cerrar sesión. En las cabeceras de Farmacia, Almacén,
Enfermería y Jefatura, el administrador conserva el icono de cuadrícula con ayuda
Volver al menú de administración; funciona también si entró directamente al módulo
sin una pantalla anterior. El icono toma el color del módulo abierto y no aparece
a usuarios de otros roles. No cambiar la identidad ni los permisos al navegar.
Las confirmaciones de cambios pendientes de los formularios siguen vigentes;
no añadir accesos que salten esas confirmaciones desde formularios.

## Historial personal y fechas — 01/12/2026

Farmacia: botón Mi historial de fichas; pestañas Registradas por mí / Atendidas
por mí. Solo consulta, con filtros y contadores personales del servidor. Reutilizar
FichasListadoView y su detalle en modo soloLectura, sin acciones ni registro.
El listado y botones son verdes; el detalle conserva el color del área solicitante.
Enfermería conserva Consultar y recibir pedidos, sin duplicar su historial.

Mostrar las horas de eventos en Perú mediante FechaPeru, sin depender de la zona
del dispositivo. Mantener instantes UTC/timestamptz al guardar. Los calendarios y
vencimientos son fechas civiles; no convertirlos como si fueran horas de eventos.
Filtros por día coherentes con America/Lima en código y servidor. Las funciones
que usan CURRENT_DATE fijan el calendario peruano localmente; servidor UTC.
Ver HISTORIAL_FARMACIA_Y_HORA_PERU_2026_12_01.md.

## Abastecimiento y existencias — 30/11/2026

Almacén: acceso y listado Abastecimiento de Farmacia.
Solicitudes de Farmacia y envíos iniciados por Almacén comparten historial,
diferenciados por origen. Tarjetas breves con código, estado, origen, persona,
fecha/hora, turno, productos/unidades y Ver pedido. Detalle independiente con
productos y acciones; no desplegar el detalle completo en cada tarjeta.
Dos pestañas: Solicitudes de Farmacia / Envíos de Almacén. Esto sustituye el
selector de origen anterior. Cada pestaña conserva su búsqueda, estado, turno,
laboratorio, justificación, fechas y página al cambiar a la otra o recargar.
Los estados se eligen con tarjetas pequeñas en dos columnas: Total, Pendientes,
En preparación, Por recibir, Completados y Archivados (cancelados/rechazados).
Sus contadores respetan los demás filtros de la pestaña, sin depender del estado
seleccionado. El laboratorio selecciona pedidos que contienen algún producto de
ese laboratorio, conservando el pedido completo. No implica un nuevo tipo de producto.
Fechas inclusivas según fecha de solicitud o de envío, respectivamente; permiten
un solo extremo. Más de cuatro laboratorios usan el buscador de SelectorCatalogo.
Páginas de diez tarjetas; Limpiar filtros restablece solo la pestaña actual.
El detalle abierto desde aviso usa el mismo componente.

Quitar Enviar a Farmacia del menú principal. Nuevo envío es un botón flotante
dentro del listado de abastecimiento de Almacén; reservar espacio para no tapar
tarjetas ni paginación. Farmacia conserva Nueva solicitud. Ocultar el flotante
dentro de un detalle. El formulario existente abre Revisar envío, con resumen
de productos, cantidades, modalidad, turno y motivo. La revisión y su modal
no escriben datos. Solo confirmar el modal ejecuta el registro/despacho atómico
existente. Seguir editando/revisando conserva el formulario sin mover stock.
Después de registrar, abrir el detalle; al volver al listado mostrar Envíos de
Almacén. No introducir otro estado ni duplicar la lógica de despacho.

Tomar pedido → Preparar despacho. Almacén elige la modalidad: Farmacia recoge
activa Marcar listo para recojo; Almacén entrega activa Confirmar despacho.
Después Farmacia confirma la recepción física. Rechazar solicitud permanece con
motivo obligatorio y auditoría; conservar los permisos existentes de Almacén y
Administración. No introducir estados ni cambiar el momento del movimiento de stock.

Reutilizar ExistenciasProducto: rectángulo pastel de dos filas, dividido entre
Farmacia y Almacén; icono/título arriba y cantidad debajo. Proyección solo en la
ubicación que entrega mientras se prepara; no aumentar Farmacia antes de recibir.
Solicitado permanece como etiqueta; el contador editable usa CantidadProducto,
como las fichas. Preparado/Despachado se muestra como etiqueta tras confirmar.
En el pedido clínico usar el color del área solicitante; en abastecimiento naranja
de Almacén o verde de Farmacia según módulo. Cero es un saldo real, nunca una
sustitución de un error de consulta. No volver a introducir botones rojos/azules
fijos en acciones operativas. Conservar colores semánticos necesarios para errores.

## Recarga de consultas — acuerdo del 30/11/2026

Conservar el botón de recarga y consultar datos actuales al volver a abrir una
vista de consulta. No añadir recargas continuas mientras el usuario la utiliza.
Recargar conserva búsqueda, filtros, fechas y posición cuando sea posible;
Limpiar filtros es una acción separada. Si un filtro deja de tener coincidencias,
mostrar el resultado vacío sin ampliarlo silenciosamente a todos los registros.
En formularios conservar lo escrito; no recargar ni borrar campos automáticamente.
Las confirmaciones de cambios pendientes ya existentes siguen vigentes.
Este acuerdo sustituye la propuesta de actualización continua debatida para Sprint 8.

Acuerdos del usuario consolidados el **24/11/2026**. Consultar antes de cualquier
cambio de interfaz. Este documento registra el diseño que debe conservarse;
no certifica que todas las pantallas heredadas ya lo cumplan.

## Colores por módulo

| Módulo | Color principal | Aplicación |
| --- | --- | --- |
| Farmacia | Verde `#00796B` | Cabeceras, botones, iconos y selección de filtros; fondos verdes pastel. |
| Enfermería / Técnico | Celeste `#0277BD` | Menú, vistas, fichas y kits; pastel `#E8F5FC`, oscuro `#015A8F`. |
| Almacén | Naranja `#E65100` | Identidad de Almacén; misma estructura visual que Farmacia. |
| Jefatura de Farmacia | Azul `#1A3A6B` | Identidad de supervisión. |
| Administración | Rojo oscuro `#A32020` | Menú y pantallas administrativas; mismo tono en iconos, encabezados y botones. |

Usar tonos suaves derivados del principal para fondos, y tonos oscuros legibles
para iconos/textos sobre pastel. Las cabeceras de color usan letras e iconos
blancos. Las tarjetas de contenido conservan fondo blanco y bordes suaves.

**Fallback heredado:** `AppColors.primary`/el fallback de `TemaPedidos.colorRol` son azules. No tomar esos
fallbacks como una nueva decisión del usuario para Administración o Farmacia.
No cambiar toda la paleta global indiscriminadamente para corregir una pantalla.

## Módulo visual y permisos son cosas diferentes

- Entrar a Farmacia desde Administración debe mostrar verde aunque la identidad
  autenticada siga siendo ADMINISTRADOR.
- En componentes compartidos, la apariencia sigue el módulo desde el que se
  accede: kits verde para Farmacia y celeste para Enfermería. No crear copias de los
  kits ni de sus datos por el color.
- `TemaPedidos.rolActual(context)` resuelve el ámbito **visual** mediante la ruta
  del módulo y el origen de kits (`/kits?vista=FARMACIA` o `ENFERMERIA`), con la
  sesión como fallback. Nunca usarlo para habilitar permisos o filtrar datos.
- Los permisos reales siguen usando AuthViewModel/contexto del servidor y SQL.
- Revisar también las rutas hijas, ventanas de confirmación, filtros y estados
  de carga; cambiar solo la cabecera no completa la uniformidad.

## Excepción del detalle clínico

La vista general **Atender pedidos de áreas** pertenece a Farmacia y usa verde.
El código y la identificación del área pueden conservar su color propio.
Al abrir **Revisar pedido**, el fondo suave y la cabecera identifican el área
solicitante, manteniendo las tarjetas blancas. No extender el color de esa área
al listado general de Farmacia.

**Nueva ficha (27/11):** el formulario completo, sus iconos de campos y los
selectores de productos/kits usan el color del módulo que registra, nunca el
tema del área seleccionada. Técnico/Enfermería lo ve celeste; Farmacia verde. El
selector Otras áreas / Neonatología son dos pestañas anchas con icono, nombre y
selección marcada; solo se apilan con ancho muy reducido o texto ampliado. Las
opciones sin área autorizada siguen deshabilitadas. No usar un control vertical
estrecho ni reducir la letra para hacerlas caber. El helper de pedidos resuelve
Administración explícitamente en rojo; el fallback azul no define ese módulo.

Rojo de error, anulación y advertencia justificada es semántico: no sustituirlo
por verde solo para teñir toda la pantalla. Urgencia debe seguir siendo visible.

## Componentes y tipografía

- Reutilizar `TemaPedidos`, `CabeceraMenu`/`FranjaPedidos`, `BotonModulo`,
  `CuadriculaPanel`, `DisenoAdaptable` y componentes de stock existentes.
- Separar secciones con **franja horizontal**, color del módulo, icono y texto
  blanco, esquinas redondeadas y separación vertical. Evitar subtítulos sueltos.
- Menús en dos columnas cuando el ancho lo permite: tarjeta pastel, borde blanco,
  círculo blanco para el icono y nombre comprensible. En Farmacia, icono verde
  oscuro. No añadir descripciones ni etiquetas redundantes como «Abrir módulo».
- Conservar la tipografía y el tamaño ya usados; botones y cuerpo alrededor de
  14 px, franjas alrededor de 15 px según el componente existente. No reducir
  letras para resolver desbordamientos ni bloquear la escala de texto de Android.
- Botones con iconos adecuados, etiquetas breves, área táctil mínima de 48 px y
  separación suficiente. Separar **Revisar pedido** de los resúmenes de cantidades.
- **Acuerdo vigente:** agregar productos y aumentar cantidades usan el color
  del módulo con el «+» blanco, verde en Farmacia. Esto sustituye la solicitud
  anterior de pintarlos rojos.
- Quitar referencias HU/RF y explicaciones de implementación de los textos de
  interfaz. Conservar instrucciones necesarias para cantidades, faltantes,
  cobertura, diferencias y justificaciones.

## Campos y adaptación a celulares

- Dar ancho y alto acordes al dato: nombres, médicos, receptores y laboratorios
  largos deben poder leerse; diagnóstico y observaciones admiten varias líneas.
- Campos en una columna en teléfonos estrechos y con letra ampliada. Agregar
  columnas solo si cada campo mantiene espacio suficiente.
- Dropdowns con estilos del módulo, contenido expandido y valores válidos. No
  seleccionar un área antes de que exista en sus opciones; sincronizar el estado
  del campo al cargar catálogo, cambiar filtros o restablecerlos.
- Detalles largos deben desplazarse verticalmente. Nunca ocultar las franjas
  amarillas/negras de overflow recortando contenido o reduciendo tipografía.
- Evitar que botones flotantes tapen el último registro o las acciones.

## Comportamientos de presentación conservados

- Solicitar a Almacén: tres resultados por página, búsqueda en todo el catálogo
  cargado, anterior/siguiente y filtro de laboratorio editable con sugerencias.
  Los productos seleccionados y sus cantidades se conservan al buscar.
- Registro clínico: Neonatología / Otras áreas, usando el catálogo autorizado;
  Otras áreas muestra su dropdown. No crear áreas ni alterar permisos para el UI.
- Registrar pedido se presenta como botón flotante, con el permiso existente.
- El nombre del botón del menú coincide con el título de su vista principal.
  Los subflujos pueden tener títulos específicos que describan su acción.
- Leer una notificación no atiende un pedido. La bandeja de prueba y el flujo
  operativo son distintos; no declarar terminados los avisos automáticos reales.

## Verificación de cada cambio

Acuerdo de profesionales (27/11): solo Administración crea, edita y activa o
desactiva desde **Gestionar profesionales**, con la paleta roja administrativa.
Nombre completo, colegio/institución, número único dentro de ese colegio y áreas
múltiples. El UUID es interno; Enfermería/Farmacia buscan por nombre, seleccionan
los activos del área y no dan altas desde la ficha. Las siglas compartidas COP
no identifican por sí solas a una institución. Ver
[guía del catálogo](../supabase/GUIA_PROFESIONALES_ADMIN_2026_11_27.md).

Revisar consistencia entre inicio, destino, filtros seleccionados/no seleccionados,
modales, carga y error; considerar Farmacia abierta desde Administración y kits
desde Enfermería. Ejecutar `flutter analyze --no-pub` desde `app`. No afirmar
aceptación visual o funcional si no se observó: el usuario realiza esas pruebas.
No modificar stock, auditoría ni permisos como parte de un retoque visual.
Agrupar cambios importantes en commits y mantener este acuerdo actualizado.

## Menú de Jefatura aplicado — 27/11/2026

Se reutilizan las tarjetas en dos columnas, azul pastel, círculo blanco e icono
azul oscuro. Dos franjas azules con texto blanco separan Consultas de supervisión
y Historial y auditoría. Accesos reales: Supervisar pedidos, Consultar existencias,
Consultar kits por área, Reportes y diferencias e Ingresos y correcciones.
Se conservan los parámetros `soloLectura` de las vistas de auditoría.

La navegación compartida a `/fichas` y `/kits` conserva el ámbito visual mediante
`vista=JEFATURA_FARMACIA`, también si Administración abre el módulo. No otorga
permisos. La cabecera principal permite color de módulo explícito.

Se retiraron del inicio los indicadores numéricos fijos, la alerta de un lote de
ejemplo y los accesos que solo mostraban un snackbar, sin una pantalla real. Eso
no implementa ni cierra reportes de consumo, aprobaciones especiales o indicadores
reales de HU-028: siguen pendientes de su desarrollo y validación respectivos.
Comprobación de esta entrega: `flutter analyze --no-pub`; pruebas funcionales y
aceptación visual a cargo del usuario.


## Selectores de Nueva ficha — acuerdo del 27/11/2026

- Todos los selectores conservan tema, iconos y borde del módulo abierto.
- Hasta cuatro opciones: menú blanco, esquinas redondeadas y selección del color del módulo.
- Más de cuatro: diálogo con buscador por nombre, sin distinguir tildes, mayúsculas ni espacios; texto multilínea, desplazamiento y teclado adaptables. Profesional a cargo mantiene su buscador por nombre.
- Reutilizar `SelectorCatalogo`; mantener las opciones autorizadas y los identificadores reales.
- Procedencia del paciente es un catálogo compartido, independiente de las áreas clínicas y sus permisos. «Otra procedencia…» permite guardarla para siguientes usuarios; Supabase reutiliza el nombre canónico y audita las nuevas altas. No prometer detección de sinónimos ni errores ortográficos.


## Regla general: combobox y checkbox — 27/11/2026

Se aplica a todas las interfaces nuevas o modificadas, incluidos crear/editar y
sus modales; amplía el acuerdo previo de selectores de Nueva ficha.

- Combobox: reutilizar `SelectorCatalogo`, campos blancos con borde redondeado,
  iconos y selección del color del módulo; nombres largos sin recortar.
  Más de cuatro opciones abre búsqueda. Conservar validadores y estado del formulario.
- Checkbox: reutilizar `OpcionMultiple` para listas de opciones. Tarjeta blanca,
  borde suave, separación de 10 px; seleccionada con fondo pastel del módulo.
  Casilla redondeada del color del módulo y marca blanca; toda la fila pulsable,
  texto de 14 px con varias líneas, objetivo táctil mínimo de 48 px.
  El tema compartido `TemaPedidos` define estados marcado, deshabilitado y error.
- En Profesionales se aplica al filtro Estado, colegio y áreas de atención.
  La ampliación aprobada a continuación migra también los controles heredados
  identificados. La aceptación visual sigue a cargo del usuario.


## Unificación aprobada y aplicada — 27/11/2026

El usuario confirmó extender los estilos a los controles existentes, con pastel
según módulo, manteniendo fluidez, datos y comportamiento.

- Todos los `DropdownButtonFormField<String>` identificados pasan a
  `SelectorCatalogo`: Usuarios, catálogos administrativos, formularios de medicamentos,
  ingresos/correcciones, diferencias, transferencias, Kardex, listados/detalle de
  fichas y selectores/formularios de kits. Profesionales y Nueva ficha ya lo usaban.
- Hasta cuatro opciones: menú blanco redondeado. Más de cuatro: modal con franja,
  búsqueda por nombre, selección pastel y marca. Buscar filtra todas las opciones
  recibidas; se presentan hasta 30 filas, ampliables. No equivale a búsqueda remota
  en tablas que la pantalla original no hubiera cargado.
- Laboratorio en Solicitar a Almacén conserva búsqueda y sugerencias en el propio
  campo, fondo blanco, bordes redondeados y color del módulo: es un filtro editable.
- Checkbox de permisos y áreas de usuarios, cobertura de medicamentos y copias de
  kits usan `OpcionMultiple`. Selecciones: tarjeta blanca/pastel. Confirmaciones de
  kits: recuadro suave incluso sin marcar, manteniendo la advertencia y el texto.
- Áreas de Profesionales siguen visibles (cinco); áreas de Usuarios conservan su
  modal con búsqueda, contador y confirmación. Filtrar no borra selecciones.
- Ambos componentes resuelven el módulo visual con `TemaPedidos`; el pastel no
  depende de colores rojos/azules fijos ni cambia el rol que concede permisos.
- Conservar opciones nulas como «Todos los lotes», validación obligatoria,
  callbacks originales y estados deshabilitados. No hay migración SQL para esto.
- Verificación: análisis estático Flutter; revisión visual y funcional con el
  usuario pendiente. No cerrar historias por la unificación visual.


## Refinamiento de selección — 27/11/2026

Sustituye los contornos marcados de las tarjetas de selección anteriores:
- Fondo pastel del módulo cubriendo toda la opción seleccionada, sin contorno.
- Esquinas discretas de 8 px en opciones de menú, resultados y tarjetas checkbox.
- Campo combobox seleccionado también en pastel, sin borde en reposo; conserva
  borde de foco fino y errores visibles. No cambiar tipografía ni área táctil.
- Mantener la casilla y marca como señal adicional al color.
- Aplicado en los dos componentes compartidos; los colores se derivan del módulo.


## Acciones de gestión — acuerdo del 27/11/2026

El usuario eligió el patrón de **Usuarios**, sustituyendo la propuesta de botones
Editar sólidos: acciones de icono, redondez de 8 px, objetivo táctil de 48 px y
tooltip. **Acuerdo corregido por el usuario:** `AccionGestion` toma el color de
su tarjeta; solo usa el módulo como fallback cuando no hay paleta de tarjeta.
Editar, Ver detalle y Estado: fondo pastel e icono fuerte. Eliminar: fondo fuerte
e icono blanco. Sin fondos blancos ni bordes marcados. Deshabilitados en gris.
Este acuerdo sustituye la elección previa de color del módulo para toda acción.

- Ver detalle (ojo), Editar (lápiz) y Eliminar (papelera) en la misma fila.
- Activar/desactivar junto al nombre: check/bloqueo, pastel del módulo cuando
  está activo. Quitar etiquetas Activo/Inactivo repetidas, sin ocultar el estado.
- Papelera gris deshabilitada si existen vínculos protegidos o falta información.
  Ver detalle explica el bloqueo y muestra **cantidades por tipo y por área**;
  nunca listas de fichas ni pacientes. Una operación puede intervenir en dos áreas.
- Eliminación con modal adaptado al módulo, conteos actuales, Cancelar y Eliminar.
  El servidor vuelve a comprobar vínculos, permiso y versión antes de escribir.
- Usuarios: nueva excepción autorizada, puede eliminarse una cuenta nunca usada,
  sin inicio de sesión ni vínculos operativos; nunca la propia ni el último admin.
  Se elimina cuenta y perfil en la misma transacción y se conserva auditoría.
- Auditoría administrativa de creación/edición se conserva como instantánea y no
  cuenta por sí sola como uso clínico. Auditoría operativa y referencias sí bloquean.
- Aplicado a Usuarios, Profesionales, Áreas, Seguros y Convenios. Claves de IA usa
  los mismos botones; su borrado/rotación sigue su flujo seguro específico.
- Kits y medicamentos tienen gestiones operativas propias (variantes, ítems,
  stock, borradores); no añadirles borrado de registros clínicos por analogía.
  Este acuerdo no certifica una revisión visual completa de esas pantallas.


Refinamiento de iconos de estado: mantener la identidad del registro (usuario /
usuario deshabilitado, profesional sanitario, edificio de área, escudo de seguro,
convenio). Esto sustituye los check/bloqueo genéricos del acuerdo anterior. Estado
activo con pastel; inactivo con indicador de bloqueo y tooltip. Sin etiqueta
Activo repetida y sin colores fijos verde/rojo para indicar disponibilidad.


Las tarjetas de Usuarios conservan su paleta por rol; Áreas su tema propio;
Seguros y Convenios sus respectivas paletas. Los botones deben recibir esa misma
paleta explícitamente. Profesionales y Claves de IA mantienen rojo administrativo.
No modificar nuevamente esta jerarquía de colores sin un nuevo acuerdo.


## Estado como interruptor — 27/11/2026

Sustituye los botones de icono de activar/desactivar y las insignias de bloqueo
anteriores. Referencia visual más reciente: cápsula de 80 × 40 px con perilla
blanca de 32 px completamente dentro (margen de 4 px), ✓ activo y × inactivo.
Pista del tono fuerte de la tarjeta al activar, gris al desactivar. Animación
suave de 180 ms, respetando reducción de movimiento. Mantener 48 px
de área táctil, accesibilidad, tooltip, confirmación y bloqueo durante operaciones.
Aplica a Usuarios, Profesionales, Áreas, Seguros y Convenios mediante el componente
compartido. No cambia los iconos identificativos del registro ni sus permisos.
Por instrucción posterior del usuario, ocultar el resumen de vínculos de
«Ver detalle» de Usuarios. Conservar conteos en la confirmación de eliminación,
bloqueos, tooltip y auditoría. No volver a añadirlo al detalle personal.
El interruptor muestra el tono fuerte de la tarjeta si está activo, incluso si
no puede accionarse (por ejemplo, cuenta propia); gris significa inactivo.
La restricción de interacción se conserva y se explica en el tooltip.


Gestionar usuarios: las secciones Equipo y accesos, Buscar y filtrar y Usuarios
registrados usan `CabeceraMenu` con degradado rojo, icono/texto blanco y separación
vertical. Buscador blanco con etiqueta, iconos rojos y foco del módulo; filtros
con iconos de rol/área/orden y botón rojo sólido con texto/icono blancos. Se conserva el color de cada tarjeta
y sus acciones, sin modificar búsqueda, filtros, permisos ni auditoría.


En Gestionar usuarios se omite el contador textual «N de N usuarios» por repetir
el resumen superior. Botón Filtros rojo sólido, texto e icono blancos. Cancelar
en los modales de `SelectorCatalogo` usa botón sólido del módulo con icono/texto
blancos (rojo en Administración); no imponer rojo en los demás módulos.


## Rojo oscuro para pantallas internas de Administración — 27/11/2026

Acuerdo aprobado: unificar encabezados y botones dentro de los módulos de gestión.
Usar `PaletaAdministracion`: principal #A32020, pastel #FBECEC y degradado sutil
#A32020 → #921C1C. Botones principales del mismo rojo oscuro con texto/iconos
blancos; secundarios pastel con icono/texto oscuro. Aplicado a temas de Usuarios,
formularios, catálogos de áreas/financiamientos, Profesionales, Claves de IA y
sus selectores/modales. Cabeceras administrativas usan el mismo tono base que
los botones, sin oscurecerlo otra vez con el degradado genérico de otros módulos.

Ampliación posterior aprobada: el menú de Administración también usa esta paleta.
Se conservan los colores principales de Farmacia, Enfermería, Almacén y Jefatura. Las tarjetas conservan sus paletas y las acciones
que reciben `colorTarjeta` siguen esa identidad; esta es una excepción deliberada
respecto al rojo oscuro de la pantalla. Se conserva la apariencia del toggle.
Este acuerdo sustituye los tonos rojos vivos de los encabezados/botones internos.


## Revisión de menús y tonos por rol — 27/11/2026

- Administración: menú principal, bienvenida, iconos, franjas y barra superior
  usan #A32020, igual que sus vistas. `AppColors.adminColor` y `colorRol` ya
  apuntan a esa paleta; no queda morado como identidad administrativa.
- Almacén: se corrigieron los nueve botones que heredaban rojo; naranja #E65100.
  Gestión de inventario cambia cabecera y refresco rojos a naranja.
- Farmacia: menú verde #00796B y botones ya explícitos; se fija también su barra.
- Enfermería: rojo #C62828 explícito en barra y botones, para no depender de defaults.
- Jefatura: menú, botones y barra ya usaban azul #1A3A6B; se conservan.
- Las franjas compartidas parten del mismo tono base de los controles y degradan
  solo 8% a oscuro. Antes oscurecían 26%/12%, produciendo diferencias mayores.
- Los banners de bienvenida pueden degradar a un tono más oscuro intencionalmente.
  No confundir colores semánticos de error/stock/estado ni las paletas de tarjetas
  con inconsistencias del color del rol. Se conserva la excepción del detalle clínico.
- Revisión estática de menús y vistas principales; no equivale a haber comprobado
  visualmente todas las rutas o modales heredados de la aplicación.


## Enfermería en celeste — nuevo acuerdo del 27/11/2026

Sustituye el rojo y la paleta lavanda de Enfermería mencionados antes en este
historial. Usar AppColors.enfermeriaColor #0277BD para controles y cabeceras,
enfermeriaSuave #E8F5FC para fondos y enfermeriaOscuro #015A8F en degradados.
TemaArea.enfermeria representa el rol; no modifica el catálogo de colores clínicos.

Alcance: bienvenida, franjas y botones del menú; nueva ficha/listado/detalle desde
Enfermería, selectores y casillas compartidas; kits (consulta, creación, edición,
variantes y selector de medicamentos), existencias y notificaciones. Las tarjetas
de usuarios de Enfermería en Administración también pasan de lavanda a celeste,
incluidos sus botones y toggle. Editar kit toma el tono de su módulo, sin rojo fijo.

Se conservan el rojo de error/anulación/eliminación y los estados de stock. El
detalle clínico visto por Farmacia conserva la identidad del área solicitante;
Enfermería ve su propio detalle en celeste. No cambiar áreas, SQL ni permisos.
Pruebas visuales/funcionales con el usuario pendientes; verificar teclado y rutas
compartidas, también si Administración abre el módulo de Enfermería.


## Farmacia: pendientes por área — 27/11/2026

Bajo Solicitudes pendientes, sustituir el listado clínico por tarjetas en dos
columnas: nombre completo del área, icono grande tenue de fondo y dos conteos
separados, Urgentes y Normales. Usar verde de Farmacia, con rojo semántico solo
para urgentes mayores a cero. Nombres de 14 px, altura flexible, sin recortar;
una columna en ancho muy reducido o texto ampliado, mediante CuadriculaPanel.
Toda la tarjeta con pendientes abre el mismo filtro por área y estado SOLICITADO.

Fuente: RPC existente resumen_avisos_home, que cuenta solicitudes completas sin
paginación; Normales = cantidad total menos urgentes (no unidades de stock).
Complementar con áreas activas del catálogo excluyendo Farmacia/Almacén, para
mostrar también 0/0 y Sin pendientes, sin botón operativo vacío. Mantener áreas
con pendientes históricos aunque no estén en ese catálogo activo. Ordenar por
urgentes, total y nombre. No mezclar en las tarjetas clínicas las recepciones de
Almacén: siguen su aviso y navegación propios. Otros roles conservan sus avisos.
Sin migración, cambios de estados ni nuevas notificaciones push. Verificación
estática Flutter; apariencia y recorridos manuales pendientes con el usuario.


Refinamiento de pendientes de Farmacia: título Solicitudes pendientes sin total
general; tarjetas sin texto Ver solicitudes ni pie redundante. Permanecen
pulsables cuando hay pendientes. El nombre, icono de fondo, borde y conteo normal
usan el color propio del área (`areas.tema_color`), no verde fijo de Farmacia.
Urgentes conserva rojo semántico. Se consulta también el color de áreas inactivas
para no perder identidad de un pendiente histórico; las nuevas tarjetas 0/0 solo
se crean para áreas activas. Los avisos de otros roles no cambian.


Agregar al final de pendientes clínicos una tarjeta Total de áreas con el mismo
componente/tamaño, en modo inverso: fondo verde de Farmacia, icono tenue blanco,
texto/números blancos, total general y desglose Urgentes/Normales. Con cinco áreas
completa seis tarjetas en dos columnas. Suma solo los grupos PEDIDO_CLINICO, sin
contar recepciones de Almacén ni duplicar los totales. Es informativa, no un nuevo
botón de navegación. El número de áreas sigue siendo dinámico, no fijado en cinco.


Farmacia: separar Solicitudes pendientes en `CabeceraMenu` verde con icono,
texto blanco y acción Actualizar. Dejar 14 px antes del panel blanco que agrupa
las tarjetas; el título no va dentro del panel. Otros roles conservan su diseño.
`CabeceraMenu.accion` permite acciones de cabecera sin duplicar el estilo.


## Listado de pedidos: Estado y Buscar — 28/11/2026

Mantener dos zonas diferenciadas, con sus franjas del color del módulo.
Estado de pedidos: seis resúmenes en CuadriculaPanel, dos columnas iguales,
altura mínima de 82 px y altura equilibrada por fila, icono sobre pastel,
contador y etiqueta legible sin ancho fijo ni recorte. La selección sigue
filtrando por estado; Anuladas conserva rojo semántico.

Buscar pedidos: buscador de ancho completo con etiqueta, botón Buscar pedidos
debajo a ancho completo; filtros con iconos y mínimo común de 82 px. Eliminar
los anchos distintos 220/195/185/165/155. Una columna en celulares, dos si cada
campo dispone de al menos 220 px ajustados a la escala de texto. Alto flexible
para valores largos y accesibilidad. No reducir letra ni limitar líneas.

Reservar 80 px de viewport bajo el contenido si se permite Registrar pedido,
para mantener el FAB sin tapar controles mientras se desplaza. Se conservan
consultas, conteos, áreas autorizadas, permisos y callbacks; no hay migración.
Aplica a la vista compartida respetando verde Farmacia, celeste Enfermería y
azul Jefatura. Revisión funcional y visual del usuario pendiente.


## Confirmaciones por módulo — 28/11/2026

Cerrar sesión y eliminar: modal con CabeceraMenu del módulo abierto, icono y
texto blancos; botón principal del mismo color fuerte, Cancelar en pastel.
MensajesApp.confirmar resuelve el color visual con TemaPedidos, sin confundirlo
con permisos. SitraAppBar pasa explícitamente su colorModulo al cerrar sesión y
su icono de salida también lo utiliza, incluso al abrir otros roles desde Admin.
Eliminar mantiene advertencias, conteos y restricciones: cambiar el color del
botón no habilita el borrado ni cambia las reglas o auditoría. El rojo semántico
de errores/alertas fuera de estas acciones de confirmación se conserva.


## Login con rojo del logo — 28/11/2026

La pantalla de acceso no tiene un rol seleccionado. Usar el rojo dominante
#BD0204 del asset logo_login.png en Ingresar (texto/flecha blancos), bordes y
etiquetas de foco, iconos de campos y mostrar/ocultar contraseña. Cursor,
selección y fondos de campos usan rojo/pastel tenue, mediante Theme local.
No cambiar el tema global ni colores de roles por este ajuste de marca. Se
conservan validación de correo/contraseña, carga y autenticación existentes.


## Productos y cantidades — 29/11/2026

Reutilizar ProductoEditable y CantidadProducto en ficha y formulario de kit:
nombre completo arriba, laboratorio pequeño y una sola fila − / campo numérico /
+. Retirar y otras opciones van en el menú del producto, sin iconos sueltos entre
cantidades. Separar visualmente Medicamentos / Insumos y dispositivos sin crear
tipos nuevos. Incorporación en ficha: Desde un kit / Pedido individual;
kit deshabilitado sin plantillas activas del área. Ambos caminos conservan los
productos; reemplazar con kit pide confirmación. Modales de productos muestran el mismo catálogo en ambas pestañas; la pestaña
es la sección elegida por el usuario, con colores del módulo y diseño adaptable.
Ver [alcance y revisión pendiente](UNIFORMIDAD_PRODUCTOS_FICHAS_KITS_2026_11_29.md).


Corrección explícita del 29/11: Medicamentos / Insumos en el modal son destinos
visuales de incorporación, **no filtros por tipo del catálogo maestro**. Mostrar
los mismos resultados con los mismos criterios de búsqueda/stock en ambas;
conservar la elección al seleccionar un producto. La sección la decide el usuario.
No reasignarla automáticamente usando medicamentos.categoria. En kits, la separación se guarda por ítem en kit_items.seccion;
los históricos aparecen en Medicamentos. Opciones permite mover entre secciones
y Guardar conserva la elección y su auditoría. No cambia el catálogo maestro.


## Selección múltiple de productos — 29/11/2026

Sustituye la selección de un producto por apertura en Kits y Nueva ficha:
modal compartido con ambas listas preparadas, cantidades editables, quitar y
mover entre Medicamentos / Insumos. Cada pestaña lleva contador circular del
color del módulo en su esquina superior izquierda; cuenta productos distintos,
no suma unidades. Ambas muestran el mismo catálogo, sin filtros por tipo maestro.
Búsqueda y cambio de pestaña conservan las dos listas. Productos ya incluidos
en el formulario se señalan y no se duplican. Guardar incorpora ambas listas
al formulario; Cancelar/cerrar descarta solo lo preparado en el modal.
El guardado definitivo y auditoría siguen en la ficha/kit. Ficha individual
limita cantidad al stock de Farmacia; kits permiten faltantes con aviso, sin
reservar existencias. Se reutiliza la persistencia por ítem ya migrada.


Ajuste del selector múltiple: opciones ⋮ en botón pastel del módulo y menú
blanco con borde suave, Mover en pastel y Quitar sólido con icono/texto blancos.
Guardar sólido del módulo y Cancelar pastel, en pie fijo fuera del listado.
El selector usa su desplazamiento interno sin una segunda envoltura desplazable,
para ajustar el pie al alto real disponible, también cuando aparece el teclado.
Guardar permanece deshabilitado sin selección; incorpora las dos listas al
formulario y no sustituye el guardado definitivo de ficha o kit.
flutter analyze --no-pub sin observaciones; revisión visual del usuario pendiente.


## Cancelación de pedidos y cierre del formulario — 29/11/2026

Crear/editar ficha termina con sus acciones de limpiar/registrar o guardar;
no incluye listado de recientes. Consultar pedidos corresponde al listado.
Cancelar/anular pedido usa botón sólido y confirmación con CabeceraMenu del
mismo color de la ficha o del módulo de abastecimiento. Volver en pastel,
confirmación sólida con icono/texto blancos; motivo obligatorio y reglas de
contra-asiento/auditoría conservados. No usar rojo fijo para estas acciones.
DialogoMotivoPedido posee su controlador y lo libera al desmontarse, después
de la animación; no disponerlo al retornar showDialog ni mediante esperas fijas.
Volver retorna sin ejecutar operaciones. Durante envío asíncrono se bloquean
acciones repetidas y salida; los errores se muestran dentro del diálogo.


## Buscar pedidos: filtros automáticos — 29/11/2026

Sustituye el botón Buscar pedidos: el buscador consulta tras 350 ms sin escribir;
combobox y tarjetas de estado actualizan al seleccionar. Las respuestas antiguas
se descartan si cambió el criterio. Limpiar filtros va debajo de Turno, a ancho
completo y en pastel del módulo; limpia también búsqueda y consultas pendientes.
Mantener alcance por áreas autorizado, cantidades y colores de cada módulo.
flutter analyze --no-pub sin observaciones; prueba funcional pendiente del usuario.


## Preparación: stock antes/después y acción por estado — 29/11/2026

Sustituye los chips Despachado y Stock Farmacia en productos pendientes por:
Solicitado y Almacén arriba; cantidad editable a preparar y dos cuadros pequeños
con iconos Material (sin emojis), Ahora en Farmacia / Al entregar, debajo del
control. La proyección muestra Quedarían N o Faltan N, con aviso semántico;
no suma Almacén, no descuenta ni reserva al preparar. Al entregar se retira la
proyección y se muestra Entregado. La consulta devuelve cero si no hay existencias vigentes en Almacén. Ambas columnas se apilan con poco ancho.

Retirados Máx. disponible y No disponible. El control permite cero y hasta la
cantidad solicitada; valor inicial solicitado completo, sin recortarlo al stock.
Las cantidades ya guardadas en preparación se conservan. Reducir requiere
justificación; listo bloqueado con faltantes o todo en cero, con mensaje visible.

Una sola acción principal según estado: Iniciar preparación → Marcar listo para
recojo → Confirmar entrega/recepción según rol. Guardar avance secundario y
Cancelar siguen sujetos a permisos. Se conserva corrección histórica mediante
contra-asiento para roles ya autorizados; no se agregan permisos. Guardar avance
conserva el comportamiento existente de pasar a En preparación. Cambios locales
anteriores a Iniciar se mantienen en el formulario hasta guardar o marcar listo.

Migración migracion_detalle_stock_almacen_2026_11_29.sql aplicada: amplía la RPC de
detalle con stock vigente separado de Almacén y cambia solo la sugerencia inicial
de Iniciar, conservando validaciones de entrega, idempotencia, auditoría y FEFO.


Ajuste solicitado del 29/11: volver a mostrar Stock actual en Farmacia junto a
Solicitado y Stock en Almacén (0 si no hay stock). Los cuadros de proyección
quedan con icono Material grande como fondo tenue del color de la tarjeta
(sin ocupar una fila), título Ahora / Al entregar y cantidad o faltante debajo.
Esta corrección sustituye el icono junto al título. Se conserva el tamaño de letra y
adaptación al ancho, sin emojis. Esta preferencia sustituye la decisión previa
de omitir el chip de Farmacia para evitar repetición. No cambia inventario.


HU-004, 29/11: en Nueva ficha, el modal busca por servidor en todo el catálogo,
con páginas de 100 y Cargar más, conservando selección de ambas pestañas.
Mover solo cambia sección; no modifica identidad, cantidad ni kit de origen.
Cada componente de ficha conserva su fuente validada por el servidor; los
individuales requieren stock de Farmacia. Aplicar otra plantilla conservando
productos mantiene sus orígenes; cambiar el área elimina la acreditación de
kits del área anterior, conservando productos como individuales.


Almacén, pendientes 29/11: misma cuadrícula y tarjetas de Farmacia, con dos
cards: Farmacia (verde de Farmacia) y Total de solicitudes (invertida naranja
de Almacén, icono blanco tenue). Iconos Material de fondo, cantidades normales
/urgentes del servidor, sin texto Ver solicitudes. Encabezado naranja separado
del contenedor blanco. Mostrar ambas también con cero pendientes; conservar
la actualización y navegación originales, sin cambios en SQL de notificaciones.


Corrección posterior de Almacén, 29/11: sustituye las dos tarjetas anteriores.
Bajo Solicitudes pendientes mostrar solo Farmacia, horizontal a todo el ancho,
con nombre, cantidad única destacada e icono Material de farmacia como fondo
tenue. Color verde de Farmacia y encabezado naranja de Almacén. Sin tarjeta
Total ni conteos/etiquetas Urgentes o Normales: ese flujo no maneja prioridad.
Conservar cero real, actualización y navegación; no añadir prioridad a la base.
Esta excepción no cambia el resumen por prioridad de pedidos clínicos en Farmacia.


Último ajuste de esta tarjeta de Almacén: icono de Farmacia visible a la izquierda
sobre círculo pastel, nombre al centro y cantidad libre a la derecha, sin caja
alrededor del número ni icono de fondo en esta variante horizontal. Sustituye la
preferencia de fondo tenue para esta tarjeta; las demás tarjetas no cambian.


Diseño final solicitado para la tarjeta única de Almacén: superficie verde de
Farmacia con degradado hacia verde oscuro, icono Material grande a la izquierda
integrado como marca de fondo blanca, nombre y cantidad blancos; separador fino
antes de la cantidad, sin círculo ni recuadro del número. Alto flexible mínimo
108, espacios generosos. Esta variante sustituye el icono dentro de círculo y
no modifica el diseño de las tarjetas por áreas del menú de Farmacia.

Detalle decorativo: tres líneas curvas blancas finas al 13% de opacidad sobre
el degradado de la tarjeta única de Farmacia en Almacén, detrás del contenido
y sin interacción. Mantenerlas discretas para no interferir con la lectura.

Inversión posterior solicitada: tarjeta única de Farmacia en Almacén con fondo
blanco; nombre, cantidad, icono, separador y líneas decorativas en verde de
Farmacia (opacidades suaves para decoración). Sustituye el fondo verde y
elementos blancos, conservando composición, tamaños y navegación.

Tarjeta única de Almacén: icono medication_liquid_rounded (frasco y pastilla)
como fondo verde al 16%, ocupando el 55% izquierdo de la tarjeta y recortado
decorativamente; sustituye la cruz de farmacia pequeña. Mantener legibles
el nombre y cantidad, sin cambiar navegación ni conteos.

Tarjeta única de Almacén: título Farmacia a 16 px en esquina superior
izquierda y cantidad a 32 px abajo a la derecha, margen interior de 16 px,
sin separador vertical. Conservar fondo blanco, icono grande y líneas verdes.


## HU-005: kit seleccionado y pedido personalizado — acuerdo del 29/11

Nueva ficha debe hablar de Kit seleccionado por su nombre, sin presentar al
usuario la operación técnica de copiar una plantilla. Seleccionar kit permite
pedir su contenido de golpe; Personalizar este pedido habilita agregar/quitar
productos o cambiar cantidades. Solo si cambia el contenido se identifica como
Pedido personalizado, conservando el kit de referencia y la composición histórica.
Personalizar afecta exclusivamente a la ficha actual: no cambia ni crea plantillas.
Crear, duplicar, renombrar o guardar otro kit pertenece a Gestión de kits, nunca
al registro de una nueva ficha. Se retira cualquier propuesta de Guardar como
nuevo kit desde Nueva ficha. La copia interna/snapshot sigue siendo necesaria
para conservar pedidos anteriores cuando se modifica la plantilla.
Interfaz aplicada a Flutter el 29/11: tarjeta con nombre, área, Cambiar y estado;
productos en lectura hasta Personalizar este pedido. El estado compara cantidades,
productos y sección con el contenido seleccionado, sin depender del stock que
se refresca. Conserva origen por producto y referencia del kit al retirar ítems.
No se agregan acciones para guardar, duplicar ni crear kits desde Nueva ficha.
Cierre posterior del 29/11: confirmación final con fotografía calculada por servidor,
completo/incompleto, solicitado/Farmacia/faltante y excluidos identificados. Acciones
Volver a editar en pastel del rol y envío sólido con icono blanco. Misma presentación
en detalle histórico y Ver confirmación de cada evento; no confundir con stock actual.
El nombre y personalización quedan históricos en la fotografía. Franjas con iconos
Material, texto legible, tarjetas y scroll adaptable; cifras sin emojis.
Si cambia la disponibilidad después del modal se exige una confirmación nueva.
Los pedidos individuales conservan sus validaciones; personalizar no modifica kits.


## Detalle de llave de IA — 29/11/2026

Al seleccionar una llave se abre una vista administrativa: encabezado degradado
rojo oscuro, marca de llave tenue, franjas con icono blanco y texto legible,
tarjetas blancas en dos columnas adaptables, gráfico rojo y selector pastel.
Estado de conexión separado del último OCR y del indicador En uso/Guardada.
Verde/ámbar/rojo de estado son semánticos. Botones principales rojos/blancos;
menú de acciones con iconos rojos. Conservar fuentes del tema también en botones.
No revelar claves. Sin consumo histórico ficticio, saldo restante ni recarga
inventados: métricas de SITRA-Luz desde el despliegue y enlace al panel de Google.

## Interruptor de fotografías — 30/11/2026

Guardar fotos en galería hereda el color del tema del módulo abierto, incluida
su iconografía. Apagado por defecto; antes de las acciones dentro del mismo box
blanco. Su forma reutiliza el interruptor compartido, sin colores propios fijos.


## Detalle de pedido y filtros de fecha — 30/11/2026

Corrección explícita del usuario tras probar HU-007: el detalle del pedido
usa el color persistido del área que solicita, incluso al entrar como
Enfermería/Técnico (Neonatología roja, por ejemplo). Sustituye la excepción
anterior que forzaba celeste dentro del detalle. Fondo suave, encabezados,
iconos y acciones siguen esa área; no cambia permisos. Los menús, listados,
Nueva ficha y kits siguen tomando la paleta del módulo/rol abierto.

El nombre de bienvenida de Jefatura mantiene 20 px, como Farmacia y Enfermería,
con el icono junto al subtítulo y el nombre debajo a todo el ancho, sin encoger
la letra. Mantener azul de Jefatura.

Buscar pedidos comparte Fecha de inicio y Fecha de fin con calendario en
español y tonos del módulo, selección automática y limpieza individual o
Limpiar filtros. Corresponden a creación del pedido; ambos días inclusivos en
America/Lima. Permitir un solo extremo. Impedir rangos invertidos en el calendario
y validarlos también en servidor. Conservar el rango al paginar y al cambiar
otros filtros. Los contadores de estado siguen resumiendo el área autorizada,
independientemente de filtros/página.


## Preparación y recepción — acuerdo del 30/11/2026

La proyección Ahora / Al marcar listo se muestra solo mientras se puede editar
la preparación. Ocultarla en Listo, Recibido y Cancelado: no simular un segundo
descuento sobre las existencias actuales. Los lotes descontados siguen visibles.
Para la próxima uniformización de abastecimiento: existencias en un único
rectángulo compacto de dos filas, dividido en dos columnas Farmacia / Almacén,
con iconos y cantidades legibles. La acción principal debe distinguir entrega
y recojo; Rechazar solicitud conserva justificación y validación de permisos.

Quitar Guardar avance: acción principal evoluciona Iniciar preparación → Marcar
listo para recojo; después, solo el área dispone de Confirmar recepción.
Antes de Listo, modal de resumen con solicitado/preparado y motivo de cada
diferencia. Botón principal del color del área solicitante, secundario pastel.
Menor o mayor cantidad requiere observación individual, sin superar stock.
Listo bloquea controles y muestra Preparado por producto (ya no hay contador
editable que lo duplique). Volver/Recargar avisan cambios aún sin registrar.
Recepción usa formulario propio adaptable, identidad de quien recibe en lectura,
observación opcional y confirmación; no presenta descuento nuevo de stock.
Cancelar Listo muestra unidades a reincorporar, motivo y checkbox uniforme de
existencia física obligatorio del mismo color del área. Recibido queda sin acciones.
Los avisos conservan las paletas de sus módulos; Abrir pedido lleva al objeto
correcto y no realiza acciones. Ver VALIDACION_HU008_HU009_FLUJO_Y_AVISOS_2026_11_30.md.
