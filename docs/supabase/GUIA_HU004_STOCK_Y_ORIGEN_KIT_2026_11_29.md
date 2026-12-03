# HU-004 — stock por producto y procedencia del kit

Fecha: **29/11/2026**. Correcciones implementadas y migraciones aplicadas en
Supabase. Las pruebas P004-1/P004-2/P004-3 siguen pendientes de aceptación.

## Fallos confirmados antes de corregir

El registro confiaba en origen_kit y confirmar_faltante_kit declarados por el
cliente. La consulta de stock buscaba el ID entre las primeras 500 filas de
consultar_stock_ubicaciones; un producto posterior podía tratarse como sin stock.
El modal solo buscaba localmente en los 300 productos precargados.

## Resultado

- Búsqueda del modal por servidor: nombre, principio activo, presentación,
  laboratorio o GTIN. Página de 100 productos activos, orden estable por nombre
  e ID, botón Cargar más y descarte de respuestas antiguas. La paginación ocurre
  antes de calcular stock, no después de filtrar una página con inactivos.
- Ambas pestañas conservan el mismo catálogo y listas seleccionadas. Conservan
  colores, iconos, cantidades, quitar/mover y Guardar del módulo abierto.
- stock_ficha_productos_hu004 consulta IDs concretos, sin ventana de 500. Registro,
  actualización del formulario y verificación previa al envío consultan el stock
  por esos IDs. El servidor vuelve a validarlo dentro de la operación de registro.
- Se conserva la fórmula vigente de disponibilidad: lotes activos no vencidos
  según el corte de consultar_stock_ubicaciones, separación Almacén/Farmacia y
  exclusión del tránsito legado aún no recibido. No se crean reservas ni consumos.
- dispensacion_items.kit_origen_id guarda procedencia por componente, con FK
  restrictiva e índice. Se valida área, vigencia y pertenencia real a kit_items.
  Declarar origen_kit=true sin fuente válida ya no concede excepción de stock.
- La copia puede editar cantidades o moverse de sección sin perder procedencia.
  Aplicar B conservando A retiene los orígenes de productos distintos; si el mismo
  producto aparece en B, se conserva la regla existente de una sola línea con la
  cantidad/composición copiada de B. No se modifica ninguna plantilla.
- Los añadidos individuales requieren stock en Farmacia. Los componentes con
  origen acreditado conservan faltantes solo con la confirmación ya acordada.
  No se implementa aquí la confirmación final detallada ni su fotografía: siguen
  siendo pendientes propios de HU-005.
- Copias ya guardadas con origen acreditado conservan su fuente aunque luego la
  plantilla cambie/inactive. Para fichas antiguas sin origen por ítem, se admite
  el kit de cabecera solo si acredita pertenencia actual. No se inventan orígenes
  ni se reescriben fichas históricas. Faltantes con procedencia antigua imposible
  de acreditar no reciben automáticamente la excepción.
- Al cambiar el área del borrador se conservan productos, pero se retira su
  procedencia de kits del área anterior y pasan a la validación individual.
- El servidor normaliza origen_kit/kit_origen_id y conserva esa fotografía en
  solicitud_datos, ítems y auditoría existente. Listado/detalle devuelven el origen.
  Kits con componentes usados en fichas mixtas también bloquean su eliminación;
  se ofrece inhabilitar conforme a la regla vigente de historial.

## Migraciones

1. migracion_hu004_stock_por_producto_2026_11_29.sql
2. migracion_hu004_origen_kit_por_item_2026_11_29.sql

Se aplicaron juntas en una transacción tras prevalidación con ROLLBACK. El setup
incluye ambas para instalaciones nuevas; no se ejecutó el setup sobre la base.
Las nuevas funciones solo admiten authenticated; conservan controles de sesión
activa y autorización del área. No se cambian roles, contraseñas ni permisos de
operación de los usuarios.

## Verificación y límites

flutter analyze --no-pub sin observaciones. Consulta de lectura con identidad
ENFERMERIA/rol authenticated: contrato de stock por IDs vacíos, límite de página
y búsqueda remota válida, todos correctos. Metadatos confirman columna persistente,
validador de fuente en registro y retirada de la ventana de 500.
No se crearon fichas, perfiles ni movimientos de prueba para esta entrega.
No se marca ninguna P004 aprobada por estas comprobaciones técnicas.

La integración final debe comprobar búsqueda de un producto fuera de la primera
página, cambio de stock desde otra sesión, intento de origen falsificado y mezcla
de kits A/B. Seguir los roles y preparación de P004 en el plan de cierre. Los
scripts de comprobación técnica permanecen fuera del repositorio en work.


## Validación posterior autorizada por el usuario, 29/11/2026

P004-1 fue confirmada manualmente por el usuario. P004-2 pasó por consola;
P004-3 pasó en su componente de servidor (producto fuera de ventana, cambio
legítimo mediante entrega FEFO y rechazo de stock antiguo). Se revirtieron
fixtures, entregas y auditoría de prueba sin cambiar la numeración real.
La parte visual entre dispositivos de P004-3 sigue pendiente.
Ver [informe y límites](RESULTADO_P004_2_3_SERVIDOR_2026_11_29.md).
Esta actualización sustituye el estado de pendientes descrito antes de ejecutar
estas comprobaciones; no acredita pruebas de interfaz realizadas por el agente.


Actualización posterior del 29/11: la parte de interfaz de P004-3 se verificó
con tres pruebas de widgets por consola autorizadas por el usuario, todas
aprobadas. Ver [informe de interfaz](RESULTADO_P004_3_INTERFAZ_AUTOMATIZADA_2026_11_29.md).
P004-3 queda aprobada con evidencia combinada de servidor e interfaz; no se
atribuye una prueba simultánea de dos dispositivos reales.
