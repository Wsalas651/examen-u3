# Plan de revisión y cierre — Sprints 6, 7 y 8

Fecha base: **22/11/2026**. Actualización: **30/11/2026**.
Estado vigente: **HU-003/HU-004/HU-005 cerradas; HU-014/HU-015 aprobadas por
el usuario en celular el 30/11/2026, además de la evidencia de consola**.
**HU-006: aprobada manualmente por el usuario el 30/11/2026.
HU-007: el usuario confirma que el flujo pasó, con observación visual de color
en Enfermería. Corregida en código; falta revisar ese ajuste y la nueva
ampliación de filtros de fecha en el emulador.**
Ver [resultados HU-006/HU-007](VALIDACION_HU006_HU007_2026_11_30.md).

**Cómo leer las casillas:** en «Pruebas de consola ejecutadas», [x] significa que
se ejecutó esa comprobación y se documentó su resultado. Un diagnóstico que
reproduce un defecto no significa que el defecto esté corregido. Las casillas
P014/P015 generales permanecen abiertas cuando falta parte de su criterio.

**Archivo vigente:** este documento en `docs/contexto` del proyecto. La copia
`outputs/PLAN_REVISION_Y_CIERRE_SPRINTS_6_7_8_2026-11-22.md` se sincroniza para
vista previa. La de `work/sprint08-implementation` es una copia histórica del
22/11; no usarla para consultar resultados actuales.


**Avance HU-003 del 22/11:** los tres defectos de receptor, médico manual y
guardado/refresco están corregidos en código y la migración incremental está
aplicada/verificada en Supabase. También se reutiliza el validador del receptor al
entregar. Ver [guía de corrección y pruebas](../supabase/GUIA_HU003_RECEPTOR_MEDICO_2026_11_22.md).
Pruebas dirigidas y análisis estático aprobados. El 29/11/2026 el usuario confirmó
la validación manual; P003-2 se completó además por consola contra Supabase.
Ver el registro de aprobación al final de este documento. Las descripciones originales siguientes son el diagnóstico
base: no interpretar estos tres defectos como aún presentes en la versión corregida.

**Diseño HU-003 del 22/11:** formulario y selector individual adaptados a ancho,
texto ampliado y teclado. Se conservan tema y tamaños tipográficos existentes.
Ver [alcance y emulador de trabajo](HU003_DISENO_ADAPTABLE_Y_EMULADOR_2026-11-22.md).

**Ajuste visual HU-003 del 27/11:** Nueva ficha usa dos pestañas anchas para
Otras áreas / Neonatología y colores del módulo en todo el formulario y selectores.
Enfermería/Técnico rojo, Farmacia verde; no toma el azul del área seleccionada.
Se conservan las áreas autorizadas y la lógica de registro. `flutter analyze`
aprobado; las pruebas manuales quedaron pendientes en esa fecha. P003-1 a P003-3
fueron aprobadas el 29/11/2026 según el registro final.

**Catálogo de profesionales HU-003 del 27/11:** Administración dispone de
Gestionar profesionales: colegio, número único por institución, nombre y múltiples
áreas. Nueva ficha busca por nombre y filtra por área. Migración aplicada sin
borrar los cuatro registros previos; Administración debe completarles colegiatura
y áreas antes de P003-1. No crea usuarios ni habilita altas desde Enfermería.
Ver [guía y preparación](../supabase/GUIA_PROFESIONALES_ADMIN_2026_11_27.md).
La gestión administrativa de profesionales conserva su revisión propia; las
pruebas P003 de uso del catálogo en ficha fueron aprobadas el 29/11/2026.

**Selectores y procedencias HU-003 del 27/11:** los ocho selectores de Nueva
ficha comparten estilos del módulo; más de cuatro opciones abre buscador. Otro
permite registrar una procedencia compartida, sin duplicarla por tildes,
mayúsculas o espacios. Migración aplicada; no cambia áreas ni stock.
Ver [guía y pruebas manuales pendientes](../supabase/GUIA_PROCEDENCIAS_COMPARTIDAS_2026_11_27.md).
No se marca HU-003 aceptada por esta ampliación.

**Gestión administrativa del 27/11:** acciones uniformes, detalles con conteos por
área y eliminación protegida en Usuarios, Profesionales, Áreas y Financiamientos.
Migración aplicada sin ejecutar eliminaciones. Usuarios solo sin uso ni inicio
de sesión; auditoría preservada. Ver [guía y revisión pendiente](../supabase/GUIA_ACCIONES_GESTION_2026_11_27.md).
No acredita aceptación funcional de HU-003 ni de la gestión de usuarios.

**Productos de ficha y kits — 29/11:** métodos Kit / Pedido individual,
modal con selección por categorías existentes, tarjetas y cantidades compartidas,
y secciones visuales también en kits. Mantiene límites de stock y confirmaciones.
Ver [alcance y pasos manuales pendientes](UNIFORMIDAD_PRODUCTOS_FICHAS_KITS_2026_11_29.md).
No acredita aceptación de HU-003/HU-004/HU-005 ni HU-017/HU-018/HU-019.

**HU-008/HU-009, acuerdo posterior del 30/11:** implementado el flujo sin
Guardar avance; observación obligatoria por cantidad menor o mayor; salida FEFO
al marcar listo, recepción sin nuevo descuento y cancelación de listo con
confirmación física/motivo. Avisos operativos de áreas/Farmacia/Almacén conectados.
Consola y guía manual del flujo aprobadas por el usuario. Llegada y apertura de
la notificación aprobadas; tono elegido incluido en el APK release, escucha física pendiente.
Ver [evidencia y pasos](VALIDACION_HU008_HU009_FLUJO_Y_AVISOS_2026_11_30.md).
Este acuerdo sustituye el descuento al confirmar recepción descrito en la base
histórica del plan. No altera aprobaciones anteriores ni cierra Sprint 7 completo.

## 1. Alcance y forma de interpretar este documento

Revisión estática del código y SQL de `Sprint-08`, commit base `40d65bb`.
Incluye las funcionalidades de Sprint 6 y 7 y el primer avance de HU-025.
Las referencias remotas consultadas coinciden con los commits conocidos:
Sprint-06 `809e652`, Sprint-07 `bb44dd7`, Sprint-08 `40d65bb`.
Se revisan **15 historias**, no todas las historias de los sprints anteriores.

Fuentes de requisitos, en orden de prioridad:

1. Decisiones directas del usuario; reconocimiento y llenado por IA ya probados
   satisfactoriamente por él. No volver a describir esa función como simulada.
2. [Acuerdos de kits por área](ACUERDOS_KITS_POR_AREA_2026-10-26.md), especialmente
   solicitud, confirmación de faltantes, recepción final, cancelación y rechazo.
3. [Estado de historias y condiciones de aceptación](ESTADO_HISTORIAS_USUARIO_2026-10-13.md).
4. [Avance de HU-025](DAILY09_AVANCE_HU025_2026-11-19.md).

**Confirmado en código** significa que se leyó la implementación concreta. No
significa que esa versión de SQL esté instalada ni que la operación se haya
ejecutado en Supabase. **Por probar** no equivale a un defecto demostrado.
Durante la revisión base del **22/11** no se ejecutaron pruebas funcionales,
llamadas a Gemini, migraciones ni movimientos de stock. Las actualizaciones
fechadas posteriores sí registran implementaciones, migraciones y pruebas
autorizadas. Para HU-006/HU-007, el **30/11** se ejecutaron pruebas con datos
temporales revertidos en Supabase, 10 pruebas dirigidas de Flutter y
`flutter analyze --no-pub` sin observaciones. No equivalen a aceptación manual.

Las columnas Done del Project reflejan cierres administrativos por los dailys.
No acreditan por sí mismas la aceptación técnica de los requisitos siguientes.
Este plan no reabre issues ni modifica sus responsables automáticamente.


**Guía de ejecución por roles actualizada el 27/11/2026:** cada prueba Pxxx
indica ejecutor, destinatario/consulta, estado y preparación. La revisión funcional
al 27/11 estaba en **HU-003**; esa actualización no aprobó casillas. Al 29/11,
P003-1 a P003-3 están aprobadas y la siguiente revisión corresponde a HU-004.
Los hallazgos de código conservan su fecha base salvo actualización expresa.

### Cómo usar las cuentas y registrar una prueba

| Rol de prueba | Cuenta inicial documentada | Papel |
|---|---|---|
| Enfermería/Técnico | `enfermeria@sitraluz.pe` | Solicita para sus áreas autorizadas y confirma recepción física. |
| Farmacia | `farmacia@sitraluz.pe` | Recibe pedidos clínicos, prepara y despacha; solicita/recibe abastecimiento de Almacén. |
| Almacén | `almacen@sitraluz.pe` | Reconocimiento/ingresos y abastecimiento; no solicitante clínico ni receptor del área. |
| Jefatura | `jefatura@sitraluz.pe` | Consulta, compara historial y supervisa; no opera el consumo. |
| Administración | `admin@sitraluz.pe` | Prepara perfiles/catálogos de prueba y configuración de integración cuando procede. |

- Son cuentas documentadas, no una verificación nueva de acceso/estado/áreas en
  Supabase. Confirmar perfiles y asignaciones antes de probar; no guardar claves aquí.
- No usar Administración abriendo el menú de otro rol para acreditar permisos
  de ese rol: el color del módulo es visual, la identidad sigue siendo Administrador.
- En el flujo normal de HU-003, **Enfermería del área solicita a Farmacia**.
  Farmacia también puede capturar una ficha: es un caso alternativo, cuyo autor
  registrado será el usuario de Farmacia, no el técnico del área elegida. Anotarlo
  por separado; no sustituye la comprobación del solicitante de Enfermería.
- Verificar qué áreas tiene la cuenta de Enfermería. Si no incluye Neonatología,
  falta preparar una cuenta/asignación autorizada antes de probar ese formato;
  no asumir que la cuenta inicial cubre todas las áreas.
- Anotar para cada paso: cuenta/rol real, área, número de ficha/pedido,
  estado anterior, acción, resultado/estado posterior y dispositivo si hay dos.
- Las preparaciones de cuentas, datos, concurrencia y peticiones negativas son
  instrucciones para cuando se autorice esa prueba; no se ejecutan al editar este
  Markdown. No crear fichas masivas ni tocar usuarios, entregas o stock reales.
- Las funciones aún sin desarrollar se registran como no ejecutables; los roles
  sugeridos de PDF/Drive son propuestas, no permisos ya implementados/acordados.

## 2. Resumen por historia

| Sprint | HU | Estado frente al alcance acordado | Principal pendiente |
|---|---|---|---|
| 6 | 003 | Aprobada, 29/11/2026 | Sin pendiente de cierre en esta revisión |
| 6 | 004 | Aprobada, 29/11/2026 | Sin pendiente de cierre en esta revisión |
| 6 | 005 | Aprobada, 29/11/2026 | Sin pendiente de cierre en esta revisión |
| 6 | 014 | Aprobada por usuario y consola, 30/11/2026 | Ajuste posterior: consulta GTIN automática y acceso IA único implementados |
| 6 | 015 | Aprobada por usuario y consola, 30/11/2026 | Ajuste posterior: consulta GTIN automática y acceso IA único implementados |
| 7 | 006 | Aprobada manualmente, 30/11/2026 | Ampliación posterior: comprobar calendario/rango de fechas |
| 7 | 007 | Flujo aprobado por usuario; observación visual corregida | Comprobar color del área en detalle de Enfermería; dependencias HU-008/010 |
| 7 | 008 | Flujo aprobado por usuario y consola | Confirmar sonido del APK actualizado; llegada y apertura aprobadas |
| 7 | 009 | Aprobada por usuario y consola | Justificación adaptable y botón pastel implementados y automatizados |
| 7 | 010 | Flujo aprobado manualmente; revisión técnica complementaria aprobada | Recepción repetida, receptor inactivo y valores históricos comprobados |
| 7 | 011 | Guía manual y reglas de cancelación aprobadas | Pendiente distinguir visualmente Rechazar de Cancelar; auditoría ya los distingue |
| 8 | 025 | Primer avance implementado | Lotes, valores históricos, paginación y conciliación |
| 8 | 026 | Pendiente de desarrollo | Exportación real y aceptación del formato oficial |
| 8 | 027 | Pendiente de desarrollo | Autorización/destino Drive, subida, reintentos y duplicados |
| 8 | 028 | Menú uniformizado; dashboard real pendiente | Implementar indicadores verificados; las cifras fijas ya se retiraron |

## 3. Reglas ya acordadas: no volver a inventarlas

- Cada área tiene sus plantillas de kits. El CRUD de plantillas no equivale al
  pedido: el pedido se materializa en una ficha enviada a Farmacia.
- Copiar un kit no modifica su plantilla ni las cantidades de fichas anteriores.
- Se permite pedir/entregar incompleto, informando qué falta. Almacén y tránsito
  no son stock disponible de Farmacia.
- Antes del envío se confirma completo/incompleto y se conserva esa decisión
  con cantidades, fecha/hora y responsable en historial/auditoría.
- Farmacia recibe la solicitud y prepara. El área confirma recepción física.
  Son actos diferentes y deben distinguirse en datos, permisos e historial.
- Solo lo efectivamente entregado y recibido se considera consumo operativo.
  No contabilizar cobro ni uso clínico efectivo por el simple hecho de entregar.
- Después de la recepción final el pedido queda consultable y sin modificaciones.
  No devolver stock por una anulación administrativa de un consumo confirmado.
- Cancelación del solicitante y rechazo de Farmacia requieren justificación y
  eventos diferenciados.
- Jefatura consulta y supervisa; Almacén no debe obtener acceso clínico global
  por una diferencia entre pantalla y SQL.
- La consulta de stock no reserva unidades por sí sola. **Acuerdo del 30/11:**
  marcar listo separa/descuenta unidades de Farmacia por FEFO; recibir no vuelve
  a descontar. Cancelar antes del recojo requiere confirmación física de Farmacia
  y motivo para reincorporar exactamente esos lotes. No se anula después de recibido.
- No hay Guardar avance. Cantidades/notas definitivas se registran al marcar
  listo. Menos o más que lo solicitado requiere observación por producto;
  nota general no reemplaza ese motivo. Exceso permitido solo dentro del stock.

## 4. Sprint 6 — revisión por historia

### HU-003 — Registrar ficha General o Neonatología

**Existe:** formulario de ambos formatos, área/turno/prioridad, financiamiento,
médico, receptor, cabecera e ítems mediante una RPC transaccional; edición de
SOLICITADO y auditoría. [Formulario](../../app/lib/features/fichas/presentation/views/registro_ficha_view.dart#L362).

**Confirmado / por corregir:**

- [x] Añadida validación central de receptor activo, rol ENFERMERIA y pertenencia
  real al área, reutilizada al entregar. Corregido el respaldo del formulario que
  ofrecía personal de otras áreas. Migración aplicada y verificada en Supabase.
  [Corrección](../supabase/migracion_hu003_receptor_medico_2026_11_22.sql).
- [x] Médico obligatorio del catálogo activo en formulario y SQL; retirada la
  entrada manual. No se modifican fichas históricas, pero su edición requiere
  seleccionar un médico válido si antes tenían un nombre libre.
- [x] Separado el fallo de guardado del fallo posterior de refresco de lista/stock.
  Un guardado confirmado conserva su número y muestra advertencia de actualización,
  sin reenvío. Se mantiene el identificador de reintento ante un fallo de guardado.

**Pruebas aprobadas — 29/11/2026:**

- [x] P003-1: **Ejecuta:** Enfermería/Técnico del área solicitante.
  **Recibe / consulta:** Farmacia consulta la ficha recibida; Jefatura comprueba datos e historial.
  **Partida:** Crear primero General y luego Neonatología. Cuenta activa autorizada para cada área, profesional de catálogo con colegio/número y áreas completados por Administración, receptor válido y productos de prueba. Si la cuenta de Enfermería no tiene Neonatología, revisar la asignación antes; no sustituir silenciosamente al solicitante por Farmacia.
  **Comprobar:** registrar una General y una Neonatología con datos de prueba; comprobar valores guardados y visualizados en Farmacia/Jefatura.
- [x] P003-2: **Ejecuta:** Enfermería/Técnico registra; Administración prepara perfiles exclusivamente de prueba.
  **Recibe / consulta:** Farmacia y Jefatura comprueban que no apareció una ficha incompleta.
  **Partida:** Borrador sin guardar; receptor de otra área, inactivo o con rol no permitido. Primero comprobar que no se ofrezca en UI. Para demostrar rechazo del servidor hace falta una petición controlada externa al proyecto; no manipular usuarios reales. Ejecutada por consola el 29/11/2026 con autorización expresa, fixtures revertidas y rol authenticated.
  **Comprobar:** receptor de otra área, rol no permitido o desactivado: rechazo también en servidor, sin cabecera/ítems/auditoría parciales.
- [x] P003-3: **Ejecuta:** Enfermería/Técnico, autor de la ficha; Farmacia inicia preparación en un segundo momento.
  **Recibe / consulta:** Farmacia consulta; Jefatura revisa duplicados e historial.
  **Partida:** Ficha propia SOLICITADO. Probar edición/reintento en ese estado; después Farmacia pasa a EN_PREPARACION y el solicitante vuelve a intentar editar. Anotar número e identificador de reintento.
  **Comprobar:** editar SOLICITADO; después de preparación debe bloquearse. Reintentar un guardado con el mismo identificador: una sola ficha.

**Definido el 27/11:** gestión del catálogo exclusivamente por Administración; selección por nombre, colegio/número únicos y múltiples áreas. No se admite nombre libre ni alta desde la ficha por el técnico.

**Evidencia del cierre:** P003-1 y P003-3, y la comprobación visual de P003-2,
confirmadas por el usuario. Rechazos de servidor P003-2 aprobados por el agente:
otra área, inactivo y rol incorrecto, SQLSTATE 22023, sin escrituras parciales.
Ver [resultado y límites de P003-2](../supabase/RESULTADO_P003_2_RECEPTORES_2026_11_29.md).
No se atribuyen al agente las pruebas manuales ni se cierran otras historias.

### HU-004 — Seleccionar medicamentos e insumos con stock

**Existe:** selector múltiple con listas manuales Medicamentos/Insumos,
cantidades positivas, productos activos y selección individual con stock.

**Confirmado / corregido — 29/11/2026:**

- [x] Excepción de faltantes validada en servidor: kit_origen_id por componente,
  pertenencia a plantilla válida del área, compatibilidad histórica controlada y
  normalización del payload auditado. Mezclar kits conservando componentes y
  cambiar cantidades/sección conserva el origen por producto. Los añadidos
  individuales requieren stock. Migración aplicada sin reescribir fichas antiguas.
- [x] Búsqueda remota paginada de todo el catálogo activo, incluyendo laboratorio,
  con Cargar más y selección conservada. Stock validado por ID concreto en lugar
  de buscar dentro de las primeras 500 filas; consulta de IDs al actualizar o
  enviar el borrador y revalidación dentro de la RPC transaccional.

[Alcance, migraciones y límites de la verificación](../supabase/GUIA_HU004_STOCK_Y_ORIGEN_KIT_2026_11_29.md).
flutter analyze --no-pub sin observaciones. No se aprobaron P004 por corregir código.

**Por probar:**

- [x] P004-1: **APROBADA por confirmación manual del usuario, 29/11/2026.** **Ejecuta:** Enfermería/Técnico, desde el registro de una ficha.
  **Recibe / consulta:** Farmacia consulta únicamente si el registro válido termina guardándose.
  **Partida:** Borrador General o Neonatología del área autorizada. Productos de prueba con stock disponible, sin stock, vencido/inactivo y existencias solo en Almacén o tránsito; registrar disponibilidad inicial.
  **Comprobar:** producto sin stock, cantidad cero/negativa, mayor que disponible, lote vencido/inactivo y existencias solo en Almacén/tránsito: rechazo correcto.
- [x] P004-2: **APROBADA por consola, 29/11/2026.** **Ejecuta:** Sesión de Enfermería/Técnico, mediante petición controlada por terminal.
  **Recibe / consulta:** Servidor debe rechazar; Jefatura puede comprobar ausencia de registros parciales.
  **Partida:** Entorno/datos de prueba, petición de registro alterada y sin kit autorizado. Preparar el script fuera del repositorio; la identidad debe ser la del rol que solicita, sin service_role que omita sus permisos.
  **Comprobar:** petición modificada con `origen_kit=true` sin kit válido: no saltar la restricción. Comprobación por terminal en carpeta externa al proyecto.
- [x] P004-3: **APROBADA: servidor real y pruebas de widgets de la interfaz, 29/11/2026.** **Ejecuta:** Enfermería/Técnico selecciona; Farmacia opera stock de prueba desde otro dispositivo.
  **Recibe / consulta:** Enfermería vuelve a consultar disponibilidad; Jefatura puede verificar movimientos.
  **Partida:** Producto fuera de las primeras páginas y borrador aún no enviado. El usuario autorizó la alternativa por consola sin dos emuladores: entrega FEFO real de prueba en servidor (revertida) y cambio 5→2 controlado en pruebas de widgets del formulario.
  **Comprobar:** producto fuera de las primeras páginas, reconsulta visual, validación antes de enviar, rechazo de cantidad antigua y conservación del borrador ante consulta fallida. Servidor e interfaz aprobados por separado; no se afirma prueba integral de dos dispositivos.

**Decisión confirmada e implementada el 29/11:** origen por producto, conservado
al mezclar A/B o mover entre secciones. Las cantidades son editables; los productos
manuales requieren stock en Farmacia. No se prohíben variantes ni se modifica el
kit original. La excepción de faltantes de kits acreditados sigue requiriendo
confirmación; la confirmación final detallada y su fotografía siguen en HU-005.

**Evidencia del 29/11:** [P004-2 y comprobación de servidor de P004-3](../supabase/RESULTADO_P004_2_3_SERVIDOR_2026_11_29.md).
P004-2 rechazó cuatro fuentes inválidas sin datos parciales. P004-3 encontró un
producto después de los primeros 500, aceptó el stock inicial 5, ejecutó entrega
FEFO de 3 y rechazó una solicitud desactualizada de 5 al quedar 2. Todo revertido;
secuencia de fichas sin cambios. La prueba alterna roles dentro de una transacción:
el refresco y bloqueo de la interfaz se comprobaron después con tres pruebas de widgets; no se afirman dos conexiones concurrentes.

### HU-005 — Aplicar kit a la ficha

**Existe:** kit seleccionado por nombre, personalización exclusiva del pedido,
composición independiente, mezcla de ítems y selector de kits del área con
confirmación al seleccionar con faltantes.
[Copia](../../app/lib/features/fichas/domain/ficha_borrador.dart#L190).

**Implementado y comprobado el 29/11/2026:**

- [x] Confirmación final antes de enviar con stock actualizado de Supabase,
  solicitado/disponible/faltante, pedido completo/incompleto y Volver a editar.
  Guardar exige esa confirmación y rechaza cambios posteriores de disponibilidad.
- [x] Fotografía calculada por servidor en `solicitud_datos.confirmacion_kit`:
  cantidades, exclusiones, nombre, composición base, personalización, actor y fecha.
  Conservada también en auditoría. Farmacia/Jefatura ven el resumen histórico;
  los eventos correspondientes ofrecen Ver confirmación. El booleano existente
  `confirmar_faltante_kit` se mantiene como consentimiento de faltantes.
- [x] Productos deshabilitados identificados al seleccionar y en el diagnóstico
  final, con cantidad excluida; no se consideran disponibles ni se piden activos.

**Pruebas completadas:**

- [x] P005-1: **Ejecuta:** Enfermería/Técnico del área aplica el kit y registra la ficha.
  **Recibe / consulta:** Farmacia consulta la copia recibida; Jefatura compara historial.
  **Partida:** Plantilla activa del área y productos de prueba. Guardar número/composición de ficha; luego editar la plantilla con una cuenta autorizada para gestionarla. No confundir CRUD de plantilla con envío a Farmacia.
  **Comprobar:** aplicar kit, modificar cantidades/agregar/quitar; guardar ficha, editar luego la plantilla y comprobar que la ficha conserva su composición. **Resultado 29/11:** guardado manual confirmado por el usuario; dominio y servidor aprobados por consola. Composición y nombre históricos conservados; observación de nombre corregida en este cierre.
- [x] P005-2: **Ejecuta:** Enfermería/Técnico solicita; Farmacia genera un cambio controlado de disponibilidad en otro dispositivo.
  **Recibe / consulta:** Farmacia debe ver los faltantes confirmados en la ficha; Jefatura consulta auditoría.
  **Partida:** Kit completo al copiar y con faltantes antes de enviar. Distinguir la confirmación al copiar de la confirmación final de envío; si esta última falta, registrar pendiente y no aprobar por el primer diálogo.
  **Comprobar:** kit completo al seleccionar e incompleto al enviar: modal actualizado, decisión expresa y faltantes persistidos; no acreditar stock de Almacén. **Resultado 29/11:** aprobada por RPC real y cuatro pruebas de widgets; se rechaza confirmación desactualizada y se conserva fotografía auditada. Alternativa por consola autorizada, sin dos emuladores.
- [x] P005-3: **Ejecuta:** Enfermería/Técnico del área A; una cuenta autorizada prepara un kit inactivo/de otra área de prueba.
  **Recibe / consulta:** Farmacia/Jefatura consultan únicamente la ficha histórica que corresponda.
  **Partida:** Una plantilla del área B, una deshabilitada y una ficha histórica ya creada. No conceder área B solo para conseguir que aparezca; comprobar precisamente la restricción.
  **Comprobar:** kit de otra área o deshabilitado: no usarlo para nueva ficha; comprobar edición histórica según las reglas del servidor. **Resultado 29/11:** rechazo de ambos y conservación de origen histórico en SOLICITADO aprobados por RPC autenticada; fixtures revertidas.

- [x] Conservar el nombre del kit al solicitar: congelado en la fotografía para
  nuevos pedidos; cambiar la plantilla no altera la etiqueta histórica. Sin
  reconstruir datos antiguos que no tenían fotografía.

**Cierre 29/11:** [Informe final HU-005](../supabase/RESULTADO_P005_CIERRE_2026_11_29.md).
Desarrollo solicitado y P005-1/P005-2/P005-3 completos mediante la alternativa
por consola autorizada. Migración aplicada, cuatro widgets aprobados y análisis
sin observaciones. La validación manual del nuevo aspecto queda disponible al
usuario. Siguiente historia en el orden de este plan: **HU-014**.

### HU-014 — Reconocimiento GTIN/fotografía

**Actualización inicial 29/11:** seis claves aceptadas para listar modelos; en
ese primer intento no se obtuvo OCR exitoso (503/tiempo de espera y 404).
**Prueba posterior con las fotos reales del usuario:** segunda clave con
`gemini-2.5-flash` sí extrae Kalium y Epinefrina (HTTP 200). Primera: 404/503.
La fecha de Epinefrina fue leída como 2029, pero la foto dice 07-2028; revisión
manual pendiente. [Resultado real y campos del formulario](../supabase/RESULTADO_HU014_FOTOS_REALES_2026_11_29.md).
Pruebas locales de GS1 y JSON ejecutadas. Prompt conservado por instrucción del
usuario; ejemplo corregido a 8MG/2ML, sin campos adicionales. No cerrar P014.
[Informe y pruebas del celular](../supabase/REVISION_HU014_HU015_Y_PRUEBAS_CELULAR_2026_11_29.md).


**Existe y usuario confirma funcionamiento:** escaneo local GS1/GTIN, lectura de
fotografías con Gemini y llenado de campos; catálogo y borrador local ante fallos.
[Servicio](../../app/lib/features/almacen/data/services/medicamento_ia_service.dart#L461).

**Pruebas de consola ejecutadas — HU-014:**

- [x] **C014-01 — GS1:** GTIN/EAN equivalente, lote y vencimiento mediante el parser real.
- [x] **C014-02 — Fotos reales:** segunda clave extrajo Kalium (3 caras) y Epinefrina
  (2 caras). Se probó la transformación con `fromStructuredJson`, que alimenta
  el formulario. **Resultado observado:** el año de Epinefrina salió 2029 en vez
  de 2028; el reconocimiento se ejecutó, pero ese dato no se aprueba.
- [x] **C014-03 — JSON:** respuesta estructurada válida interpretada y texto
  inválido rechazado, sin guardar un medicamento automáticamente.
- [x] **C014-04 — Credencial/cuota:** 401/429 simulados en el flujo real; fotos y
  borrador conservados, `extraidoPorIaReal=false`. Prefijo de cuota corregido;
  ya no se presenta como credencial rechazada.
- [x] **C014-05 — Timeout:** fallo de transporte simulado, sin inventar nombre ni
  declarar éxito OCR; conserva foto y código. Ahora informa tiempo de espera,
  separado del rechazo de credenciales y de la cuota.
- [x] **C014-06 — Sin red con fotos:** la excepción recuperable conserva fotos,
  GTIN, lote y vencimiento; no hace peticiones.
- [x] **C014-07 — Sin red sin fotos:** corregido y regresión aprobada; se conserva
  el código GS1 completo, su lote y vencimiento al construir el borrador.
- [x] **C014-08 — Catálogo tras fallo IA:** origen identificado como Catálogo
  Maestro Supabase; no se declara una extracción IA exitosa.
- [x] **C014-09 — Normalización:** corregida y probada. Datos ausentes quedan
  pendientes, sin Tableta/X 1/confianza alta inventadas. Fechas imposibles
  rechazadas tanto en IA como GS1; mes/año conserva la regla de fin de mes.

**Evidencia:** [fotos reales](../supabase/RESULTADO_HU014_FOTOS_REALES_2026_11_29.md),
[flujo de errores](../supabase/VERIFICACION_PENDIENTES_HU014_HU015_2026_11_29.md).
C014 son subcomprobaciones, no historias nuevas ni ampliación del prompt.

**Por corregir / completar:**

- [x] Llamada directa sustituida por `gemini-ia`, función autenticada desplegada
  el 22/11/2026. Solo Administrador y Almacén activos pueden invocarla; utiliza
  Vault sin devolver la credencial al móvil. Se mantiene el prompt multimodal
  y la normalización existentes. Retirado el respaldo sin implementación.
- [x] Ejecutadas por consola las comprobaciones del flujo de clave inválida,
  cuota, timeout, sin red y catálogo tras fallo: fotos y borrador recuperables;
  éxito de catálogo no se declara extracción IA. Ver informe del 29/11.
- [x] Prefijo de cuota corregido y timeout diferenciado; probado en el flujo real
  con transporte simulado, sin perder código ni fotografías.
- [x] Conservados lote/vencimiento GS1 offline sin fotografías; regresión aprobada.
- [x] Valores ausentes distinguidos mediante campos pendientes/avisos; fechas
  imposibles rechazadas. Sin campos nuevos al prompt ni stock recibido prellenado.
- [x] Rotación automática de llaves guardadas ante rechazo, cuota, timeout o fallo
  temporal; preferida primero, una vez por llave y con espera total limitada.
  Comprobar una llave seleccionada no rota. Solo modelos Flash para OCR.
- [x] La comprobación de Claves de IA informa conexión aceptada, sin prometer OCR
  exacto por listar modelos. Cada llave abre estado y consumo, con último OCR
  separado. Desplegado el registro de métricas y comprobación por llave el 29/11.
  [Detalle y evidencia](CONSUMO_Y_ESTADO_CLAVES_IA_2026_11_29.md).

[Verificación detallada y límites](../supabase/VERIFICACION_PENDIENTES_HU014_HU015_2026_11_29.md).

**Estado y responsable de las pruebas:**

- [x] P014-1 — **Aprobada en celular por el usuario el 30/11/2026.** Consola: fotos reales de Kalium/Epinefrina y
  transformación al formulario comprobadas; año incorrecto de Epinefrina registrado.
  **Agente: completado** el llenado y corrección del formulario real, modal,
  vuelta a corregir, confirmación, envío único y lectura del inventario con transporte simulado.
  **Usuario, rol Almacén, en celular:** cámara real, permiso Android, enfoque del
  código/empaque, galería y retorno al cancelar una captura conservando las otras.
- [x] P014-2 — **Consola y prueba física sin conexión aprobadas por el usuario el 30/11/2026.**
  401, 429, timeout, rotación, sin red, recuperación GS1/fotos y catálogo/IA
  comprobados. Datos incompletos quedan pendientes; fecha inválida no se normaliza.
  Las regresiones de los defectos anteriores ya están aprobadas.
  **Usuario, rol Almacén, en celular:** modo avión real y recuperación en la misma
  pantalla, permisos/cámara/galería y lectura de una foto físicamente borrosa.

**Decisión opcional:** persistir borradores tras cerrar la app es alcance adicional
si se solicita; conservarlos durante el flujo ya es requisito.

### HU-015 — Revisar, corregir y guardar extracción

**Actualización final 29/11:** ingreso completo atómico para medicamento nuevo
**y existente**, categoría, lote, stock y auditoría. Si falla el lote, se revierten
los cambios del medicamento. Se mantienen múltiples lotes por producto, cada uno
con su cantidad/vencimiento/documento/costo; lote repetido bloqueado, stock inicial
solo en Almacén. Formulario, cancelación/confirmación, reintento y doble toque
comprobados por consola. Persisten solo pruebas físicas/revisión humana OCR.
[Informe, límites y lista del celular](../supabase/REVISION_HU014_HU015_Y_PRUEBAS_CELULAR_2026_11_29.md).


**Existe:** formulario editable, categoría, revisión antes del guardado y RPC
atómica de lote/stock HU-024. La rama completa para un medicamento existente
actualiza metadatos por separado y aún necesita unificación. La IA no registra
directamente sin revisión.
[Guardado](../../app/lib/features/almacen/presentation/views/registro_medicamento_view.dart#L884).

**Pruebas de consola ejecutadas — HU-015:**

- [x] **C015-01 — Persistencia RPC:** campos corregidos guardados y consultados,
  stock inicial solo en Almacén y auditoría con usuario; datos temporales revertidos.
- [x] **C015-02 — Duplicados:** otro ingreso del mismo lote se rechaza.
- [x] **C015-03 — Idempotencia servidor:** la misma operación devuelve el mismo
  lote; la misma clave con contenido distinto se rechaza.
- [x] **C015-04 — Idempotencia cliente:** después de un corte simulado, el
  repositorio reintenta conservando `p_operacion_id`.
- [x] **C015-05 — Entrada inválida:** la RPC rechaza cantidad inválida sin dejar
  medicamento/lote/stock creados parcialmente.
- [x] **C015-06 — Vault y permisos:** secreto sintético cifrado; listado solo de
  metadatos; solo Administrador configura; los clientes no obtienen la clave.
- [x] **C015-07 — Limpieza local:** se eliminan las preferencias antiguas de clave
  y visibilidad, probado con almacenamiento simulado.
- [x] **C015-08 — Atomicidad de la rama existente:** corregida. Flutter envía una
  RPC; SQL revierte metadatos/categoría si falla el lote. Se comprobaron dos lotes
  independientes, cantidades/vencimientos, auditoría antes/después y doble toque.
- [x] **C015-09 — Función de IA:** nueve pruebas Deno del código con adaptadores:
  rol/sesión, selección de llave solo Admin, métricas sin secreto/contenido,
  cuota/timeout, rotación por rechazo/cuota/timeout, fin de alternativas,
  comprobación seleccionada sin sustitución y preservación ante fallo de métricas.
- [x] **C015-10 — Panel por llave:** cuatro pruebas de interfaz real: estado,
  consumo/vacío, actualización de metadatos y ancho 320 con texto ampliado.
  SQL comprueba permisos, siete días/agregados y reinicio de comprobación al editar.

**Evidencia:** [servidor/validaciones](../supabase/REVISION_HU014_HU015_Y_PRUEBAS_CELULAR_2026_11_29.md),
[reintentos y defectos](../supabase/VERIFICACION_PENDIENTES_HU014_HU015_2026_11_29.md),
[panel y pruebas](CONSUMO_Y_ESTADO_CLAVES_IA_2026_11_29.md).
C015 son subcomprobaciones, no nuevos requisitos.

**Confirmado / por corregir, compartido con HU-014:**

- [x] Credenciales múltiples cifradas en Supabase Vault; metadatos y fechas
  separados. La app no obtiene el secreto. Gestión exclusiva de Administrador
  por ruta, vista y RPC; Almacén solo utiliza reconocimiento autenticado.
- [x] Retirados diálogo anterior, mostrar/ocultar y lectura/escritura de claves
  en preferencias y auditoría. Se limpian preferencias antiguas al iniciar.
  Guardado con resultado real, controles bloqueados durante la operación y
  refresco separado del resultado de persistencia.
- [x] Migración aplicada: no había eventos de claves que importar. Se conserva
  la auditoría y se retira solo el campo secreto si existiera en otra instalación.
  La gestión no revela claves. El primer avance no probó Gemini; posteriormente,
  el 29/11, sí hubo extracción real con la segunda clave y las fotos del usuario.

- [x] RPC de ingreso comprobada: correcciones persistidas, stock solo en Almacén,
  duplicado bloqueado, idempotencia, permisos y cifrado; fixtures revertidas.
- [x] Repositorio Flutter conserva la clave de operación tras corte y reintento,
  probado con transporte simulado; limpieza de preferencias antiguas verificada.
- [x] Unificados metadatos del medicamento existente/nuevo, categoría e ingreso
  en una transacción; migración aplicada y setup actualizado.
- [x] **Agente, completado:** formulario real con corrección de nombre/lote/fecha/
  cantidad; volver a corregir sin escritura, confirmar una RPC y recargar el
  inventario. Permisos de vista y redirección real por rol, error/reintento de
  gestión de llaves y doble toque aprobados. Transporte simulado más SQL real aislado.
- [x] **Usuario, celular, aprobado el 30/11:** permisos, cámara/galería, cancelación nativa,
  legibilidad/teclado y modo avión físico. Almacén utiliza IA con la llave que
  Administración preparó, sin introducirla ni verla.

Ver [guía del módulo y despliegue](CLAVES_IA_Y_MENU_ADMIN_2026-11-22.md).

**Estado y responsable de las pruebas:**

- [x] P015-1 — **Aprobada por la alternativa de consola autorizada.** Almacén
  revisa/corrige, cancela confirmación sin escribir y confirma el ingreso.
  Formulario/VM/repositorio/datasource reales con transporte simulado verifican
  payload y lectura posterior; SQL autenticado verifica persistencia real.
  Legibilidad/teclado físicos se mantienen separados en M1/M2.
- [x] P015-2 — **Corregida y aprobada.** Transacción completa nuevo/existente,
  categoría, varios lotes y stock exclusivo en Almacén. Fallo sin cambios parciales,
  reintento idempotente y doble toque comprobados. Auditoría con administrador/
  usuario actor y metadatos anteriores/nuevos. Fixtures revertidas.
- [x] P015-3 — **Permisos/cifrado aprobados en consola; recorrido real de Almacén
  en celular aprobado por el usuario el 30/11/2026.** Administración configura;
  Almacén reconoce con la llave del servidor sin verla. Farmacia/Enfermería/Jefatura
  tienen denegación comprobada por consola; no repetir esas peticiones a mano.
  **Agente: completado** bloqueo visual por rol/inactividad, redirección real
  del router y error/reintento en gestión. La captura física se prueba con Almacén.

**Definido vigente:** una llave preferida y varias alternativas cifradas. Si falla
una se prueba la siguiente (incluida cuota), sin cambiar la preferida guardada.
Si no queda preferida, orden de registro. Administrador reemplaza, elige o elimina
con confirmación y auditoría. La comprobación individual nunca oculta un fallo
probando otra llave. Cuota compartida de Google no se convierte en saldo por llave.
**Por definir si se requiere:** límites adicionales por usuario. Actualmente se
comprueba rol/sesión y se informa el límite del proveedor.

## Guía vigente de pruebas en celular: HU-014/HU-015 — 29/11/2026

Esta guía sustituye asignaciones anteriores demasiado amplias al celular.
**No confundir «falta probar» con «probado y requiere corrección».** Las pruebas
funcionales de formulario, persistencia, duplicados, reintentos y permisos son
responsabilidad del agente por consola, con datos aislados. Las siguientes son
las comprobaciones físicas/visuales que hará el usuario.

### Preparación — rol Administrador

1. Instalar/abrir una versión que incluya el cambio de la vista de llaves.
2. Entrar a Claves de IA. Si hace falta, registrar y activar la segunda clave de
   las dos probadas con fotos reales; es la que logró extracción con 2.5 Flash.
   Si ya está en uso, conservarla. La numeración se refiere al mensaje del usuario,
   no al orden de las tarjetas. No escribir el secreto en reportes o capturas.
3. Abrir su tarjeta: revisar que el detalle se lea y permita desplazarse; tocar
   Comprobar esta llave. Conexión aceptada valida conexión, no exactitud OCR.
   El consumo comienza con usos nuevos; la cuota restante puede figurar no disponible.
4. Cerrar sesión e ingresar como Almacén. Ese rol no introduce la clave.

### Prueba M1 — código y fotos reales — rol Almacén

1. Abrir Registro de medicamento y su acceso a la cámara/escáner.
2. Permitir el acceso a la cámara cuando Android lo solicite. Escanear Kalium:
   GTIN esperado **7750577000653**. Su código EAN identifica el producto; no
   exigir que el código simple incluya lote/vencimiento.
3. Capturar tres caras de la misma caja: frontal, código/laboratorio y
   composición/RS/lote/vencimiento. También puede usar sus fotos desde Galería.
4. Abrir la cámara para una cuarta foto y cancelarla con Volver de Android:
   las tres capturas anteriores deben seguir en la pantalla.
5. Activar **Guardar fotos en galería** antes de tomar una nueva foto y comprobar
   su copia en el álbum SITRA_Luz. Apagado por defecto: las próximas capturas
   quedan adjuntas para analizar, sin crear esa copia pública. Elegir desde Galería
   tampoco crea otra copia. No se copian retroactivamente las fotos previas.
6. Pulsar Extraer datos completos de las fotos con IA. Revisar que los textos
   y botones se lean y que el teclado no oculte controles sin posibilidad de scroll.

Datos para comparar visualmente con la caja (no guardar un ingreso por esta prueba):

| Campo | Kalium esperado |
| --- | --- |
| Nombre generado en la prueba | KALIUM 2G/10ML AMP X 25 |
| Principio activo | CLORURO DE POTASIO |
| Presentación / unidad | Ampolla / ampolla |
| Unidades por caja | 25, no 10 (10 mL es volumen) |
| Laboratorio / RS | LUSA / EN-04277 |
| Lote | 2050075 |
| Vencimiento visible | MAY-2028; regla actual del formulario: 31/05/2028 |

### Prueba M2 — otra caja y revisión visual — rol Almacén

1. Abrir un registro nuevo para Epinefrina, separado del de Kalium.
2. Seleccionar sus dos fotos y ejecutar extracción.
3. Comparar: GTIN **7759307007733**, MEDIFARMA, RS **EN-07381**,
   100 ampollas, lote **2070516**, vencimiento impreso **07-2028**.
4. Si vuelve a mostrar 2029, anotar que repitió el defecto ya identificado;
   no darlo por correcto. Puede corregirlo a 31/07/2028 y comprobar que el campo
   y teclado son usables. No confirmar un ingreso de stock con estas cajas reales.

### Prueba M3 — conexión física — rol Almacén

1. Mantener abierta la pantalla con código y fotos cargados, sin guardar.
2. Activar modo avión y apagar también Wi-Fi; pedir extracción.
3. Esperar el aviso y comprobar que las fotos/código sigan disponibles al regresar.
4. Recuperar internet y reintentar desde la misma pantalla.
5. Informar si perdió datos, se quedó cargando o un aviso no se entiende.
   Cerrar completamente la aplicación y recuperar después el borrador no es
   requisito de esta prueba: persistencia tras cierre no está acordada.

### Qué devolver al agente

Indicar **M1/M2/M3**, rol y paso exacto: «pasó» o el mensaje/comportamiento observado.
Una captura solo si hay recorte, error visual o dato distinto. La cantidad total
recibida, precios, proveedor y factura no salen de estas fotos; no se rellenan
con valores inventados para esta revisión. El agente completará por consola los
pendientes automatizables y las regresiones de los defectos antes del cierre.

## 5. Sprint 7 — revisión por historia

### HU-006 — Listar fichas con filtros

**Existe:** listado, filtros de área/estado/tipo/prioridad/turno, búsqueda y contadores.

**Confirmado / por corregir — actualizado el 30/11/2026:**

- [x] Paginación real de 40 fichas por página con Anterior/Siguiente. Los totales
  y contadores se calculan en servidor sobre todo el área autorizada, separados
  del resultado filtrado y de la página. Los resúmenes de Farmacia/Enfermería
  también usan esos totales, sin recorte a 120 fichas.
- [x] Eliminado el respaldo silencioso a fichas recientes. Si falta la consulta
  completa o falla la red, se muestra error y Reintentar consulta; no un resultado
  vacío normal. El reintento recupera también el contexto si falló al inicio.
- [x] Almacén sin lectura clínica global: validación de rol/área en las consultas
  nueva, heredadas y detalle, además de políticas de lectura directa para fichas,
  ítems, lotes asignados y auditoría clínica. Conserva su auditoría operativa de
  abastecimiento. Enfermería solo consulta áreas actualmente asignadas, incluso
  si fue autora de una ficha de un área que ya no tiene asignada.
- [x] Probado y corregido el código canónico UUID con minúsculas: no se convierte
  indiscriminadamente a mayúsculas. Un filtro recibido en otra capitalización
  resuelve el código existente sin cambiar el catálogo.

Implementación: [consulta paginada y permisos](../supabase/migracion_hu006_hu007_consulta_completa_2026_11_30.sql),
[listado](../../app/lib/features/fichas/presentation/views/fichas_listado_view.dart),
[repositorio](../../app/lib/features/fichas/data/repositories/fichas_repository.dart).

**Consola ejecutada y aprobada (30/11):**

- [x] 158 fichas temporales: área A con 155, área B con 3. Cuatro páginas de A
  sin omisiones ni duplicados; ficha antigua de 2020 encontrada y consultable.
- [x] Filtros individuales/combinados de estado, formato, prioridad y turno;
  búsqueda por paciente antiguo y nombre histórico de kit, resultado vacío,
  página fuera de rango y límites; comparación con conteos SQL independientes.
- [x] Perfiles temporales Administración, Farmacia, Jefatura, Almacén, Enfermería
  A/B y usuario inactivo; rechazo anónimo. Verificación de consultas y RLS con
  identidad `authenticated`, sin usar permisos de administrador para acreditarlas.
- [x] Interfaz automatizada: páginas, UUID, búsqueda automática, limpiar filtros,
  respuesta antigua que llega tarde, error y recuperación del contexto inicial.

**Por probar:**

- [x] P006-1: **Aprobada manualmente por el usuario, 30/11/2026. Ejecuta:** Enfermería/Técnico crea el pedido; Farmacia abre su listado y actualiza.
  **Recibe / consulta:** Farmacia lee la solicitud del área; Jefatura puede consultarla.
  **Partida:** Ficha SOLICITADO identificada por número y área; no preparar ni entregar para probar solo la consulta. Verificar entrada desde aviso, filtros y restablecimiento.
  **Comprobar:** ficha creada en área aparece en Farmacia después de actualizar; buscar por su número y probar cada filtro/restablecimiento.
- [x] P006-2: **Aprobada por consola, 30/11/2026. Ejecuta:** Enfermería de áreas A/B, Farmacia, Jefatura y Almacén en sesiones separadas.
  **Recibe / consulta:** Cada rol consulta su alcance permitido; Almacén no debe obtener lectura clínica global.
  **Partida:** Conjunto de datos aislado suficiente para paginación. Enfermería A no debe leer B sin autorización; Farmacia/Jefatura consultan según matriz acordada. No usar Administración como reemplazo de esos roles ni generar 120 fichas en producción.
  **Comprobar:** varios roles/áreas y más de 120 registros controlados: permisos, páginas y contadores correctos. No generar masivamente registros reales para probar.

**Pendiente transversal:** actualizar a mano permite consultar; no equivale a notificación.

### HU-007 — Detalle completo e historial

**Existe:** cabecera, ítems por categoría, valoración, lotes e historial mediante RPC.

**Confirmado / por corregir — actualizado el 30/11/2026:**

- [x] Eliminado el respaldo de detalle a 100 fichas recientes. Una respuesta sin
  ítems/historial válido falla explícitamente. Si falla el detalle, se descarta
  la ficha preliminar de la lista y se muestra Reintentar; no historial vacío
  como si la carga hubiera sido correcta.
- [x] Fechas/actores diferenciados: Inicio de preparación (Farmacia), Listo para
  recojo y Entrega / recepción confirmada. La etiqueta final es neutral y muestra
  al actor registrado; no afirma que Farmacia o el área realizó una acción que no
  hizo. La alineación del **proceso** de recepción sigue en HU-010.
- [x] La confirmación histórica de kit/faltantes **ya estaba implementada** por
  HU-005: verificada en consulta, historial y componente visual. Se conserva el
  nombre histórico aunque la plantilla tenga ahora otro nombre.
- [x] Corregido desbordamiento de etiquetas largas del historial: ajustan líneas
  al ancho del celular conservando la tipografía.

**Consola ejecutada y aprobada (30/11):**

- [x] Detalle idéntico desde Administración, Farmacia, Jefatura y Enfermería A:
  médico, tipo Particular, solicitante/receptor, fechas, 5 solicitado/2 entregado,
  stock temporal Farmacia=5/Almacén=7, dos lotes ordenados por vencimiento con
  cantidades/costos y cuatro eventos conocidos. Ficha antigua fuera de la primera
  página; confirmación de kit/faltantes conservada en cabecera y eventos.
- [x] Jefatura rechazada por SQL al intentar iniciar preparación; sus cinco
  permisos de escritura permanecen falsos en cada uno de los cinco estados.
  Pantalla automatizada de Jefatura sin botones para operar.
- [x] Errores simulados de consulta ausente y respuesta incompleta no disparan
  búsquedas de respaldo. Error/reintento probado con ficha preliminar existente;
  después recupera detalle e historial reales del contrato simulado.

**Por probar:**

- [x] P007-1: **Flujo aprobado por el usuario, 30/11/2026; observación visual de color registrada debajo. Ejecuta:** Enfermería/Técnico del área, Farmacia y Jefatura abren la misma ficha.
  **Recibe / consulta:** Los tres comparan datos; Jefatura solo consulta.
  **Partida:** Ficha de prueba ya guardada, con número/área conocidos. Verificar campos e historial sin cambiar estado durante la comparación.
  **Comprobar:** misma ficha desde área, Farmacia y Jefatura: encabezado, médico, seguro, solicitante, fechas y cantidades coinciden; Jefatura no opera estados.
- [x] P007-2: **Aprobada por consola/interfaz automatizada, 30/11/2026. Ejecuta:** Farmacia consulta el detalle; Jefatura coteja el historial.
  **Recibe / consulta:** Enfermería consulta su ficha dentro de su área.
  **Partida:** Una ficha reciente y otra antigua con eventos conocidos. Fallo de RPC solo en entorno controlado; no borrar funciones del servidor compartido para provocar el error.
  **Comprobar:** recorrer su historial y comparar cada estado/evento con la cabecera, incluyendo una ficha antigua; fallo de RPC no aparece como historial vacío normal.

**Actualización manual del 30/11:** el usuario aprobó HU-006 y confirmó que todo
lo demás de HU-007 pasó. Señaló el detalle celeste en Enfermería; se retira esa
excepción para respetar el color del área solicitante. Jefatura conserva nombre
de bienvenida a 20 px y ahora dispone de todo el ancho.

**Ampliación solicitada posteriormente:** Fecha de inicio/fin por calendario
estilizado en Buscar pedidos, compartido por Farmacia, Enfermería y Jefatura.
Filtro automático por creación, días completos de Perú, rango conservado al
paginar; permite un solo extremo y se limpia con Limpiar filtros. Migración
incremental `migracion_hu006_filtro_fechas_2026_11_30.sql`, sin campos ni datos
nuevos en las tablas. No reabre las pruebas de lectura ya aprobadas.

- [ ] Revisión breve del usuario: detalle del área roja desde Enfermería,
  bienvenida de Jefatura y calendario/rango de fechas en Buscar pedidos.

No hace falta repetir las pruebas masivas, de permisos o de fallo de RPC.
Ver [evidencia y pasos restantes](VALIDACION_HU006_HU007_2026_11_30.md).

**Dependencias actualizadas:** auditoría y flujo HU-008 a HU-011 implementados;
guía manual aprobada y revisión complementaria documentada debajo. La aprobación
de lectura HU-007 no sustituye por sí sola esas comprobaciones.

### HU-008 — Estados de preparación y despacho

**Actualizado al acuerdo del 30/11/2026:** Iniciar preparación registra el estado
sin stock; Marcar listo guarda cantidades/observaciones y descuenta Farmacia
por FEFO; el área confirma recepción sin volver a descontar.

**Confirmado / por corregir:**

- [x] Eliminado Guardar avance en interfaz y rechazado en servidor. Las cantidades
  de un pedido listo quedan bloqueadas. Volver/Recargar advierten cambios locales
  sin registrar; no hay guardado automático ni persistencia tras cerrar la app.
- [x] Auditoría de transición usa el estado realmente persistido; conserva
  cantidades, observaciones y actor. No existe el guardado posterior a Listo que
  producía el estado histórico erróneo EN_PREPARACION.
- [x] Idempotencia duradera por identificador, ficha, actor, acción y datos:
  reintentos antiguos no retroceden ni repiten efectos. Reutilizar un identificador
  con otro contenido se rechaza. Bloqueos por ficha y lotes en orden común.
- [x] Avisos operativos persistentes y push conectados: área → Farmacia,
  Farmacia → área listo, Farmacia → Almacén y Almacén → Farmacia listo.
  Cola privada por dispositivo, deduplicación, reintentos y recuperación cada minuto.
  Abrir pedido desde bandeja vuelve a comprobar permisos; no cambia estados.

**Pruebas:**

- [x] P008-1, **Usuario confirmó aprobación manual el 30/11/2026. Ejecuta:** Farmacia → área/Jefatura:** iniciar, ajustar, confirmar
  Listo; comprobar estado, cantidades, stock e historial. **Consola e interfaz
  automatizada aprobadas:** inicio sin descuento, salida FEFO al marcar listo,
  confirmación previa, bloqueo de edición y ausencia de Guardar avance.
- [x] P008-2, **agente por consola:** dos operadores/sesiones reales con stock 5
  y pedidos 4+4; uno listo, otro rechazado, saldo 1, sin asignación/stock parcial.
  Doble petición y reintento antiguo probados sin duplicación. Datos aislados
  retirados; concurrencia ejecutada antes de habilitar avisos para no enviar
  solicitudes ficticias al personal. Para repetir, usar una base aislada.
- [ ] P008-3, **usuario, destinatario conectado:** llegada real, tono/vibración
  fuera de la app; aviso interno dentro; apertura de la ficha/solicitud correcta,
  también tras login. **Consola aprobada:** cuatro tipos/destinatarios, bandeja RLS,
  dos dispositivos, privacidad de tokens, cola/reintentos, Edge privada HTTP 403
  y validación OAuth/FCM sin emitir una alerta. No sustituye esta prueba Android.

**Detalle y evidencia:** [flujo y avisos del 30/11](VALIDACION_HU008_HU009_FLUJO_Y_AVISOS_2026_11_30.md).

### HU-009 — Cantidades reales y observaciones

**Actualizado al acuerdo del 30/11/2026:** Farmacia puede preparar menos o más que
lo solicitado, sin superar su stock vigente. Cada cantidad distinta requiere su
observación; la nota general es adicional. Este acuerdo sustituye el límite
antiguo preparado ≤ solicitado y la propuesta temporal de motivo opcional.

**Confirmado / por corregir:**

- [x] Validación central y Flutter para cantidad no negativa, stock, motivo por
  diferencia menor/mayor y al menos una unidad total antes de marcar listo.
  Cero en un producto se admite con motivo si se prepara otro producto.
- [x] La nota general no sustituye el motivo individual. Se conservan solicitado,
  preparado y observación en los datos y auditoría, sin sobrescribir lo solicitado.
- [x] Marcar listo confirma y guarda todo en una sola transacción. Fallo de un
  ítem/stock revierte cantidades, asignaciones de lote, movimientos y avisos.
- [x] Recibir no vuelve a mover stock. Cancelar listo con confirmación física
  reincorpora los mismos lotes; recibido queda cerrado. Dependencias HU-010/011.

**Pruebas:**

- [x] P009-1, **agente por consola:** negativa, todo cero, parcial/exceso sin motivo
  aunque haya nota general, y exceso del stock de Farmacia rechazados. Almacén,
  lote vencido e inactivo no cubren el faltante. Flutter valida la misma regla.
- [x] P009-2, **Usuario confirmó aprobación manual el 30/11/2026. Ejecuta:** Farmacia y área:** pedir 5, preparar 3 con motivo,
  confirmar Listo, consultar historial y recibir; comparar el saldo antes de
  preparar, después de Listo y después de recibir. **Consola aprobada en casos
  equivalentes:** parcial 3/2 con otro producto a cero justificado, exceso 5/7
  justificado, costos/lotes/stock exactos y recepción sin descuento adicional.
  Interfaz automatizada: cantidad mayor, motivo, resumen previo y bloqueo posterior.

**Aceptación manual:** el usuario aprobó el flujo y confirmó que las observaciones
posteriores son de diseño/filtros. No volver a pedir la guía completa ni las pruebas
masivas, negativas, de permisos o de concurrencia.

### HU-010 — Confirmar recepción del área

**Acuerdo vigente del 30/11:** el descuento ocurre en HU-008 al marcar listo;
HU-010 solo registra la recepción física del personal activo/autorizado del área,
su identidad, fecha y conformidad, sin otro descuento ni ajustes de cantidades.

- [x] Servidor e interfaz bloquean a Farmacia para recibir por el área.
- [x] Receptor es el usuario que confirma, validado centralmente por rol/área/estado
  activo; no se permite elegir ni suplantar otro receptor.
- [x] Solo se recibe desde Listo con lotes asignados. Tras recibir, solo consulta.
  Reintento de la misma recepción no duplica eventos ni movimientos.
- [x] Consola dirigida: dos lotes FEFO válidos, exclusión vencido/inactivo,
  costo promedio del caso, actor real, área ajena rechazada, saldo invariable
  al recibir y salida de preparación reconocida en Kardex.

**Aceptación y revisión propia:**

- [x] P010-1, **Aprobación manual del usuario, 30/11/2026. Farmacia → Enfermería:** preparar/dejar listo, comprobar la salida
  FEFO; luego el área recibe y el saldo permanece igual. Comparar historial/lotes.
- [x] P010-2, **agente por consola, 30/11:** recepción repetida sin nuevo descuento
  ni evento duplicado. Dos pedidos compiten al marcar listo, acreditado por la
  prueba previa de dos sesiones; no se repitió ese escenario con commit y avisos activos.
- [x] P010-3, **agente por consola, 30/11:** receptor temporal desactivado después
  de preparar rechazado; pedido permanece Listo. Reactivado puede recibir. Todo revertido.
- [x] P010-4, **agente por consola, 30/11:** cambios posteriores de costo/precio
  de lote y precio Kairos no alteran el ítem ni las asignaciones históricas al recibir.
  Comprobación de persistencia; no acredita el dashboard/margen de Sprint 8.

No registrar recepción, cobro o uso clínico por abrir el aviso de recojo.

### HU-011 — Cancelación y rechazo con justificación

**Dependencia implementada con HU-008, acuerdo del 30/11:**

- [x] Recibido/ENTREGADO queda bloqueado para anulación y edición, en UI y SQL.
- [x] Farmacia puede cancelar Listo antes del recojo con motivo y confirmación
  expresa de que conserva físicamente todas las unidades. Retorna a los mismos
  lotes una sola vez; auditoría conserva actor, motivo, cantidades y confirmación.
- [x] Cancelar antes de Listo no mueve stock. Solicitante solo cancela su propio
  pedido antes de preparación; Farmacia/Admin atienden la cancelación posterior.
- [x] Auditoría clasifica `RECHAZO_FARMACIA` cuando Farmacia cancela una solicitud
  todavía SOLICITADO; no se añadió estado nuevo ni se borró historial.

**Revisión propia pendiente:**

- [ ] P011-1: revisar distinción visible entre rechazo de Farmacia y cancelación
  del solicitante. La pantalla aún usa Cancelar pedido; no declarar cerrado ese
  refinamiento por tener la clasificación en auditoría.
- [x] P011-2, **agente por consola, 30/11:** solicitante bloqueado al intentar
  cancelar después del inicio. Cancelación propia y rechazo de Farmacia conservan
  actor/motivo/tipo distintos; Jefatura puede consultar el pedido cancelado.
- [x] P011-3: el usuario aprobó la comprobación manual de la guía el 30/11/2026, incluida la recepción final y cancelación física. Criterio: del cierre recibido y de la cancelación física
  previa al recojo. **Consola aprobada:** sin confirmación física falla; confirmada
  retorna cantidades exactas; reintento no duplica; recibido rechaza anulación.

No se implementó devolución desde un área después de recibir. Sería una operación
independiente, con reglas propias, fuera de la cancelación autorizada aquí.

## Aceptación manual y observaciones posteriores — 30/11/2026

El usuario confirma que pasaron las pruebas manuales de la guía de HU-008 a
HU-011. La notificación llega al celular (Farmacia), originada desde Enfermería
en el emulador, y abre el pedido correcto. El teléfono estaba con pantalla
apagada y volumen alto, pero **no sonó**: P008-3 sigue incompleta por ese defecto.
No cerrar ese punto por haber aprobado transporte/redirección.

**Cambios aplicados y comprobaciones complementarias — 30/11/2026:**

- [x] Sonido: se encontró el WAV en debug y ausente en el release anterior.
  Se sustituyó por la opción **3, Mensaje claro**, se conserva explícitamente
  frente a la optimización Android y se referencia desde el código nativo.
  Nuevo APK release compilado: comprobación de su contenido confirma los bytes
  exactos del tono elegido, aunque Android renombre el recurso dentro del APK.
  Canal/URI existentes conservados. No requiere migración de Supabase.
- [ ] Confirmar que se escucha en el celular tras instalar el APK actualizado.
  La inclusión en el APK no acredita volumen/reproducción física. No repetir
  las pruebas de llegada/apertura ya aprobadas.
- [x] Justificación: campo multilínea crece hacia abajo según el texto,
  manteniendo tamaño de letra y límite de 500 caracteres.
- [x] Seguir preparando: icono, fondo pastel y borde visible del área solicitante
  en ambas confirmaciones, conservando las cantidades sin guardarlas.
- [x] Corrección visual posterior: ocultar Ahora / Al marcar listo cuando el
  pedido ya está Listo, Recibido o Cancelado. La proyección solo aparece mientras
  se permite editar la preparación; se conservan las existencias y lotes reales.
- [x] Recepción: resumen breve con unidades totales destacadas y número de
  productos con cantidad positiva; identidad del receptor y aclaración de que
  no descuenta otra vez. Automatizado el caso 51 unidades / 3 productos,
  excluyendo el producto preparado a cero.
- [x] Filtros: comprobados los cinco selectores automáticos y tres ciclos
  Neonatología → Limpiar filtros → Neonatología en la interfaz automatizada.
  La RPC real usada por la aplicación también devuelve solo Neonatología y
  restaura ambos formatos al limpiar, durante tres ciclos con datos temporales.
  **No se reprodujo el fallo del celular ni se aplicó una corrección especulativa.**
  Conservar esta observación si reaparece: anotar filtro visible y resultado.
- [x] Nueve pruebas dirigidas de interfaz aprobadas (ocho del flujo/ajustes y una
  de filtros); `flutter analyze --no-pub` sin observaciones.
- [x] SQL remoto complementario aprobado: receptor inactivo, reintento de recepción,
  precios/costos históricos, cancelación propia/rechazo/bloqueo posterior,
  consulta de Jefatura y filtros. Datos temporales revertidos; conteos, stock,
  secuencia, auditoría, avisos y operaciones existentes sin cambios.

**Pendiente de alcance visible:** P011-1 conserva el refinamiento Rechazar frente
a Cancelar en pantalla. La auditoría ya diferencia ambas acciones y fue comprobada.
No marcar completo todo Sprint 7 mientras se mantenga ese punto y la escucha física
del nuevo tono. No volver a asignar al usuario las comprobaciones técnicas ya aprobadas.

Evidencia complementaria fuera del proyecto:
`C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/hu010_revision_complementaria_resultado.json`
y `ajustes_recepcion_tono_resultado.txt` en la misma carpeta.

## 6. Sprint 8 — desarrollo y aceptación

**Supervisión global, 01/12/2026:** añadido Historial de Almacén al menú de
Jefatura, con ambas iniciativas, todos los usuarios y estados, filtros y detalle
solo lectura. Los nombres de solicitante/iniciador y responsable de Almacén se
obtienen de sus relaciones. Supervisar pedidos sigue siendo un listado global;
añadidas etiquetas de origen y nombres de registro/solicitud/preparación.
Nueva columna origen_registro: captura obligada por el servidor al insertar y
origen inmutable frente a cambios de rol/ediciones. No se rellenaron los registros
anteriores con suposiciones: etiqueta neutral y explicación en detalle.
Migración incremental aplicada y consolidada. SQL temporal revertido aprobó
visibilidad de diferentes usuarios, nombres, permisos de solo lectura, origen
congelado y regresión del historial personal; ocho pruebas Flutter/modelo y
flutter analyze aprobados. Evidencia externa: jefatura_global_preflight_resultado.json
y jefatura_historial_global_resultado.txt, en la carpeta work de pruebas habitual.

**Navegación administrativa, 01/12/2026:** los accesos de Administración conservan
el menú anterior con push. Atrás vuelve al menú; las cuatro cabeceras de módulos
mantienen la cuadrícula Volver al menú de administración, incluso en entrada
directa sin pila. Solo se muestra a Administración, con el color del módulo.
Cuatro pruebas de navegación aprobadas con menú y cabecera reales en rutas de
prueba: cuatro módulos, flecha en gestión, entrada directa y ocultación a Farmacia.
Sesión/rol conservados, sin ejecutar cierre de sesión ni operaciones de negocio.
Análisis Flutter sin observaciones. Evidencia externa:
`C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/admin_regreso_modulos_resultado.txt`.

**Ampliación del 01/12/2026:** Farmacia cuenta con Mi historial de fichas,
solo consulta, pestañas personales Registradas por mí / Atendidas por mí y filtros
del listado existente. Alcance por actor validado en servidor; incluye participación
histórica aunque otro operador continuara el trabajo. Enfermería conserva su
consulta de pedidos de áreas. Detalle histórico sin acciones y con color del área.
Hora de eventos y rangos de Perú centralizados en FechaPeru; almacenamiento UTC
sin desplazar datos. Diez funciones con CURRENT_DATE usan calendario America/Lima.
Dos migraciones incrementales aplicadas y consolidadas; pruebas SQL con rollback
de aislamiento, permisos, paginación, medianoche y regresión de stock aprobadas.
Siete comprobaciones Flutter/modelo aprobadas; aceptación visual pendiente.
Ver [alcance y evidencia](HISTORIAL_FARMACIA_Y_HORA_PERU_2026_12_01.md).

**Ampliación de abastecimiento, 30/11/2026:** dos pestañas confirmadas por el
usuario, Solicitudes de Farmacia / Envíos de Almacén, con tarjetas de estado
y filtros automáticos de turno, laboratorio, justificación, inicio/fin y búsqueda.
Cada pestaña conserva filtros y página. Laboratorio lee metadatos ya existentes
del medicamento; no se requiere migración. Sustituye el selector de origen anterior.
Se retiró Enviar a Farmacia del menú: Nuevo envío es flotante dentro del listado.
El formulario reutilizado abre una revisión local y un modal final antes de
llamar al registro/despacho existente; volver conserva lo escrito. El detalle
del envío sigue siendo el mismo registro de abastecimiento, no una ficha clínica.

Siete comprobaciones dirigidas de interfaz/modelo aprobadas con datos simulados:
filtros combinados y fechas en ambas pestañas, conservación al cambiar/recargar,
paginación, lectura de laboratorio, detalle, modalidad y resumen/confirmación.
Evidencia externa: `abastecimiento_pestanas_resultado.txt` en
`C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/`. No se enviaron pedidos reales
para probar estos cambios. Aceptación visual pendiente del usuario.

**Preparación de interfaces de abastecimiento, 30/11/2026:** implementado listado
compacto unificado de solicitudes/envíos, origen, búsqueda, fechas y páginas de diez
tarjetas; Ver pedido abre detalle independiente. Envíos iniciados por Almacén
abren su detalle al registrarse. Modalidad decidida por Almacén con acción final
Entrega/Recojo; rechazo conserva motivo y permisos/auditoría existentes. Contador
de cantidades compartido con Farmacia y panel compacto de existencias por ubicación.
La consulta de existencias de Farmacia usa su RPC por ubicación, no el inventario
del ViewModel de Almacén, que solo contiene esa ubicación. Proyección clínica
oculta después de marcar listo. Sin nuevas migraciones ni cambios de reglas de stock.

La consulta de solicitudes recorre páginas del servidor para evitar truncamiento;
la búsqueda y paginación visual operan sobre esa colección cargada. No equivale a
un listado que consulte solo resúmenes y descargue cada detalle bajo demanda;
esa optimización puede abordarse si el historial crece. No declarar por estos
ajustes terminado HU-025 ni el dashboard. Ver acuerdos en REGLAS_UNIFORMIDAD_Y_COLORES.md.

Verificación de estos cambios: `flutter analyze --no-pub` sin observaciones y
12 pruebas dirigidas de interfaz aprobadas con datos simulados (cuatro de
abastecimiento y ocho regresiones de preparación/recepción). Pruebas fuera del
proyecto: `abastecimiento_resumen_test.dart` y `abastecimiento_uniformidad_resultado.txt`
en `C:/Users/ASUS/Documents/Codex/2026-10-25/empe/work/`. No se registraron pedidos
ni movimientos reales para probar el diseño. Aceptación visual del usuario pendiente.

**Acuerdo de recarga, 30/11/2026:** conservar el botón y consultar al volver a
abrir la vista, sin actualización continua mientras se usa. Recargar conserva
búsqueda, filtros y fechas; Limpiar filtros es independiente. Los formularios
conservan lo escrito y sus confirmaciones de cambios pendientes. Gestionar
inventario consulta al abrir aunque exista una carga anterior; Kardex conserva
el lote seleccionado aun si deja de aparecer entre los movimientos consultados.
Esto no completa la actualización conjunta de resumen/historial de HU-025 ni
aprueba la reorganización de las vistas de Almacén, que se debatirá después.

### HU-025 — Kardex por producto

**Actualización 03/12/2026 — implementado, pendiente de aceptación manual:**
[diseño y alcance](ACUERDO_DISENO_KARDEX_SPRINT_8_2026-12-02.md).
Almacén y Jefatura tienen el botón Kardex. La vista de inventario se reutiliza como
entrada con una tarjeta por producto: cinco registros al entrar, búsqueda sobre
todo el catálogo por código/nombre (también GTIN/lote) y filtros combinables por
Laboratorio/Familia confirmados expresamente por el usuario. Familias por prefijo
FARM-; no inventar significados de siglas. Al tocar la tarjeta se abre el producto.

**Implementación y comprobaciones de consulta:**

- [x] Lotes por vencimiento con stock físico/disponible por ubicación, tránsito,
  fechas, documento y compra/venta registrados. Incluye agotados/vencidos y
  productos sin lotes; no deducir el inventario de los últimos eventos.
- [x] Movimientos en una vista de cronología vertical, con códigos copiables,
  responsables, origen/destino y costo/valor unitario/total cuando existen en
  metadatos históricos. No usar precio actual del lote como precio histórico.
- [x] Consulta paginada en servidor, filtro por lote/tipo/búsqueda y período,
  sin límite acumulado de 500. Calendario/fechas comparten preferencia de la
  cuenta; Historial completo permite consultar hasta el ingreso original.
- [x] Actualizar relee producto, lotes y saldos en conjunto. Volver de movimientos
  o de corrección vuelve a consultar el detalle.
- [x] Clasificación explícita: entrada/reingreso, salida a área, traslado/recepción,
  devolución, corrección y otros registros. Un evento desconocido no se afirma
  automáticamente como ajuste físico. No sumar movimientos para reconstruir saldos.
- [x] RPCs y endpoint anterior restringidos a Almacén/Jefatura/Administración;
  Jefatura sin edición en interfaz y las políticas existentes bloquean sus
  escrituras en medicamentos/lotes/stock. Se devuelven campos mínimos de
  movimientos, sin detalles_extra completos ni instantáneas de ficha/paciente.
- [x] Almacén conserva edición de medicamento y acceso a la corrección de ingreso
  HU-024 filtrada al lote, con motivo, versión, idempotencia y auditoría existentes.

Migración aplicada: migracion_hu025_kardex_completo_2026_12_03.sql; solo consultas,
vista privada de saldos, índice y permisos. No cambia cantidades ni movimientos.
Flutter analyze sin observaciones. Comprobaciones SQL de solo lectura realizadas
fuera del repositorio, con contexto de sesión revertido: contratos, paginación,
saldos coincidentes con HU-023, consulta de Jefatura y bloqueo de Farmacia. Sin
movimientos/stock ficticios. Esto no acredita las pruebas funcionales siguientes.

**Recorrido visual de inicio:**

1. Almacén → Kardex: comprobar cinco registros iniciales, buscar código o nombre,
   combinar Laboratorio y Familia y abrir tocando la tarjeta del medicamento.
2. Revisar box del producto, GTIN/código copiables, compra/venta y stock por lote,
   orden de vencimiento y filtros de lotes. Corregir ingreso solo si corresponde
   a una operación autorizada; la vista solicita motivo.
3. Ver movimientos del producto o de un lote: fechas, documentos, unidades,
   responsables y cronología descendente. Activar Historial completo para ver
   el ingreso si está fuera del período guardado; copiar un código y verificarlo.
4. Jefatura → Kardex: mismos datos en azul, sin lápiz ni corregir ingreso.
5. Confirmar el flujo de saldos y actualizaciones con P025-1/2/3. No cerrar HU-025
   hasta que el usuario confirme estas pruebas.

**Por probar:**

- [ ] P025-1: **Ejecuta:** Almacén registra y despacha; Farmacia recibe y prepara; Enfermería confirma recepción del pedido clínico.
  **Recibe / consulta:** Jefatura sigue el mismo producto/lote en Kardex.
  **Partida:** Cadena de operaciones de prueba vinculadas por documentos, pedido de abastecimiento y ficha clínica. Registrar saldos de Almacén, tránsito y Farmacia antes de cada paso; consulta no cambia stock.
  **Comprobar:** seguir ingreso → traslado → recepción → consumo con el mismo lote; conciliar saldos por ubicación sin sumar dos veces las etapas.
- [ ] P025-2: **Ejecuta:** Farmacia/Almacén realizan devolución física o corrección autorizada de prueba; Jefatura consulta Kardex.
  **Recibe / consulta:** Jefatura concilia motivos e importes históricos.
  **Partida:** Operación de prueba identificada y motivo real del ajuste/devolución. No usar anulación de consumo confirmado como devolución; comparar precios históricos y actuales sin reescribir los anteriores.
  **Comprobar:** devolución/ajuste real y sus motivos; valores anteriores estables al editar precios actuales; consulta amplia sin perder eventos viejos.
- [ ] P025-3: **Ejecuta:** Farmacia o Almacén registra un movimiento legítimo desde otro dispositivo; Jefatura actualiza Kardex.
  **Recibe / consulta:** Jefatura compara resumen e historial.
  **Partida:** Producto/lote y saldos iniciales anotados. Mantener la pantalla abierta durante el movimiento; documentar si el resumen queda desactualizado, sin modificar existencias para corregir la presentación.
  **Comprobar:** movimiento desde otro dispositivo y actualizar: resumen e historial coherentes. Ahora se releen producto/lotes/saldos al actualizar; confirmar visualmente que ambos coinciden.

**Dependencias:** estabilizar HU-008 a HU-011 antes de aceptar la conciliación.

### HU-026 — Exportar ficha a PDF

**Evidencia de ausencia en el código revisado:** no se encontró generador de PDF
ni integración de exportación en `app/lib`; `pubspec.yaml` no tiene dependencias
de PDF/impresión. No se acredita implementación por tener la HU documentada.

**Por definir / desarrollar:**

- [ ] Disponer del formato oficial aceptado y decidir si el documento usa los
  datos solicitados o entregados según el estado, identificándolo claramente.
- [ ] Generador con cabecera, médico, área, financiamiento, fechas/usuarios y
  tablas separadas medicamentos/dispositivos, sin depender de datos actuales que
  reescriban la historia. Paginación, nombres largos, tildes y totales legibles.
- [ ] Acción visible para exportar/compartir y errores sin fingir que se creó archivo.

**Por probar:**

- [ ] P026-1: **Ejecuta:** Propuesta pendiente de acordar: Farmacia exporta; Jefatura valida el documento.
  **Recibe / consulta:** Jefatura compara el PDF con la ficha guardada.
  **Partida:** No ejecutable hasta implementar HU-026 y acordar permisos de exportación/formato. Fichas General y Neonatología, suficientes ítems y una entrega parcial de prueba; no cambiar estados para fabricar el documento.
  **Comprobar:** General/Neonatología, varias páginas y entrega parcial: PDF fiel al formato y a la ficha guardada, sin ítems cortados ni cantidades intercambiadas.
- [ ] P026-2: **Ejecuta:** Rol exportador por confirmar al implementar; propuesta: Farmacia.
  **Recibe / consulta:** Usuario autorizado abre/recibe el archivo; Jefatura valida.
  **Partida:** Generador HU-026 implementado y permisos acordados. Archivo de prueba y almacenamiento disponible; abrir/compartir no debe modificar ficha ni existencias.
  **Comprobar:** archivo abre y se comparte correctamente; falla de escritura/cancelación no altera ficha ni stock. Validación visual del archivo, no solo análisis Dart.

### HU-027 — Subir PDF a Google Drive

**Evidencia de ausencia:** no se encontró cliente, autorización ni subida a Drive
en el código de la app. Un correo en perfil y una clave Gemini no conceden ese acceso.

**Por definir / desarrollar:**

- [ ] Elegir identidad autorizada, propietario de carpeta y permisos: OAuth de
  usuario o servicio de servidor autorizado. Confirmar si el destino es personal
  o compartido antes de elegir una solución; no poner secretos administrativos en Flutter.
- [ ] Subir el PDF real de HU-026, mostrar éxito/error y guardar identificador/link
  del archivo y relación con ficha/versión, fecha y responsable.
- [ ] Clave de operación para reintentos, política de versiones y recuperación
  cuando Drive recibió el archivo pero la app perdió la respuesta.

**Por probar:**

- [ ] P027-1: **Ejecuta:** Administración prepara integración; identidad Google autorizada concede acceso; rol de envío aún por acordar.
  **Recibe / consulta:** Jefatura o destinatario autorizado comprueba carpeta y archivo.
  **Partida:** No ejecutable hasta implementar HU-026/027, definir dueño de carpeta y OAuth/cuenta de servicio. Ser Administrador en SITRA no concede permisos de Google Drive automáticamente.
  **Comprobar:** autorización, carpeta correcta, acceso denegado y revocación.
- [ ] P027-2: **Ejecuta:** Rol de envío por acordar; propuesta: Farmacia usando PDF generado; servidor ejecuta con credencial autorizada.
  **Recibe / consulta:** Jefatura/destinatario con permiso verifica enlace y versión.
  **Partida:** Integración desarrollada y autorizada, PDF real de prueba, misma clave de reintento y política de versiones acordada. No probar sobre documentos clínicos reales ni revocar cuentas compartidas.
  **Comprobar:** pérdida de red/reintento y doble toque: un resultado coherente sin duplicar documentos; actualizar PDF según la política acordada.

**Dependencia obligatoria:** HU-026; validar acceso externo desde ahora.

**Ajuste Kardex 03/12:** movimientos por acciones reales, acceso único antes de
lotes, búsqueda de número con cinco resultados máximos. Ingresos y correcciones
retirada como pantalla: editar desde el lápiz del lote en Kardex. Venta del
medicamento editable aunque no tenga lotes, independiente de compra/Kairos y sin
+6% automático. Validación visual pendiente del usuario; analyze no la sustituye.

### HU-028 — Dashboard de Jefatura

**Implementado 03/12/2026, pendiente de aceptación manual.** Diseño y fuentes en
[el acuerdo del dashboard](ACUERDO_DASHBOARD_JEFATURA_SPRINT_8_2026-12-02.md).
Acceso: Jefatura → Consultas de supervisión → **Dashboard de supervisión**.
Se conserva su inicio operativo. No marcar HU-028 como aceptada hasta las pruebas.

**Implementación:**

- [x] Período/calendario compartido por cuenta, fechas inclusivas en Perú y filtro
  de área clínica para fichas/consumo. Sin arrastre mensual en estadísticas.
- [x] Compras registradas históricas, consumo recibido al costo, valor de salida y
  margen bruto condicionado a datos completos; advertencias de valores desconocidos.
- [x] Barras de seis meses con selección/importe; dona por área y tabla encabezada
  Área/Cantidad/Porcentaje. El usuario confirmó incluir todas las fichas con área
  destino (también creadas por Farmacia y canceladas); estados por separado.
- [x] Estados de pedidos de áreas y bloque separado Farmacia → Almacén, excluyendo
  iniciativa TRASLADO_ALMACEN. Listados de respaldo paginados a 30 sin arrastre.
- [x] Alertas actuales de stock por umbral configurado en cada ubicación,
  vencimientos próximos a 30 días y lotes vencidos con existencias. No son saldos
  históricos del período. Solo lectura con acceso a Kardex/detalles.
- [x] Consultas de servidor y permisos activos Jefatura/Admin, carga/error/vacío,
  refresco sin borrar período/área; sin alterar stock ni inventar datos de muestra.
- [x] Agente, verificación de solo lectura: sumas dona/estados/total, detalle,
  compras vs eventos originales, filtro por área, período vacío/invertido,
  paginación y rechazo de Farmacia. PASS, sin registros creados ni movimientos.

**Pruebas del usuario, pendientes:**

- [ ] P028-1 — **Rol: Jefatura de Farmacia.** Entrar a Dashboard de supervisión.
  Elegir un mes conocido desde el calendario, comparar compras con sus ingresos
  originales, fichas por estado y tabla de áreas. Tocar barras/sectores y comprobar
  cifras; abrir respaldo de cada bloque y su detalle en lectura. Verificar que
  canceladas cuentan como solicitudes y que envío directo de Almacén no se suma
  a Pedidos de Farmacia a Almacén. Revisar avisos de valoración incompleta.
- [ ] P028-2 — **Rol: Jefatura.** Cambiar área y fechas, recargar y volver desde
  detalle; conservar filtros. Elegir mes sin actividad: mostrar cero/vacío real.
  Alertas de stock permanecen actuales. En otra sesión Farmacia/Almacén/Área realiza
  una operación autorizada; actualizar dashboard y conciliar su reflejo sin
  descuentos repetidos. Confirmar que Jefatura no tiene controles de edición.
- [ ] P028-3 — **Rol: Jefatura, celular/emulador.** Revisar texto grande, números
  extensos, tablas con áreas largas, selección táctil de gráficos, desplazamiento,
  calendario y retorno. Estos checks visuales no están acreditados por analyze.

**Dependencias y límites:** HU-025 y snapshots de HU-008/010/011. Importes no son
pagos ni utilidad neta. Compras usan ingreso original, consumo recepción efectiva;
reversiones en fecha real, sin contar traslados ni correcciones como otra compra.
Migración migracion_hu028_dashboard_jefatura_2026_12_03.sql aplicada.

## 7. Orden de trabajo conjunto

### Paso 0 — Asegurar que abrimos el mismo proyecto

- **Actualización 27/11:** carpeta local vigente:
  `C:\Users\ASUS\Desktop\UPT\X\MOVILES\UNIDAD II\Soluciones_Moviles_II_SITRA-Luz_Anampa_Salas`.
- Rama de trabajo `Sprint-08`; último cambio de aplicación anterior a esta edición:
  `3f4def2` (menú de Jefatura). La copia externa y la referencia a Sprint-07 eran
  el estado inicial del 22/11; no usarlas como carpeta vigente del emulador.
- [ ] Abrir en VS Code la copia acordada y comprobar rama/commit con `git status`
  y `git log -1`. No forzar un checkout ni borrar cambios locales.
- [ ] Identificar el proyecto Supabase al que apunta esa ejecución y la versión
  de las RPC instaladas, mediante inspección de solo lectura, sin leer claves de
  Gemini ni datos clínicos innecesarios.
- [ ] Acordar cuentas/áreas/productos de prueba y capturar stock inicial antes
  de operar. No usar una entrega real como prueba destructiva.
- [ ] Abrir Pixel 8 desde Android Studio; los cambios de código los realizaremos
  desde la misma carpeta que se ejecuta en ese emulador.

### Paso 1 — Recorrido corto antes de corregir

Desde Enfermería/Técnico del área autorizada, crear la ficha General de P003-1;
anotar cuenta, número y área. Cambiar a Farmacia, actualizar y buscar ese número;
luego consultar cabecera e historial con Jefatura. Repetir Neonatología con cuenta
habilitada para esa área. No es obligatorio aplicar un kit para probar HU-003:
la copia/confirmación del kit se revisa en HU-005. No confirmar todavía consumo
ni anular una ficha entregada. Así aislamos registro, permisos y actualización.

### Paso 2 — Corregir contratos que alimentan stock e historial

Receptor y pertenencia al área (003/010); procedencia de kit y confirmación final
(004/005); estado/auditoría (008/009); recepción final y cancelación/rechazo (010/011).
Cada cambio SQL debe ser una migración incremental revisable y reflejarse en setup.
No ejecutar el setup completo ni la migración vieja del Sprint 6 sobre datos existentes:
esta contiene semillas que crean/actualizan usuarios y contraseñas de demostración.

### Paso 3 — Comprobar operación y permisos

Pruebas manuales pequeñas de 003–011, una corrección por vez. Comprobaciones por
terminal de permisos, concurrencia y atomicidad en carpeta externa al proyecto,
cuando sean necesarias. No repetir suites extensas ni probar casos irrelevantes.

### Paso 4 — Asegurar IA sin rehacer el reconocimiento

El servidor seguro y la gestión cifrada ya están desplegados: comprobar sus
mensajes y resultados con Almacén, configurando desde Administración solo cuando
haga falta. Reutilizar una foto validada; comprobar fallo de red y rol no autorizado.
La rotación o saneamiento de secretos será una intervención específica, no una
reescritura general de auditoría ni una exposición de valores en consola/commits.

### Paso 5 — Completar consultas y Sprint 8

Paginación/permisos/detalle (006/007); después Kardex conciliado (025) y dashboard
real (028). En paralelo puede prepararse el formato PDF y verificarse el permiso
de Drive; desarrollar 026 antes de la subida 027. Mantener WIP pequeño y cierres
separados: una pantalla nueva no acredita por sí sola toda la HU.

## 8. Decisiones que revisaremos cuando toque, sin repetir lo ya acordado

1. Catálogo profesional ya definido: altas/edición solo Administración y selección por nombre desde la ficha; no reabrir entrada manual sin una nueva instrucción.
2. ¿Quién puede recibir por delegación del área y cómo se acredita? Por defecto,
   el área confirma la recepción física; no confirma Farmacia silenciosamente.
3. ¿Observación individual obligatoria o nota global suficiente para varios faltantes?
4. Aviso interno/push y tono ya acordados. Confirmar destinatarios de cada evento
   operativo por área y su navegación, sin reabrir la elección de presentación.
5. ¿Hay necesidad operativa de reservar stock mientras se prepara? No es una
   corrección automática; requiere regla de liberación y revisión de stock disponible.
6. ¿Formato oficial PDF y política de versiones? ¿Qué estados permiten exportarlo?
7. ¿Cuenta/carpeta/permisos de Drive y destino personal o compartido?
8. ¿Umbrales/periodos del dashboard y qué precio histórico se interpreta como cargo?

## 9. Registro de resultados y criterio de cierre

Estado inicial de esta revisión: las pruebas estaban pendientes. Las aprobaciones
posteriores se registran por historia y fecha; consultar también las actas al final.
El usuario sí ha confirmado que sus kits y el reconocimiento/llenado funcionan;
se conserva esa evidencia sin extenderla al envío, permisos o consumo no probados.

Usar una fila por prueba Pxxx y actualizar este mismo documento al avanzar:

| Prueba | Roles de ejecución / consulta | Cuenta / área / ficha | Fecha | Versión app/RPC | Resultado observado | Evidencia | Estado |
|---|---|---|---|---|---|---|---|
| P003-1 | Enfermería/Técnico del área solicitante; Farmacia consulta la ficha recibida; Jefatura comprueba datos e historial | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P003-2 | Enfermería/Técnico registra; Administración prepara perfiles exclusivamente de prueba; Farmacia y Jefatura comprueban que no apareció una ficha incompleta | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P003-3 | Enfermería/Técnico, autor de la ficha; Farmacia inicia preparación en un segundo momento; Farmacia consulta; Jefatura revisa duplicados e historial | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P004-1 | Enfermería/Técnico | Confirmado por usuario | — | — | Aprobada manualmente | 29/11/2026 | Confirmación en chat |
| P004-2 | Sesión de Enfermería/Técnico, mediante petición controlada por terminal; Servidor debe rechazar; Jefatura puede comprobar ausencia de registros parciales | Por registrar | — | — | Aprobada por consola | — | Resultado P004-2 del 29/11/2026 |
| P004-3 | Enfermería/Técnico selecciona; Farmacia opera stock de prueba desde otro dispositivo; Enfermería vuelve a consultar disponibilidad; Jefatura puede verificar movimientos | Por registrar | — | — | Aprobada: servidor + widgets | — | Resultados servidor e interfaz P004-3 del 29/11/2026 |
| P005-1 | Enfermería/Técnico registra; Farmacia y Jefatura consultan | Perfiles/ficha temporales; área clínica autorizada | 29/11/2026 | Sprint-08 / migración HU-005 final | Composición y nombre conservados al editar plantilla; dominio real comprobado; guardado manual previo confirmado | RESULTADO_P005_CIERRE_2026_11_29.md | Aprobada |
| P005-2 | Enfermería/Técnico confirma; Farmacia y Jefatura consultan fotografía e historial | Stock temporal 5→1; pedido 3; Almacén 100 sin acreditar | 29/11/2026 | Sprint-08 / migración HU-005 final | Confirmación obligatoria, desglose persistido, actor/fecha, exclusiones y rechazo de cambios; cuatro widgets aprobados | RESULTADO_P005_CIERRE_2026_11_29.md | Aprobada por consola y widgets |
| P005-3 | Enfermería/Técnico del área A | Kits temporales inactivo y de otra área | 29/11/2026 | Sprint-08 / migración HU-005 final | Nuevas fichas rechazadas; origen histórico conservado en SOLICITADO; fixtures revertidas | RESULTADO_P005_CIERRE_2026_11_29.md | Aprobada en servidor |
| P014-1 | Almacén reconoce; usuario compara caja | Kalium/Epinefrina, fotos reales agrupadas | 29/11/2026 | Sprint-08 | Pruebas de cámara, capturas, galería y comparación del empaque aprobadas por el usuario el 30/11 | Confirmación del usuario + RESULTADO_HU014_FOTOS_REALES_2026_11_29.md | Aprobada |
| P014-2 | Almacén, flujo de IA simulado | Fotos reales como fixture; sin red externa | 29/11/2026 | Sprint-08 | Mensajes/GS1/fechas/rotación aprobados; modo avión y recuperación aprobados por usuario el 30/11 | Confirmación del usuario + CIERRE_CORRECCIONES_HU014_HU015_2026_11_29.md | Aprobada |
| P015-1 | Almacén registra; auditoría del servidor | Perfil/producto/lote temporales revertidos | 29/11/2026 | Sprint-08 / RPC vigente | Formulario real: corregir, cancelar sin escribir, confirmar una RPC y leer inventario; SQL real aprobado | CIERRE_CORRECCIONES_HU014_HU015_2026_11_29.md | Aprobada por consola |
| P015-2 | Almacén; servidor y repositorio con fallo simulado | Operaciones temporales / transporte simulado | 29/11/2026 | Sprint-08 | Nuevo/existente, categoría, lote y stock atómicos; rollback, reintento y doble toque aprobados | CIERRE_CORRECCIONES_HU014_HU015_2026_11_29.md | Corregida y aprobada |
| P015-3 | Administración configura; Almacén usa; otros roles denegados | Perfiles y clave sintéticos revertidos | 29/11/2026 | Sprint-08 | RPC/permisos/cifrado y acceso aprobados en consola; recorrido físico Administración/Almacén aprobado por usuario el 30/11 | Confirmación del usuario + CIERRE_CORRECCIONES_HU014_HU015_2026_11_29.md | Aprobada |
| P006-1 | Enfermería/Técnico crea el pedido; Farmacia abre su listado y actualiza; Farmacia lee la solicitud del área; Jefatura puede consultarla | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P006-2 | Enfermería de áreas A/B, Farmacia, Jefatura y Almacén en sesiones separadas; Cada rol consulta su alcance permitido; Almacén no debe obtener lectura clínica global | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P007-1 | Enfermería/Técnico del área, Farmacia y Jefatura abren la misma ficha; Los tres comparan datos; Jefatura solo consulta | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P007-2 | Farmacia consulta el detalle; Jefatura coteja el historial; Enfermería consulta su ficha dentro de su área | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P008-1 | Farmacia prepara, marca listo y guarda nuevamente si la UI lo permite; Enfermería del área ve el estado; Jefatura compara cabecera e historial | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P008-2 | Dos operadores con cuentas Farmacia autorizadas, en dispositivos/sesiones separados; Enfermería/Jefatura consultan resultado e historial | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P008-3 | Enfermería/Técnico envía solicitud; luego Farmacia marca listo; Farmacia recibe aviso de solicitud; Enfermería del área recibe aviso de recojo | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P009-1 | Farmacia edita cantidades de preparación; Enfermería puede consultar el pedido; Jefatura verifica resultado | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P009-2 | Enfermería solicita 5; Farmacia prepara 3 y justifica; Enfermería revisa lo preparado; Jefatura compara cantidades y motivo | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P010-1 | Farmacia deja listo; Enfermería/Técnico receptor autorizado confirma recepción; Jefatura consulta consumo y lotes; Farmacia comprueba existencias | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P010-2 | Receptores autorizados de Enfermería en sesiones separadas; Farmacia prepara previamente ambas fichas; Farmacia/Jefatura concilian existencias y movimientos | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P010-3 | Enfermería de otra área intenta confirmar; Administración prepara la desactivación de un receptor de prueba; Receptor válido del área confirma después; Farmacia/Jefatura verifican ausencia de descuentos por intentos rechazados | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P010-4 | Cuenta autorizada de Almacén/Administración cambia un precio de catálogo de prueba; Jefatura compara; Farmacia/área consultan la ficha histórica | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P011-1 | Enfermería solicitante cancela; Farmacia rechaza una segunda ficha; Farmacia y el área consultan el resultado; Jefatura revisa actores y motivos | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P011-2 | Farmacia toma el pedido; Enfermería solicitante intenta cancelarlo después; Farmacia/Jefatura revisan acciones e historial | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P011-3 | Enfermería/área, Farmacia y Administración comprueban el cierre; petición negativa controlada por terminal; Jefatura verifica conservación de consumo e historial | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P025-1 | Almacén registra y despacha; Farmacia recibe y prepara; Enfermería confirma recepción del pedido clínico; Jefatura sigue el mismo producto/lote en Kardex | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P025-2 | Farmacia/Almacén realizan devolución física o corrección autorizada de prueba; Jefatura consulta Kardex; Jefatura concilia motivos e importes históricos | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P025-3 | Farmacia o Almacén registra un movimiento legítimo desde otro dispositivo; Jefatura actualiza Kardex; Jefatura compara resumen e historial | Por registrar | — | — | Pendiente | — | Sin ejecutar |
| P026-1 | Propuesta pendiente de acordar: Farmacia exporta; Jefatura valida el documento; Jefatura compara el PDF con la ficha guardada | Por registrar | — | — | Pendiente de desarrollo/condiciones de su sección | — | Sin ejecutar |
| P026-2 | Rol exportador por confirmar al implementar; propuesta: Farmacia; Usuario autorizado abre/recibe el archivo; Jefatura valida | Por registrar | — | — | Pendiente de desarrollo/condiciones de su sección | — | Sin ejecutar |
| P027-1 | Administración prepara integración; identidad Google autorizada concede acceso; rol de envío aún por acordar; Jefatura o destinatario autorizado comprueba carpeta y archivo | Por registrar | — | — | Pendiente de desarrollo/condiciones de su sección | — | Sin ejecutar |
| P027-2 | Rol de envío por acordar; propuesta: Farmacia usando PDF generado; servidor ejecuta con credencial autorizada; Jefatura/destinatario con permiso verifica enlace y versión | Por registrar | — | — | Pendiente de desarrollo/condiciones de su sección | — | Sin ejecutar |
| P028-1 | Jefatura consulta indicadores; Farmacia/Almacén/Enfermería aportan registros controlados ya conocidos; Jefatura concilia | Por registrar | — | — | Pendiente de desarrollo/condiciones de su sección | — | Sin ejecutar |
| P028-2 | Jefatura filtra y actualiza; Farmacia/Almacén/Enfermería operan en otra sesión según su permiso; Jefatura sigue el origen del indicador, sin editar movimientos | Por registrar | — | — | Pendiente de desarrollo/condiciones de su sección | — | Sin ejecutar |
| HU-003 / regresiones de los tres defectos | Verificación técnica histórica; no aceptación manual de un rol operativo | Ver guía HU-003 | 22/11/2026 | Migración receptor/médico 22/11 + código actualizado | 14 pruebas Dart, SQL local y verificación remota sin cambios de datos | Guía HU-003 del 22/11 | Aprobado en código/contrato; manual pendiente |

Para cerrar cada HU:

- [ ] Requisitos de su sección implementados y decisiones necesarias registradas.
- [ ] Migración incremental aplicada/verificada cuando corresponda, sin perder datos.
- [ ] Pruebas acordadas de la HU aprobadas con resultado/evidencia identificables.
- [ ] Diseño móvil, permisos, historial y efectos de stock coherentes.
- [ ] `flutter analyze` sin observaciones tras los cambios y revisión del diff.
- [ ] Commit breve y push a Sprint-08; actualizar documentación y Project con el
  estado real, sin usar una proyección de daily como evidencia de prueba ejecutada.

Este archivo es el plan operativo vigente para esta revisión. No sustituye las
fechas históricas de entrega académica ni borra las observaciones anteriores:
permite cerrar sus discrepancias con evidencia nueva y pasos verificables.


### Kits: sección manual de componentes — 29/11/2026

HU-017/HU-018/HU-019: implementada persistencia por ítem en kit_items.seccion,
con migración aplicada. Los componentes antiguos aparecen en Medicamentos;
Opciones permite moverlos a Insumos o viceversa; Guardar registra el cambio
y la auditoría existente conserva composición anterior/nueva. No cambia stock.

- [ ] Desde Enfermería/Técnico autorizado para gestionar kits de su área:
  mover un componente, guardar, reabrir y consultar ambas secciones.
- [ ] Desde el mismo rol: duplicar el kit y comprobar sección y cantidades.
- [ ] Desde Enfermería/Técnico o Farmacia con permiso de registro: aplicar ese
  kit en Nueva ficha y comprobar la separación sin modificar el kit original.
- [ ] Desde Jefatura con acceso a auditoría: revisar el cambio de composición.

flutter analyze --no-pub sin observaciones. Pruebas funcionales pendientes del
usuario; no se marca aceptación ni cierre de historias por esta implementación.


### Selección múltiple en Kits y Nueva ficha — 29/11/2026

Implementada preparación de ambas secciones en un modal compartido, con
contadores circulares, cantidades, mover, quitar y Guardar. No requiere nueva
migración. Guardar incorpora al formulario; el envío definitivo no cambia.

- [ ] Enfermería/Técnico con permiso de kits: seleccionar varios productos,
  cambiar sección, buscar, mover/quitar y guardar ambas listas en el formulario.
- [ ] Enfermería/Técnico o Farmacia con permiso de registro: repetir en Nueva
  ficha y comprobar cantidades limitadas al stock individual de Farmacia.
- [ ] Ambos flujos: cancelar no cambia la composición previa; reabrir no permite
  duplicar productos ya incluidos. Revisar contadores, teclado y colores del rol.

Pruebas funcionales del usuario pendientes; sin aceptación automática de HU.


### HU-003: destino después de enviar pedido — 29/11/2026

Tras confirmar la creación, Nueva ficha abre el listado de pedidos sin filtros
por estado ni por área de la ficha creada, conservando el alcance del servidor.
Si se abrió desde el listado, vuelve a ese listado, limpia filtros y búsqueda
y actualiza sus datos, sin apilar otra copia. Enfermería muestra el título
Pedidos de mis áreas; Farmacia conserva Atender pedidos de áreas. La edición
existente mantiene su comportamiento. Un fallo al guardar conserva formulario
e idempotencia; un fallo de refresco posterior no hace reenviar una ficha creada.
No requiere migración ni cambia permisos, stock o auditoría.

- [ ] Enfermería/Técnico: enviar desde su menú; comprobar salida al listado
  de sus áreas autorizadas y presencia del pedido recién creado.
- [ ] Enfermería/Técnico: registrar desde un listado filtrado; comprobar regreso
  sin filtros anteriores y sin duplicar la pantalla de listado.
- [ ] Farmacia: comprobar el mismo envío desde su módulo y sus acciones propias.
- [ ] Si el guardado falla, comprobar permanencia de los datos en el formulario.

flutter analyze --no-pub sin observaciones. Validación funcional del usuario
pendiente; no se cierra HU-003 por este ajuste.


### Cancelación y Volver — ajuste del 29/11/2026

El usuario reportó framework.dart: _dependents.isEmpty al pulsar Volver.
Se identificó riesgo de liberar el controlador del motivo mientras el modal
se desmontaba. Fichas y cancelación/rechazo de abastecimiento ahora reutilizan
un diálogo con ciclo de vida propio; se elimina la liberación anticipada y la
espera fija. No se afirma reproducción o resolución funcional sin validación.
Botón/encabezado/confirmación usan color de ficha o módulo; Volver en pastel.
También se retiró el listado de recientes del formulario de nueva ficha.

- [ ] Enfermería/Técnico: abrir Cancelar pedido, escribir motivo y pulsar Volver;
  repetir y cerrar con Atrás del sistema. El pedido debe conservar su estado.
- [ ] Farmacia: repetir cancelar abastecimiento pendiente con motivo sugerido
  y Otro motivo; comprobar Volver sin error ni cancelación accidental.
- [ ] Almacén: repetir Volver en Rechazar solicitud, sin ejecutar rechazo.
- [ ] Con autorización funcional: confirmar con motivo y verificar historial,
  estado y reglas de stock/contra-asiento ya existentes.

flutter analyze --no-pub sin observaciones. Sin pruebas funcionales del agente;
validación del usuario pendiente, sin dar por cerradas las historias.


### Preparación y proyección de stock — 29/11/2026

Aplicados stock de Almacén por producto y cuadros con iconos Material de stock
actual de Farmacia / proyección al entregar. No son reservas. Se eliminan los
atajos de máximo/cero y el chip Despachado antes de entregar; cantidad editable
inicial solicitada completa, con cero disponible y justificación de parciales.
Acción principal evoluciona por estado, acompañada de Guardar avance y Cancelar
según permisos. Migración incremental aplicada en Supabase; sin movimientos de
inventario ejecutados por el agente. Los filtros automáticos del listado quedan
incluidos en esta entrega, con Limpiar filtros debajo de Turno.

- [ ] Farmacia, pedido Solicitado: comprobar cantidad inicial completa, stock de
  Almacén separado y cuadros Ahora en Farmacia / Al entregar con iconos.
- [ ] Farmacia: cambiar cantidades y comprobar proyección, faltante sin negativos,
  cero, límite solicitado y obligación de justificar parciales.
- [ ] Farmacia: iniciar, guardar avance, recargar y marcar listo. Comprobar que
  aparece una sola acción principal por estado y que las cantidades guardadas
  no se reemplazan por la cantidad inicial.
- [ ] Farmacia: falta de stock o todo cero impide marcar listo; nunca se usa
  Almacén como stock directamente entregable. Recibir abastecimiento requiere
  actualizar detalle para consultar las existencias vigentes.
- [ ] Área autorizada: confirmar recepción cuando esté listo, sin operaciones
  propias de Farmacia. Tras entrega se muestra Entregado, sin proyección.
- [ ] Roles autorizados: verificar auditoría y descuento único FEFO en entrega;
  esta revisión no da por aceptadas las HU sin evidencia del usuario.
- [ ] Listado: escribir, cambiar filtros rápido y limpiar; resultados corresponden
  al último criterio y conservan las restricciones de áreas del usuario.

Pruebas funcionales pendientes del usuario; no se generan pedidos de prueba.

Verificación estática de esta entrega: flutter analyze --no-pub sin observaciones.


## Aprobación final de las tres pruebas de HU-003 — 29/11/2026

- [x] **P003-1 APROBADA:** registro General/Neonatología y consulta posterior,
  según confirmación de pruebas manuales del usuario en este chat.
- [x] **P003-2 APROBADA:** parte visual confirmada por el usuario; comprobación
  adicional por consola ejecutada por el agente sobre las RPC de Supabase bajo
  authenticated/ENFERMERIA. Receptor de otra área, inactivo y rol no permitido:
  todos rechazados con SQLSTATE 22023. Control válido aprobado. Sin cabeceras,
  ítems ni auditoría parcial; sin cambios de stock; fixtures revertidas.
- [x] **P003-3 APROBADA:** edición, bloqueo tras preparación e idempotencia,
  según confirmación de pruebas manuales del usuario; no repetida por el agente.

[Informe de la comprobación por consola](../supabase/RESULTADO_P003_2_RECEPTORES_2026_11_29.md).
No se registraron números de ficha ni capturas de las pruebas manuales en este
cierre; la evidencia disponible es la confirmación del usuario. La prueba de
consola cubre lógica PostgreSQL con claims locales, no login/HTTP. Las notas
anteriores de pendientes de P003 quedan sustituidas por este registro; las
pruebas de otras historias conservan su estado. Siguiente revisión: **HU-004**.


## Avance HU-004 — correcciones de código, 29/11/2026

Los dos puntos de Confirmado / por corregir están implementados y marcados.
Migraciones de stock por ID y origen por componente aplicadas en Supabase;
conservados colores y selección múltiple. flutter analyze --no-pub sin observaciones.
P004-1, P004-2 y P004-3 permanecen pendientes: no se ejecutaron pedidos de prueba
ni se atribuye aceptación funcional al resultado del análisis estático.


## Avance de validación HU-004 — 29/11/2026

- [x] P004-1: aprobada manualmente por el usuario.
- [x] P004-2: aprobada por consola, 4 rechazos de origen inválido y ausencia de
  escrituras parciales, con rol authenticated/Enfermería.
- [x] P004-3, servidor: producto fuera de los primeros 500, búsqueda/paginación,
  entrega FEFO temporal de Farmacia (5 → 2) y rechazo de cantidad antigua 5.
- [x] P004-3, interfaz: tres pruebas automatizadas de widgets aprobadas sobre
  Nueva ficha real: Actualizar, enviar sin refresco manual y error de consulta.
  Stock 5→2 simulado; cantidad 5 bloqueada; borrador conservado sin guardar.

La parte visual se acredita mediante las pruebas de widgets autorizadas, no
mediante las consultas del servidor. P004-1, P004-2 y P004-3 quedan aprobadas. Toda la preparación y movimiento de prueba se revirtieron.


## Cierre de las pruebas HU-004 — 29/11/2026

- [x] P004-1: aprobada manualmente por el usuario.
- [x] P004-2: origen falsificado rechazado en servidor, con fixtures revertidas.
- [x] P004-3: servidor con movimiento FEFO real de prueba (5→2) y tres pruebas
  de interfaz por consola sobre RegistroFichaView real con repositorio simulado.

[Informe de interfaz y límites](../supabase/RESULTADO_P004_3_INTERFAZ_AUTOMATIZADA_2026_11_29.md).
No requirió dos emuladores ni cambios en código de aplicación. Se verificó que
Actualizar y Enviar consultan el stock nuevo, bloquean la cantidad antigua y
conservan el borrador; error de consulta también impide el envío. Esta evidencia
complementa la comprobación real de Supabase y sustituye la comprobación visual
manual pendiente por la alternativa solicitada. No equivale a una prueba de dos
dispositivos reales concurrentes. Siguiente historia a revisar: **HU-005**.


### HU-005: precisión de interfaz acordada — 29/11/2026

Seleccionar por nombre y mostrar Kit seleccionado; personalización opcional
solo del pedido, con estado Pedido personalizado al modificar productos o
cantidades. No ofrecer crear/duplicar/guardar una plantilla desde Nueva ficha:
esas acciones corresponden exclusivamente a Gestión de kits. Conservar fuente
por producto y snapshot interno, sin hablar de copiar al solicitante.
Interfaz implementada en Flutter el 29/11: tarjeta Kit seleccionado con nombre,
área y Cambiar; cantidades de lectura hasta Personalizar este pedido. Al cambiar
productos, cantidades o sección aparece Pedido personalizado; volver al contenido
original devuelve su indicador original. Agregar/quitar conserva la referencia y
el origen por producto. Selección y personalización no modifican el catálogo de kits.
Validación: flutter analyze --no-pub, sin observaciones. Pruebas visuales y de uso
pendientes del usuario: seleccionar, personalizar, revertir cantidades, cambiar kit
y conservar productos, retirar componentes y enviar el pedido.
Este fue el primer ajuste de interfaz. Los pendientes de confirmación final,
desglose, componentes inactivos y personalización histórica se resolvieron
en el cierre HU-005 posterior, documentado al final y en la sección de la historia.

### Comprobaciones preliminares HU-005 por consola — 29/11/2026 (superadas por el cierre posterior)

Usuario: guardado exitoso de su pedido confirmado. Agente: personalización en
el dominio real y verificación autenticada en Supabase completadas; composición
histórica, límites por área/estado del kit y excepción histórica aprobados.
P005-2 permanece parcial: stock actualizado y confirmación auditada funcionan,
pero faltan modal final y desglose histórico. Hallazgo adicional: el nombre del
kit histórico cambia al renombrar su plantilla. No se corrigió código durante
estas pruebas. Scripts externos, sin fixtures ni cambios permanentes de stock.
[Resultados y límites](../supabase/RESULTADO_P005_CONSOLA_2026_11_29.md).

## Cierre HU-005 — 29/11/2026

- [x] Modal final completo/incompleto con decisión expresa y Volver a editar.
- [x] Fotografía de disponibilidad, faltantes, exclusiones, nombre del kit,
  personalización, usuario y fecha calculados/registrados por el servidor.
- [x] Resumen histórico en Farmacia/Jefatura y Ver confirmación por evento.
- [x] P005-1, P005-2 y P005-3: aprobadas por consola; cuatro widgets aprobados.
- [x] Migración aplicada a Supabase y agregada a setup; análisis sin observaciones.

El informe final sustituye los pendientes preliminares anotados más arriba.
[Resultados y límites](../supabase/RESULTADO_P005_CIERRE_2026_11_29.md).
El usuario ya confirmó el guardado móvil; el nuevo modal tiene pruebas de widgets,
sin afirmar una nueva aceptación visual manual ni dos dispositivos simultáneos.
Siguiente historia del plan: **HU-014 — Reconocimiento GTIN/fotografía**.

## Revisión HU-014/HU-015 — 29/11/2026

Pruebas de servidor y código ejecutadas; OCR real pendiente por error del proveedor.
No equivalen a historias cerradas: quedan cámara/capturas en celular y observaciones
internas de validación y atomicidad. Prompt conservado, ejemplo 8MG corregido;
no añadir campos nuevos por esta revisión. Usar Flash para extracción OCR.
[Detalle de resultados y pasos del usuario](../supabase/REVISION_HU014_HU015_Y_PRUEBAS_CELULAR_2026_11_29.md).

## HU-014: fotos reales del usuario — 29/11/2026

Segunda clave operativa en extracción con 2.5 Flash para dos productos separados.
Primera sin extracción exitosa. Se compararon campos reales de la vista y se
probó su transformación con la fábrica de la aplicación. Kalium: 25 ampollas,
LUSA, EN-04277, lote 2050075, 31/05/2028. Epinefrina: 100 ampollas, MEDIFARMA,
EN-07381, lote 2070516; fotografía 07-2028, IA devolvió incorrectamente 2029.
No se guardó stock ni se activaron claves automáticamente. P014-1 sigue parcial;
no confundir extracción exitosa con todos los datos correctos.
[Tabla de campos y pasos del celular](../supabase/RESULTADO_HU014_FOTOS_REALES_2026_11_29.md).

## Verificación adicional de pendientes HU-014/HU-015 — 29/11/2026

Siete pruebas de flujo por consola completadas. Confirman recuperación de fotos,
avisos, diferenciación catálogo/IA, limpieza de claves locales y clave de reintento.
También reproducen un defecto: GS1 offline sin fotos pierde lote/vencimiento.
No cerrar las historias: siguen la revisión de fecha de Epinefrina, valores por
defecto, mensajes y guardado parcial de medicamento existente, más el celular.
La última clave facilitada no consiguió extraer las fotos (404/503/timeout).
La propuesta de panel de consumo queda documentada; cuotas de Google por proyecto,
no saldo por llave, y sin inventar porcentajes restantes.
[Informe actualizado](../supabase/VERIFICACION_PENDIENTES_HU014_HU015_2026_11_29.md).

## Pantalla por llave y reejecución de pruebas — 29/11/2026

- [x] Vista administrativa individual, estado, comprobación de llave seleccionada,
  gráfico de solicitudes/tokens, metadatos y fechas. No muestra secretos.
- [x] Métricas seguras y consulta solo Administrador; migración y función desplegadas.
- [x] 17 pruebas Flutter distintas, seis Deno, SQL del panel y SQL HU-015 aprobados.
- [x] Capturas generadas del código real, con datos de ejemplo solo para visualizar
  el gráfico; sin insertar consumo ficticio en Supabase.
- [x] Análisis Flutter y comprobación TypeScript sin errores.

Se mantiene el estado parcial de HU-014/HU-015 y los defectos reproducidos:
el panel no modifica el reconocimiento ni hace atómica la rama de producto
existente. El consumo real comienza con nuevos usos; cuota restante de Google
no disponible por llave, sin estimaciones inventadas.
[Implementación, pruebas y capturas](CONSUMO_Y_ESTADO_CLAVES_IA_2026_11_29.md).

## Reasignación explícita de pruebas — 29/11/2026

Se reescribieron las secciones HU-014/HU-015 y se añadió la guía M1/M2/M3 por rol.
Automatización pendiente del agente: formulario/revisión/confirmación/guardado y
consulta desde interfaz; rutas y visibilidad por rol. No se vuelven a presentar
como pruebas obligatorias del celular. Duplicados, reintento, permisos de RPC,
cifrado y recuperación lógica ya tienen evidencia. Los defectos confirmados se
mantienen como «por corregir», no como «sin ejecutar». Pruebas físicas del usuario:
cámara, galería, cancelación Android, legibilidad/teclado y conexión real.

## Lectura de resultados HU-014/HU-015 aclarada — 29/11/2026

Se añadieron C014-01 a C014-09 y C015-01 a C015-10 dentro de cada historia,
marcando lo ejecutado por consola y su resultado. No se afirma que sean 19 tests
nuevos: son categorías de evidencia de los casos ya ejecutados. P014/P015 completas
siguen parciales cuando tienen defectos o interacción pendiente. Proyecto y
copia de vista previa sincronizados; la copia histórica de work no se sobrescribe.

## Cierre de correcciones HU-014/HU-015 — 29/11/2026

Este registro sustituye los diagnósticos anteriores que indicaban defectos aún
abiertos: mensajes, GS1 offline, fechas/datos predeterminados y atomicidad ya están
corregidos y probados. Añadida rotación de llaves solicitada por el usuario;
función desplegada y migración aplicada. P015-1/P015-2 aprobadas por consola.
P014 y P015-3 siguen parciales solo por pruebas físicas/revisión de lectura OCR.

[Implementación, pruebas y límites vigentes](../supabase/CIERRE_CORRECCIONES_HU014_HU015_2026_11_29.md).
La fecha válida pero mal leída de Epinefrina no se declara corregida por validar
calendario: se compara con el empaque y se corrige en revisión antes de guardar.

Verificación final del **30/11/2026**: pruebas del panel y de acceso/redirector por
rol aprobadas; tabla de evidencias actualizada y copia de vista previa sincronizada.

## Captura y acciones HU-014 — 30/11/2026

- [x] Botones de captura, análisis y llenado manual uniformados en naranja Almacén.
  Mínimo una foto como ayuda; analizar habilitado según imágenes y con contador.
- [x] Llenado manual realmente sin IA, conservando GS1/fotos y consultando catálogo.
  Procesamiento manual diferenciado del análisis; bloqueo durante captura/análisis.
- [x] Seis pruebas externas aprobadas: estados/cancelación/quitar/cuatro fotos,
  manual sin IA, fallo/reintento, navegación exitosa y ancho 320/texto ampliado.

[Flujo y evidencia](AJUSTE_FLUJO_CAPTURAS_HU014_2026_11_30.md).
Se mantienen pendientes las comprobaciones físicas M1/M2/M3, sin nueva migración.

- [x] **Guardado opcional en galería (30/11):** interruptor apagado por defecto,
  antes de las acciones y en el mismo box blanco. Solo próximas capturas de cámara;
  elección conservada al pasar al formulario. Con el interruptor apagado se conserva
  la foto para analizar. Resultado de copia dentro del recuadro, sin tapar botones.
  Seis pruebas dirigidas reejecutadas y aprobadas. Guía M1 actualizada.

- [x] **Revisión visual de Registrar medicamento (30/11):** tema Almacén, toggle
  heredado del módulo, selectores con marco, fotos al ancho, botón breve y modal
  descriptivo. Confirmación al salir por flecha/Atrás; éxito de guardado sale sin
  otro aviso. Formulario real, cancelación/salida y colores probados por consola.
  [Detalle actualizado](AJUSTE_FLUJO_CAPTURAS_HU014_2026_11_30.md).

## Cierre de la revisión técnica del Sprint 6 — 30/11/2026

Cambios de esta ronda consolidados en Sprint-08: correcciones de reconocimiento,
llaves, lotes/ingresos y revisión del formulario, según la evidencia anterior.
Encabezado final **Captura y reconocimiento con IA**, naranja de Almacén y letras
blancas; escáner identificado como Escanear código de barras. Análisis Flutter
sin observaciones. Este cierre de revisión de código no cambia las comprobaciones
físicas M1/M2/M3 todavía pendientes ni acredita su aceptación manual.

- [x] **Afinado de HU-014/HU-015 (30/11):** nombre completo multilínea y Aplicar
  formato separado; tarjetas de fotos en filas de ancho completo con borde naranja.
  Volver a analizar fotos pide confirmación, cancelar/fallar conserva correcciones.
  Confirmar registro agrupado/alineado, con botones adaptables fuera del scroll.
  Tres pruebas dirigidas aprobadas; análisis limpio. Sin nueva migración.
  [Diseño y comportamiento vigentes](AJUSTE_FLUJO_CAPTURAS_HU014_2026_11_30.md).

## Aprobación manual HU-014/HU-015 — 30/11/2026

El usuario volvió a citar la guía completa (preparación Administrador, cámara/
escaneo/fotos/galería/comparación del empaque, modo avión y recuperación, revisión/
corrección/confirmación del ingreso) e indicó: **«aprobado, ya lo comprobé»**.
Se registra aceptación de esos recorridos y cierre de P014-1/P014-2/P015-3 junto
con P015-1/P015-2 ya aprobadas por consola. No se inventa identificador de APK,
modelo del celular ni registros de ingreso que el usuario no informó.

Este registro sustituye las referencias históricas a pruebas físicas pendientes.
Observación visual posterior: icono junto al GTIN y botón de fotos comparten el
análisis si hay imágenes. Propuesta pendiente de decisión: dejar arriba solo
búsqueda GTIN/escáner y concentrar IA en el panel de fotos. No se retiró el icono.

## Ajuste de flujo GTIN acordado tras la aprobación — 30/11/2026

- [x] Lectura GTIN consulta automáticamente: medicamento existente ofrece Cancelar /
  Ingresar nuevo lote y abre formulario precargado sin pasar por fotos.
- [x] Código nuevo pasa a fotos; deshabilitado no permite ingreso; error al consultar
  no se declara producto nuevo. GS1 y recuperación de datos conservados.
- [x] Retirada estrella/búsqueda junto al GTIN en el formulario; análisis IA solo en
  fotografías. Teclado GTIN no inicia un análisis de fotos inesperado.
- [x] Once comprobaciones dirigidas aprobadas (cinco nuevas, seis de captura) y análisis
  limpio. Sin cambios SQL. Aprobación manual anterior conservada; el ajuste posterior
  tiene evidencia por consola, sin atribuirle una nueva prueba manual al usuario.

[Flujo vigente](AJUSTE_FLUJO_CAPTURAS_HU014_2026_11_30.md).
