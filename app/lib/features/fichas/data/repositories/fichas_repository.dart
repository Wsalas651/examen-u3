import '../../domain/confirmacion_kit_ficha.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../domain/entities/ficha_catalogo_entities.dart';
import '../../domain/ficha_borrador.dart';

/// Repositorio de datos para el ciclo completo de fichas de pedido:
/// - HU-003, HU-004 y HU-005 (Registro, selección con stock y aplicación de kits)
/// - HU-006 y HU-007 (Listado con filtros dinámicos, detalle completo e historial)
/// - HU-008, HU-009, HU-010 y HU-011 (Estados de preparación, despacho parcial, entrega FEFO y anulación con contra-asiento)
/// - Refinamiento de contrato HU-025 (Kardex por medicamento y lote)
class FichasRepository {
  final SupabaseClient _supabase;
  final String? historialFarmacia;

  FichasRepository({SupabaseClient? cliente, this.historialFarmacia})
    : _supabase = cliente ?? Supabase.instance.client;

  Future<List<DateTime>> mesesDisponibles({String? area}) async {
    final datos = await _supabase.rpc(
      'meses_disponibles_pedidos',
      params: {
        'p_tipo': 'FICHAS',
        'p_area': area == 'TODAS' ? null : area,
        'p_historial': historialFarmacia,
      },
    );
    return (datos as List).map((d) => DateTime.parse(d as String)).toList();
  }

  /// Un fallo al refrescar nunca convierte un guardado confirmado en un error.
  Future<ResultadoGuardadoFicha> guardarFichaConActualizacion({
    required String solicitudId,
    required FichaBorrador borrador,
  }) async {
    final ficha = await guardarFicha(
      solicitudId: solicitudId,
      borrador: borrador,
    );
    try {
      final datos = await Future.wait([
        listarFichasRecientes(area: borrador.areaOrigen),
        buscarCatalogoConStock(limite: 300),
      ]);
      return ResultadoGuardadoFicha(
        ficha: ficha,
        recientes: datos[0] as List<FichaRegistrada>,
        catalogo: datos[1] as List<MedicamentoStockFicha>,
      );
    } catch (_) {
      return ResultadoGuardadoFicha(ficha: ficha);
    }
  }

  /// Obtiene áreas autorizadas, financiamientos, doctores, receptores y kits activos.
  Future<ContextoRegistroFicha> obtenerContexto({String? area}) async {
    final respuesta = await _supabase.rpc(
      'contexto_registro_ficha_hu003',
      params: {'p_area': area},
    );
    if (respuesta is! Map) {
      throw Exception(
        'No se pudo obtener el contexto de registro de fichas. Aplica migracion_hu003_hu004_hu005_fichas_2026_11_06.sql.',
      );
    }
    return ContextoRegistroFicha.fromMap(Map<String, dynamic>.from(respuesta));
  }

  Future<ProcedenciaFicha> registrarProcedencia(String nombre) async {
    final respuesta = await _supabase
        .rpc('registrar_procedencia_ficha', params: {'p_nombre': nombre.trim()})
        .timeout(const Duration(seconds: 20));
    if (respuesta is! Map) {
      throw Exception('No se pudo guardar la procedencia.');
    }
    return ProcedenciaFicha.fromMap(Map<String, dynamic>.from(respuesta));
  }

  /// Consulta el catálogo con stock disponible en Farmacia en tiempo real (HU-004).
  Future<List<MedicamentoStockFicha>> buscarCatalogoConStock({
    String busqueda = '',
    int desde = 0,
    int limite = 150,
  }) async {
    final respuesta = await _supabase.rpc(
      'catalogo_stock_ficha_hu004',
      params: {
        'p_busqueda': busqueda.trim(),
        'p_desde': desde,
        'p_limite': limite,
      },
    );
    if (respuesta is! List) return const [];
    return respuesta
        .whereType<Map>()
        .map((m) => MedicamentoStockFicha.fromMap(Map<String, dynamic>.from(m)))
        .toList(growable: false);
  }

  /// Consulta por identidad sin depender de la página visible del catálogo.
  Future<List<MedicamentoStockFicha>> consultarStockProductos(
    Iterable<String> ids,
  ) async {
    final productos = ids.toSet().toList();
    final resultado = <MedicamentoStockFicha>[];
    for (var desde = 0; desde < productos.length; desde += 200) {
      final fin = (desde + 200).clamp(0, productos.length);
      final datos = await _supabase.rpc(
        'stock_ficha_productos_hu004',
        params: {'p_ids': productos.sublist(desde, fin)},
      );
      if (datos is! List) {
        throw Exception(
          'No se pudo consultar el stock de los productos seleccionados.',
        );
      }
      resultado.addAll(
        datos.whereType<Map>().map(
          (m) => MedicamentoStockFicha.fromMap(Map<String, dynamic>.from(m)),
        ),
      );
    }
    return resultado;
  }

  Future<ConfirmacionKitFicha> previsualizarPedidoKit(
    FichaBorrador borrador,
  ) async {
    final datos = await _supabase.rpc(
      'previsualizar_pedido_kit_hu005',
      params: {'p_datos': borrador.toMap(), 'p_ficha': borrador.id},
    );
    if (datos is! Map) throw Exception('No se pudo comprobar el pedido.');
    return ConfirmacionKitFicha(Map<String, dynamic>.from(datos));
  }

  /// Lista las fichas recientes del área para seguimiento y edición en estado SOLICITADO (RF-003).
  Future<List<FichaRegistrada>> listarFichasRecientes({
    String? area,
    int limite = 30,
  }) async {
    final respuesta = await _supabase.rpc(
      'listar_fichas_recientes_hu003',
      params: {'p_area': area, 'p_limite': limite},
    );
    if (respuesta is! List) return const [];
    return respuesta
        .whereType<Map>()
        .map((m) => FichaRegistrada.fromMap(Map<String, dynamic>.from(m)))
        .toList(growable: false);
  }

  static String? _fechaCalendario(DateTime? fecha) => fecha == null
      ? null
      : '${fecha.year.toString().padLeft(4, '0')}-${fecha.month.toString().padLeft(2, '0')}-${fecha.day.toString().padLeft(2, '0')}';

  Future<PaginaFichas> consultarPaginaFichas({
    FiltrosListadoFichas filtros = const FiltrosListadoFichas(),
    int desde = 0,
    int limite = 40,
    bool incluirArrastre = false,
  }) async {
    final respuesta = await _supabase.rpc(
      historialFarmacia == null
          ? incluirArrastre
                ? 'consultar_fichas_periodo_hu006'
                : 'consultar_fichas_por_fecha_hu006'
          : incluirArrastre
          ? 'consultar_historial_farmacia_periodo_hu006'
          : 'consultar_historial_farmacia_hu006',
      params: {
        if (incluirArrastre) 'p_incluir_arrastre': true,
        if (historialFarmacia != null) 'p_historial': historialFarmacia,
        'p_area': filtros.area == 'TODAS' ? null : filtros.area,
        'p_estado': filtros.estado == 'TODOS' ? null : filtros.estado,
        'p_tipo_ficha': filtros.tipoFicha == 'TODOS' ? null : filtros.tipoFicha,
        'p_prioridad': filtros.prioridad == 'TODAS' ? null : filtros.prioridad,
        'p_turno': filtros.turno == 'TODOS' ? null : filtros.turno,
        'p_busqueda': filtros.busqueda.trim().isEmpty
            ? null
            : filtros.busqueda.trim(),
        'p_desde': desde,
        'p_limite': limite,
        'p_fecha_inicio': _fechaCalendario(filtros.fechaInicio),
        'p_fecha_fin': _fechaCalendario(filtros.fechaFin),
      },
    );
    if (respuesta is! Map ||
        respuesta['fichas'] is! List ||
        respuesta['resumen'] is! Map ||
        respuesta['total'] is! num) {
      throw Exception(
        'El servidor no devolvió el listado completo. Actualiza o reintenta la consulta.',
      );
    }
    return PaginaFichas.fromMap(Map<String, dynamic>.from(respuesta));
  }

  /// Accesos que necesitan solo una lista reciente conservan su límite explícito.
  Future<List<FichaRegistrada>> listarFichasConFiltros({
    FiltrosListadoFichas filtros = const FiltrosListadoFichas(),
    int limite = 80,
  }) async =>
      (await consultarPaginaFichas(filtros: filtros, limite: limite)).fichas;

  /// Nunca sustituir un detalle antiguo por un listado parcial sin historial.
  Future<FichaRegistrada> obtenerDetalleFicha(String fichaId) async {
    final respuesta = await _supabase.rpc(
      'obtener_detalle_ficha_hu007',
      params: {'p_ficha_id': fichaId},
    );
    if (respuesta is! Map ||
        respuesta['historial'] is! List ||
        respuesta['items'] is! List) {
      throw Exception(
        'No se pudo obtener el detalle completo y su historial. Reintenta la consulta.',
      );
    }
    return FichaRegistrada.fromMap(Map<String, dynamic>.from(respuesta));
  }

  /// Ejecuta de manera transaccional e idempotente una acción de atención sobre la ficha
  /// (`INICIAR_PREPARACION`, `MARCAR_LISTO_RECOJO`, `CONFIRMAR_ENTREGA`, `ANULAR_FICHA`)
  /// para HU-008, HU-009, HU-010 y HU-011.
  Future<FichaRegistrada> procesarFicha({
    required String operacionId,
    required String fichaId,
    required String accion,
    List<ItemDespachoEdicion> items = const [],
    String? notas,
    String? motivo,
    String? receptorId,
    String? recibidoPor,
    bool confirmarExistencia = false,
  }) async {
    final respuesta = await _supabase.rpc(
      'procesar_atencion_ficha_hu008',
      params: {
        'p_operacion_id': operacionId,
        'p_ficha_id': fichaId,
        'p_accion': accion,
        'p_confirmar_existencia': confirmarExistencia,
        'p_items': items.map((i) => i.toMap()).toList(growable: false),
        'p_notas': (notas != null && notas.trim().isNotEmpty)
            ? notas.trim()
            : null,
        'p_motivo': (motivo != null && motivo.trim().isNotEmpty)
            ? motivo.trim()
            : null,
        'p_receptor_id': (receptorId != null && receptorId.trim().isNotEmpty)
            ? receptorId.trim()
            : null,
        'p_recibido_por': (recibidoPor != null && recibidoPor.trim().isNotEmpty)
            ? recibidoPor.trim()
            : null,
      },
    );
    if (respuesta is! Map) {
      throw Exception('Respuesta inesperada al procesar la ficha de pedido.');
    }
    return FichaRegistrada.fromMap(Map<String, dynamic>.from(respuesta));
  }

  /// Consulta el contrato refinado de Kardex de un medicamento por lote (HU-025 para Sprint 8).
  Future<List<MovimientoKardexContratoHu025>> consultarKardexMedicamentoHu025(
    String medicamentoId, {
    int limite = 150,
  }) async {
    final respuesta = await _supabase.rpc(
      'consultar_kardex_medicamento_hu025',
      params: {'p_medicamento_id': medicamentoId, 'p_limite': limite},
    );
    if (respuesta is! List) {
      throw const FormatException(
        'Respuesta inesperada al consultar el Kardex.',
      );
    }
    return respuesta
        .whereType<Map>()
        .map(
          (m) => MovimientoKardexContratoHu025.fromMap(
            Map<String, dynamic>.from(m),
          ),
        )
        .toList(growable: false);
  }

  /// Registra o actualiza de forma atómica una ficha y la copia de sus ítems (HU-003 / HU-004 / HU-005).
  Future<FichaRegistrada> guardarFicha({
    required String solicitudId,
    required FichaBorrador borrador,
  }) async {
    final respuesta = await _supabase.rpc(
      'registrar_ficha_hu003',
      params: {
        'p_solicitud_id': solicitudId,
        'p_id': borrador.id,
        'p_datos': borrador.toMap(),
      },
    );
    if (respuesta is! Map) {
      throw Exception('Respuesta inesperada al guardar la ficha de pedido.');
    }
    return FichaRegistrada.fromMap(Map<String, dynamic>.from(respuesta));
  }

  /// Traduce excepciones de red y PostgreSQL a mensajes claros para el usuario.
  static String mensajeError(
    Object error, [
    String respaldo = 'No se pudo completar la operación en fichas.',
  ]) {
    if (error is PostgrestException) {
      if (error.code == 'PGRST202') {
        return 'La consulta completa no está disponible en el servidor. Contacta a Administración para actualizarla.';
      }
      final msg = error.message.trim();
      if (error.code == '42501' && msg.isNotEmpty) return msg;
      final texto = '${error.code} $msg ${error.details} ${error.hint}'
          .toLowerCase();
      if (texto.contains('procesar_ficha_dispensacion_hu008_hu011') ||
          texto.contains('listar_fichas_hu006') ||
          texto.contains('obtener_detalle_ficha_hu007') ||
          texto.contains('consultar_kardex_medicamento_hu025')) {
        return 'Falta aplicar en Supabase la migración '
            'docs/supabase/migracion_hu006_a_hu011_atencion_fichas_2026_11_12.sql.';
      }
      if (error.code == 'PGRST202' ||
          texto.contains('contexto_registro_ficha_hu003') ||
          texto.contains('catalogo_stock_ficha_hu004') ||
          texto.contains('registrar_ficha_hu003')) {
        return 'Falta aplicar en Supabase la migración '
            'docs/supabase/migracion_hu003_hu004_hu005_fichas_2026_11_06.sql.';
      }
      if (msg.isNotEmpty) return msg;
    }
    final limpio = error.toString().replaceFirst('Exception: ', '').trim();
    return limpio.isEmpty ? respaldo : limpio;
  }
}

class ResultadoGuardadoFicha {
  final FichaRegistrada ficha;
  final List<FichaRegistrada>? recientes;
  final List<MedicamentoStockFicha>? catalogo;

  const ResultadoGuardadoFicha({
    required this.ficha,
    this.recientes,
    this.catalogo,
  });

  bool get actualizacionPendiente => recientes == null || catalogo == null;
}
