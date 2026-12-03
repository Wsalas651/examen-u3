# Inicio administrativo y autoría en auditoría

03/12/2026. Implementado; pendiente de comprobación visual del usuario.

## Inicio y navegación

Cuatro tarjetas con rutas filtradas, barras por área y tarjetas de estado de
claves. Única acción rápida Kardex. Los accesos Farmacia/Almacén/Enfermería/
Jefatura mantienen el usuario autenticado; no hay inicio de sesión delegado ni
cambio del actor por cambiar el color del módulo. Cambios operativos conservan
sus permisos y validaciones: entrar a un módulo no concede acciones vetadas por
las reglas de la RPC (por ejemplo, recepción clínica exclusiva del área).

Claves: comprobación automática no bloqueante por sesión/proceso; cada clave
se prueba individualmente con el servidor existente, sin reemplazarla por otra
para ocultar errores. Se muestran resultados de conexión con su fecha, límites,
timeout y fallos de red. No se consulta ni promete la cuota global de Google.
No hay chequeo continuo ni exposición de credenciales. Volver de módulos no
repite las solicitudes; control manual permite repetirlas conscientemente.

## Revisión de autoría

Inspección de definiciones instaladas y del código de llamadas, sin crear
movimientos funcionales como prueba:

| Operación vigente | Identidad y auditoría |
| --- | --- |
| Fichas: registrar/preparar/listo/entrega/anular | registrar_ficha_hu003 y procesar_atencion_ficha_hu008 usan auth.uid() y auditoría |
| Ingresos/correcciones/precios/lotes | registrar_ingreso_lote_hu024, editar_lote_kardex y editar_medicamento_con_precios toman identidad de sesión |
| Solicitudes/envíos/recepción/rechazo | crear_abastecimiento_secciones y procesar_pedido_abastecimiento; esta última delega a procesar_abastecimiento_sin_reporte, que registra al usuario real |
| Diferencias | gestionar_diferencia_abastecimiento mantiene actor y motivo |
| Kits | administrar_kit_hu018 conserva auth.uid() y evento |
| Usuarios/permisos de kits | administrar_usuario_con_kits delega a administrar_usuario_hu020 y pasa auth.uid() a asignar_permiso_kits |
| Áreas/financiamientos/profesionales/colegios/laboratorios/eliminación | RPC administrativas con actor autenticado y registro de cambios |
| Uso/comprobación de claves | gemini-ia valida JWT con auth.getUser(); envía ese id a registrar_uso_clave_ia, reservado a service_role |

La migración agrega eventos IA_COMPROBAR_CLAVE/IA_RECONOCIMIENTO/IA_LISTAR_MODELOS
junto al registro de uso, en una misma transacción. No contiene secretos, fotos
ni prompts. El servidor espera confirmación del registro para dar por completa
una comprobación; en generación preserva la respuesta OCR aunque fallen métricas.
No se reescribieron eventos anteriores ni se atribuyeron pruebas a otra cuenta.

Hay 58 eventos existentes enlazados a perfiles que actualmente son administradores
al consultar. Esto acredita registros existentes, no una prueba funcional de cada
acción posible ni de cada rama de error. Se verificó la delegación, no basta con
buscar un INSERT en la función exterior. Helpers antiguos de escritura directa de
medicamentos siguen en la capa de datos, pero no son el flujo vigente de los
formularios revisados: edición actual usa KardexRepository y registro actual HU024.
No se presume cobertura de funciones futuras que reutilicen esos helpers.

Abrir pantallas, filtros y consultas de solo lectura no genera necesariamente un
evento en auditoria_trazabilidad. No confundir auditoría de cambios confirmados con
un registro de cada clic, ni afirmar que toda navegación queda auditada. Los
intentos rechazados antes de una escritura tampoco son cambios confirmados.

## Verificación

- Consulta de solo lectura del resumen: totales contra profiles/areas/claves,
  rechazo a Farmacia y ausencia de secretos en JSON: PASS.
- Archivo externo: work/verificar_inicio_admin_lectura.sql, fuera del proyecto.
- gemini-ia desplegada con comprobación de persistencia del registro.
- Migración migracion_resumen_inicio_admin_2026_12_03.sql aplicada, incluida en setup.
- flutter analyze --no-pub desde app: sin observaciones. Sin pruebas funcionales de inventario.

## Revisión manual pendiente

1. Administrador inicia sesión: ver comprobación de claves sin bloquear los módulos.
2. Tocar las cuatro tarjetas: verificar vista/estado de destino y retorno.
3. Tocar área, incluida una vacía/Sin área: comprobar filtro de usuarios.
4. Entrar y volver de módulos: sesión conserva administrador, no repetir chequeo.
5. Abrir detalle de una clave, comprobar/cambiar preferida según necesidad y volver:
   refrescar metadatos, nunca mostrar la credencial.
6. Realizar un cambio autorizado desde un módulo y consultar su auditoría: el actor
   debe ser el administrador real. No se ha acreditado este paso funcional aquí.
