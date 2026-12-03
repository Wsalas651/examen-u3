import '../../../../core/utils/fecha_peru.dart';
import '../../../../core/widgets/nombre_producto_laboratorio.dart';
import '../../../../core/widgets/existencias_producto.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../domain/confirmacion_kit_ficha.dart';
import '../widgets/resumen_confirmacion_kit.dart';
import '../../../../core/widgets/producto_editable.dart';
import '../../../../core/widgets/dialogo_motivo_pedido.dart';
import '../../../../core/theme/tema_pedidos.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/tema_area.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/mensajes_app.dart';
import '../../../almacen/domain/solicitud_id.dart';
import '../../data/repositories/fichas_repository.dart';
import '../../domain/entities/ficha_catalogo_entities.dart';
import '../../domain/ficha_validadores.dart';

/// Vista de detalle completo, preparación en Farmacia, despacho parcial por ítem,
/// salida FEFO al marcar listo, recepción sin segundo descuento y anulación justificada
/// e historial cronológico de auditoría (HU-007, HU-008, HU-009, HU-010 y HU-011).
class FichaDetalleAtencionView extends StatefulWidget {
  final String fichaId;
  final FichaRegistrada? fichaInicial;
  final FichasRepository? repositorio;
  final bool soloLectura;

  const FichaDetalleAtencionView({
    super.key,
    required this.fichaId,
    this.fichaInicial,
    this.repositorio,
    this.soloLectura = false,
  });

  @override
  State<FichaDetalleAtencionView> createState() =>
      _FichaDetalleAtencionViewState();
}

class _FichaDetalleAtencionViewState extends State<FichaDetalleAtencionView> {
  late final FichasRepository _repository =
      widget.repositorio ?? FichasRepository();
  final TextEditingController _notasFarmaciaCtrl = TextEditingController();
  final Map<String, TextEditingController> _obsItemCtrls = {};

  ContextoRegistroFicha? _contexto;
  FichaRegistrada? _ficha;
  List<ItemDespachoEdicion> _edicionItems = const [];

  bool _cargando = true;
  bool _procesandoAccion = false;
  String? _errorCarga;
  String? _operacionIdPendiente;
  String? _accionPendiente;
  bool _huboCambios = false;

  @override
  void initState() {
    super.initState();
    if (widget.fichaInicial != null) {
      _aplicarFichaCargada(widget.fichaInicial!);
    }
    _cargarDetalle();
  }

  @override
  void dispose() {
    _notasFarmaciaCtrl.dispose();
    for (final c in _obsItemCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  String get _rolUsuario => (_contexto?.rol ?? '').toUpperCase();

  List<String> get _areasUsuario => (_contexto?.areas ?? const [])
      .map((a) => a.codigo)
      .toList(growable: false);

  TemaArea get _temaFicha {
    final color = _ficha?.areaTemaColor ?? 'AZUL';
    return TemaArea.desde(color);
  }

  ThemeData get _temaDetalle => TemaPedidos.aplicar(
    context,
    _rolUsuario,
    colorPrincipal: _temaFicha.principal,
  );

  void _aplicarFichaCargada(FichaRegistrada ficha) {
    _ficha = ficha;
    _notasFarmaciaCtrl.text = ficha.notasFarmacia ?? '';

    final nuevosItems = <ItemDespachoEdicion>[];
    for (final item in ficha.items) {
      final cantSugerida =
          (ficha.estado == 'SOLICITADO' && item.cantidadEntregada == 0)
          ? item.cantidadSolicitada
          : item.cantidadEntregada;
      final obsInicial = item.observacionItem ?? '';

      final ctrl = _obsItemCtrls.putIfAbsent(
        item.id,
        () => TextEditingController(text: obsInicial),
      );
      if (ctrl.text != obsInicial) {
        ctrl.text = obsInicial;
      }

      nuevosItems.add(
        ItemDespachoEdicion(
          itemId: item.id,
          medicamentoId: item.medicamentoId,
          nombreComercial: item.nombreComercial,
          cantidadSolicitada: item.cantidadSolicitada,
          cantidadEntregada: cantSugerida,
          farmaciaDisponible: item.farmaciaDisponible,
          observacionItem: obsInicial,
        ),
      );
    }
    _edicionItems = List.unmodifiable(nuevosItems);
  }

  Future<void> _cargarDetalle() async {
    setState(() {
      _cargando = true;
      _errorCarga = null;
    });
    try {
      final resultados = await Future.wait([
        _repository.obtenerContexto(),
        _repository.obtenerDetalleFicha(widget.fichaId),
      ]);
      if (!mounted) return;
      final ctx = resultados[0] as ContextoRegistroFicha;
      final ficha = resultados[1] as FichaRegistrada;
      setState(() {
        _contexto = ctx;
        _aplicarFichaCargada(ficha);
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ficha = null;
        _contexto = null;
        _errorCarga = FichasRepository.mensajeError(
          e,
          'No se pudo cargar el detalle de la ficha.',
        );
        _cargando = false;
      });
    }
  }

  void _cambiarCantidadItem(String itemId, int nuevaCantidad) {
    final ficha = _ficha;
    if (ficha == null || !ficha.puedeEditarDespacho(_rolUsuario)) return;
    setState(() {
      _operacionIdPendiente = null;
      _edicionItems = _edicionItems
          .map((item) {
            if (item.itemId != itemId) return item;
            final tope = item.farmaciaDisponible;
            final ajustada = nuevaCantidad.clamp(0, tope);
            return item.copyWith(cantidadEntregada: ajustada);
          })
          .toList(growable: false);
    });
  }

  void _cambiarObservacionItem(String itemId, String texto) {
    setState(() {
      _operacionIdPendiente = null;
      _edicionItems = _edicionItems
          .map((item) {
            if (item.itemId != itemId) return item;
            return item.copyWith(observacionItem: texto);
          })
          .toList(growable: false);
    });
  }

  void _aplicarSugerenciaObservacion(String itemId, String sugerencia) {
    final ctrl = _obsItemCtrls[itemId];
    if (ctrl != null) {
      ctrl.text = sugerencia;
    }
    _cambiarObservacionItem(itemId, sugerencia);
  }

  Future<void> _ejecutarAccionAtencion({
    required String accion,
    String? notas,
    String? motivo,
    String? receptorId,
    String? recibidoPor,
    required String mensajeExito,
    bool confirmarExistencia = false,
  }) async {
    final ficha = _ficha;
    if (widget.soloLectura || ficha == null || _procesandoAccion) return;

    final errorPermiso = FichaValidadores.validarTransicionAtencion(
      ficha: ficha,
      accion: accion,
      rol: _rolUsuario,
      areasUsuario: _areasUsuario,
    );
    if (errorPermiso != null) {
      MensajesApp.mostrar(context, errorPermiso, tipo: TipoMensaje.error);
      return;
    }

    if (accion == 'MARCAR_LISTO_RECOJO') {
      final errorItems = FichaValidadores.validarDespachoItems(
        _edicionItems,
        notasFarmacia: notas ?? _notasFarmaciaCtrl.text,
        exigirAlMenosUnoEntregado: accion == 'MARCAR_LISTO_RECOJO',
      );
      if (errorItems != null) {
        MensajesApp.mostrar(context, errorItems, tipo: TipoMensaje.advertencia);
        return;
      }
    }

    if (accion == 'ANULAR_FICHA') {
      final errorMotivo = FichaValidadores.validarMotivoAnulacion(motivo);
      if (errorMotivo != null) {
        MensajesApp.mostrar(
          context,
          errorMotivo,
          tipo: TipoMensaje.advertencia,
        );
        return;
      }
    }

    if (_operacionIdPendiente == null || _accionPendiente != accion) {
      _operacionIdPendiente = generarSolicitudId();
      _accionPendiente = accion;
    }

    final cantidadesAntesDeIniciar = accion == 'INICIAR_PREPARACION'
        ? List<ItemDespachoEdicion>.of(_edicionItems)
        : null;
    final notasAntesDeIniciar = _notasFarmaciaCtrl.text;
    setState(() => _procesandoAccion = true);
    try {
      final actualizada = await _repository.procesarFicha(
        operacionId: _operacionIdPendiente!,
        fichaId: ficha.id,
        accion: accion,
        items: accion == 'MARCAR_LISTO_RECOJO' ? _edicionItems : const [],
        notas: notas ?? _notasFarmaciaCtrl.text,
        motivo: motivo,
        receptorId: receptorId,
        recibidoPor: recibidoPor,
        confirmarExistencia: confirmarExistencia,
      );
      if (!mounted) return;
      setState(() {
        _operacionIdPendiente = null;
        _accionPendiente = null;
        _procesandoAccion = false;
        _huboCambios = true;
        _aplicarFichaCargada(actualizada);
        if (cantidadesAntesDeIniciar != null) {
          final anteriores = {
            for (final i in cantidadesAntesDeIniciar) i.itemId: i,
          };
          _edicionItems = _edicionItems.map((i) {
            final anterior = anteriores[i.itemId];
            if (anterior == null) return i;
            _obsItemCtrls[i.itemId]?.text = anterior.observacionItem;
            return i.copyWith(
              cantidadEntregada: anterior.cantidadEntregada,
              observacionItem: anterior.observacionItem,
            );
          }).toList();
          _notasFarmaciaCtrl.text = notasAntesDeIniciar;
        }
      });
      MensajesApp.mostrar(context, mensajeExito, tipo: TipoMensaje.exito);
    } catch (e) {
      if (!mounted) return;
      setState(() => _procesandoAccion = false);
      MensajesApp.mostrar(
        context,
        FichasRepository.mensajeError(e),
        tipo: TipoMensaje.error,
      );
    }
  }

  bool _dialogoAbierto = false;
  bool get _hayCambiosSinGuardar {
    final ficha = _ficha;
    if (ficha == null || !ficha.puedeEditarDespacho(_rolUsuario)) return false;
    return _notasFarmaciaCtrl.text != (ficha.notasFarmacia ?? '') ||
        _edicionItems.any((e) {
          final original = ficha.items.where((i) => i.id == e.itemId).first;
          return e.cantidadEntregada != original.cantidadEntregada ||
              e.observacionItem != (original.observacionItem ?? '');
        });
  }

  Future<bool> _confirmarDescarte() async {
    if (_procesandoAccion || _dialogoAbierto) return false;
    if (!_hayCambiosSinGuardar) return true;
    _dialogoAbierto = true;
    final salir = await showDialog<bool>(
      context: context,
      builder: (ctx) => Theme(
        data: _temaDetalle,
        child: AlertaAdaptable(
          title: const Text('Cambios de preparación sin registrar'),
          content: const Text(
            'El pedido seguirá En preparación. Las cantidades y observaciones que ajustaste se guardan al marcarlo listo; si sales ahora, esos cambios se descartarán.',
          ),
          actions: [
            TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: _temaFicha.principal.withValues(alpha: .10),
                foregroundColor: _temaFicha.principal,
                side: BorderSide(
                  color: _temaFicha.principal.withValues(alpha: .35),
                ),
              ),
              onPressed: () => Navigator.pop(ctx, false),
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('Seguir preparando'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Descartar cambios'),
            ),
          ],
        ),
      ),
    );
    _dialogoAbierto = false;
    return salir == true;
  }

  Future<void> _volverAlListado() async {
    if (await _confirmarDescarte() && mounted) {
      Navigator.of(context).pop(_huboCambios);
    }
  }

  Future<void> _recargarDetalle() async {
    if (await _confirmarDescarte() && mounted) await _cargarDetalle();
  }

  Future<void> _confirmarListo() async {
    final error = FichaValidadores.validarDespachoItems(_edicionItems);
    if (error != null) {
      MensajesApp.mostrar(context, error, tipo: TipoMensaje.advertencia);
      return;
    }
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => Theme(
        data: _temaDetalle,
        child: AlertaAdaptable(
          title: const Text('Marcar listo para recojo'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Estas unidades se separarán y descontarán del stock disponible de Farmacia. El área confirmará después su recepción, sin otro descuento.',
              ),
              const SizedBox(height: 16),
              ..._edicionItems.map(
                (i) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    '${i.nombreComercial}\nSolicitado: ${i.cantidadSolicitada} · Preparado: ${i.cantidadEntregada}${i.observacionItem.isEmpty ? '' : '\n${i.observacionItem}'}',
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: _temaFicha.principal.withValues(alpha: .10),
                foregroundColor: _temaFicha.principal,
                side: BorderSide(
                  color: _temaFicha.principal.withValues(alpha: .35),
                ),
              ),
              onPressed: () => Navigator.pop(ctx, false),
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('Seguir preparando'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.fact_check_rounded),
              label: const Text('Marcar listo'),
            ),
          ],
        ),
      ),
    );
    if (confirmado == true && mounted) {
      await _ejecutarAccionAtencion(
        accion: 'MARCAR_LISTO_RECOJO',
        mensajeExito:
            'Pedido listo para recojo. Unidades descontadas de Farmacia.',
      );
    }
  }

  Future<void> _abrirDialogoConfirmarEntrega() async {
    final ficha = _ficha;
    if (ficha == null ||
        _procesandoAccion ||
        !ficha.puedeConfirmarEntrega(
          rol: _rolUsuario,
          areasUsuario: _areasUsuario,
        )) {
      return;
    }
    final notas = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Theme(
        data: _temaDetalle,
        child: _DialogoRecepcionPedido(
          numero: ficha.numeroFicha,
          unidades: ficha.totalUnidadesEntregadas,
          productos: ficha.items
              .where((i) => i.cantidadEntregada > 0)
              .map((i) => i.medicamentoId)
              .toSet()
              .length,
          receptor: _contexto!.usuarioNombre,
          color: _temaFicha.principal,
        ),
      ),
    );
    if (notas == null || !mounted) return;
    await _ejecutarAccionAtencion(
      accion: 'CONFIRMAR_ENTREGA',
      notas: notas,
      receptorId: _contexto!.usuarioId,
      recibidoPor: _contexto!.usuarioNombre,
      mensajeExito:
          'Recepción confirmada. El pedido quedó cerrado sin otro descuento de stock.',
    );
  }

  Future<void> _abrirDialogoAnularFicha() async {
    final ficha = _ficha;
    if (ficha == null || _procesandoAccion) return;

    final requiereReintegro =
        ficha.estado == 'LISTO_PARA_RECOJO' && ficha.tieneStockPreparado;
    final motivoConfirmado = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DialogoMotivoPedido(
        titulo: requiereReintegro
            ? 'Cancelar y reincorporar productos'
            : 'Cancelar pedido',
        color: _temaFicha.principal,
        mensaje: requiereReintegro
            ? 'Se reincorporarán ${ficha.totalUnidadesEntregadas} unidades a sus mismos lotes en Farmacia. Verifica que nadie las haya recogido. Se conservarán el motivo, el responsable y todos los movimientos.'
            : 'El pedido quedará cancelado, conservando el motivo y el historial. No se modificará stock.',
        confirmacionObligatoria: requiereReintegro
            ? 'Confirmo que todos los productos preparados siguen físicamente en Farmacia y no fueron recogidos.'
            : null,
        accion: requiereReintegro
            ? 'Cancelar y reincorporar'
            : 'Confirmar cancelación',
        validar: FichaValidadores.validarMotivoAnulacion,
      ),
    );

    if (motivoConfirmado == null || !mounted) return;

    await _ejecutarAccionAtencion(
      accion: 'ANULAR_FICHA',
      motivo: motivoConfirmado,
      confirmarExistencia: requiereReintegro,
      mensajeExito: requiereReintegro
          ? 'Pedido cancelado y productos reincorporados a Farmacia.'
          : 'Pedido cancelado conservando su historial.',
    );
  }

  String _formatearFechaHora(DateTime? fecha) {
    if (fecha == null) return '-';
    final f = FechaPeru.calendario(fecha);
    final d = f.day.toString().padLeft(2, '0');
    final m = f.month.toString().padLeft(2, '0');
    final y = f.year;
    final hh = f.hour.toString().padLeft(2, '0');
    final mm = f.minute.toString().padLeft(2, '0');
    return '$d/$m/$y $hh:$mm';
  }

  String _formatearFechaCorta(DateTime? fecha) {
    if (fecha == null) return '-';
    final d = fecha.day.toString().padLeft(2, '0');
    final m = fecha.month.toString().padLeft(2, '0');
    return '$d/$m/${fecha.year}';
  }

  @override
  Widget build(BuildContext context) {
    final tema = _temaFicha;
    final ficha = _ficha;

    return Theme(
      data: _temaDetalle,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _volverAlListado();
        },
        child: Scaffold(
          backgroundColor: tema.suave,
          appBar: AppBar(
            backgroundColor: tema.principal,
            foregroundColor: Colors.white,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: 'Volver al listado',
              onPressed: _volverAlListado,
            ),
            title: Text(
              ficha == null
                  ? 'Detalle del pedido'
                  : '${ficha.numeroFicha} · ${ficha.areaNombre}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            actions: [
              IconButton(
                tooltip: 'Recargar detalle e historial',
                onPressed: _cargando || _procesandoAccion
                    ? null
                    : _recargarDetalle,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: _cargando
              ? const Center(child: CircularProgressIndicator())
              : _errorCarga != null && ficha == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MensajesApp.nota(_errorCarga!, tipo: TipoMensaje.error),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _cargarDetalle,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  ),
                )
              : ficha == null
              ? const SizedBox.shrink()
              : SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: ContenidoAdaptable(
                    anchoMaximo: 1080,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildBannerEstadoYFlujo(ficha, tema),
                        if (ficha.estado == 'LISTO_PARA_RECOJO' &&
                            !ficha.tieneStockPreparado) ...[
                          const SizedBox(height: 12),
                          MensajesApp.nota(
                            'Farmacia debe revisar y confirmar la preparación de este pedido antes del recojo.',
                            tipo: TipoMensaje.informacion,
                          ),
                        ],
                        const SizedBox(height: 14),
                        _buildDatosClinicosYFinanciamiento(ficha, tema),
                        if (ficha.confirmacionKit != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: tema.principal.withValues(alpha: .18),
                              ),
                            ),
                            child: ResumenConfirmacionKit(
                              confirmacion: ficha.confirmacionKit!,
                              tema: tema,
                              historico: true,
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        if (!widget.soloLectura &&
                            ficha.puedeEditarDespacho(_rolUsuario)) ...[
                          _buildNotaModoPreparacion(ficha),
                          const SizedBox(height: 14),
                        ],
                        _buildSeccionItemsCategoria(
                          ficha: ficha,
                          tema: tema,
                          titulo: 'Medicamentos (${ficha.medicamentos.length})',
                          icono: Icons.medication_rounded,
                          items: ficha.medicamentos,
                        ),
                        const SizedBox(height: 14),
                        _buildSeccionItemsCategoria(
                          ficha: ficha,
                          tema: tema,
                          titulo:
                              'Dispositivos Médicos e Insumos (${ficha.dispositivosMedicos.length})',
                          icono: Icons.medical_services_rounded,
                          items: ficha.dispositivosMedicos,
                        ),
                        const SizedBox(height: 14),
                        _buildPanelOperacionAtencion(ficha, tema),
                        const SizedBox(height: 14),
                        _buildSeccionHistorialAuditoria(ficha, tema),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildBannerEstadoYFlujo(FichaRegistrada ficha, TemaArea tema) {
    final pasos = const [
      ('SOLICITADO', 'Solicitado', Icons.description_outlined),
      ('EN_PREPARACION', 'En preparación', Icons.inventory_2_outlined),
      ('LISTO_PARA_RECOJO', 'Listo para recojo', Icons.fact_check_outlined),
      ('ENTREGADO', 'Entregado', Icons.verified_rounded),
    ];
    final indiceActual = pasos.indexWhere((p) => p.$1 == ficha.estado);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: ficha.esUrgente
              ? const Color(0xFFC62828)
              : tema.principal.withValues(alpha: 0.28),
          width: ficha.esUrgente ? 1.6 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _ChipEtiqueta(
                    texto: ficha.numeroFicha,
                    colorTexto: Colors.white,
                    colorFondo: tema.principal,
                    icono: Icons.receipt_long_rounded,
                  ),
                  _ChipEtiqueta(
                    texto: ficha.areaNombre,
                    colorTexto: tema.principal,
                    colorFondo: tema.suave,
                    icono: Icons.local_hospital_rounded,
                  ),
                  _ChipEtiqueta(
                    texto: ficha.esNeonatologia
                        ? 'NEONATOLOGÍA'
                        : 'FICHA GENERAL',
                    colorTexto: const Color(0xFF37474F),
                    colorFondo: const Color(0xFFECEFF1),
                  ),
                  _ChipEtiqueta(
                    texto: 'Turno ${ficha.turno}',
                    colorTexto: const Color(0xFF455A64),
                    colorFondo: const Color(0xFFF1F5F9),
                  ),
                  if (ficha.esUrgente)
                    const _ChipEtiqueta(
                      texto: 'PRIORIDAD URGENTE',
                      colorTexto: Colors.white,
                      colorFondo: Color(0xFFC62828),
                      icono: Icons.priority_high_rounded,
                    ),
                ],
              ),
              _buildBadgeEstado(ficha.estado),
            ],
          ),
          const SizedBox(height: 14),
          if (ficha.estado == 'CANCELADO')
            MensajesApp.nota(
              'FICHA ANULADA · Motivo: "${ficha.motivoAnulacion ?? "Sin motivo especificado"}"\n'
              'Anulado por: ${ficha.anuladoPorNombre ?? "-"} · Fecha: ${_formatearFechaHora(ficha.fechaAnulacion)}',
              tipo: TipoMensaje.error,
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(pasos.length, (i) {
                final paso = pasos[i];
                final completado = indiceActual >= i;
                final actual = indiceActual == i;
                final color = completado
                    ? (actual ? tema.principal : const Color(0xFF2E7D32))
                    : const Color(0xFF94A3B8);
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: completado
                        ? color.withValues(alpha: 0.1)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: completado ? color : const Color(0xFFE2E8F0),
                      width: actual ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(paso.$3, size: 17, color: color),
                      const SizedBox(width: 6),
                      Text(
                        '${i + 1}. ${paso.$2}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: actual
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
        ],
      ),
    );
  }

  Widget _buildBadgeEstado(String estado) {
    final (color, fondo, etiqueta) = switch (estado) {
      'SOLICITADO' => (
        const Color(0xFF0D47A1),
        const Color(0xFFE3F2FD),
        'SOLICITADO',
      ),
      'EN_PREPARACION' => (
        const Color(0xFFE65100),
        const Color(0xFFFFF3E0),
        'EN PREPARACIÓN',
      ),
      'LISTO_PARA_RECOJO' => (
        const Color(0xFF4A148C),
        const Color(0xFFF3E5F5),
        'LISTO PARA RECOJO',
      ),
      'ENTREGADO' => (
        const Color(0xFF1B5E20),
        const Color(0xFFE8F5E9),
        'ENTREGADO',
      ),
      'CANCELADO' => (
        const Color(0xFFB71C1C),
        const Color(0xFFFFEBEE),
        'ANULADO',
      ),
      _ => (const Color(0xFF37474F), const Color(0xFFECEFF1), estado),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        etiqueta,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
      ),
    );
  }

  Widget _buildDatosClinicosYFinanciamiento(
    FichaRegistrada ficha,
    TemaArea tema,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FranjaPedidos(
            titulo: 'Datos del pedido',
            icono: Icons.person_pin_rounded,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 12,
            children: [
              if (!ficha.esNeonatologia) ...[
                _DatoDetalle(
                  etiqueta: 'Paciente',
                  valor: ficha.pacienteNombre,
                  destacado: true,
                ),
                _DatoDetalle(
                  etiqueta: 'Procedencia',
                  valor:
                      ficha.procedencia == 'OTRO' &&
                          (ficha.procedenciaDetalle ?? '').isNotEmpty
                      ? 'OTRO (${ficha.procedenciaDetalle})'
                      : (ficha.procedencia ?? '-'),
                ),
                _DatoDetalle(
                  etiqueta: 'Diagnóstico / Motivo',
                  valor: ficha.diagnosticoMotivo ?? '-',
                ),
              ] else ...[
                _DatoDetalle(
                  etiqueta: 'Madre',
                  valor: ficha.madreNombre ?? '-',
                  destacado: true,
                ),
                _DatoDetalle(
                  etiqueta: 'Recién Nacido (Apellidos)',
                  valor: ficha.recienNacidoApellidos ?? '-',
                  destacado: true,
                ),
                _DatoDetalle(
                  etiqueta: 'Habitación / Cuna',
                  valor: (ficha.habitacion ?? '').isEmpty
                      ? '-'
                      : ficha.habitacion!,
                ),
                _DatoDetalle(
                  etiqueta: 'Tipo de parto',
                  valor: ficha.tipoParto ?? '-',
                ),
              ],
              _DatoDetalle(
                etiqueta: 'Origen del registro',
                valor: ficha.origenRegistro == null
                    ? 'No consta en este registro anterior'
                    : ficha.etiquetaOrigenRegistro,
              ),
              _DatoDetalle(
                etiqueta: ficha.etiquetaRegistrador,
                valor: ficha.solicitadoPorNombre ?? 'Usuario no disponible',
              ),
              _DatoDetalle(
                etiqueta: 'Médico a cargo',
                valor: ficha.doctorNombre ?? '-',
              ),
              _DatoDetalle(
                etiqueta: 'Personal receptor del área',
                valor: ficha.recibidoPor ?? '-',
              ),
              _DatoDetalle(
                etiqueta: 'Financiamiento / Seguro',
                valor: ficha.financiamientoNombreAplicado ?? ficha.tipoAtencion,
              ),
              if (ficha.kitNombre != null && ficha.kitNombre!.isNotEmpty)
                _DatoDetalle(etiqueta: 'Kit', valor: ficha.kitNombre!),
              _DatoDetalle(
                etiqueta: 'Solicitado el',
                valor: _formatearFechaHora(ficha.fechaCreacion),
              ),
              if (ficha.solicitadoPorNombre != null)
                _DatoDetalle(
                  etiqueta: 'Registrado por',
                  valor: ficha.solicitadoPorNombre!,
                ),
              if (ficha.preparadoPorNombre != null)
                _DatoDetalle(
                  etiqueta: 'Inicio de preparación (Farmacia)',
                  valor:
                      '${ficha.preparadoPorNombre!} (${_formatearFechaHora(ficha.fechaPreparacion)})',
                ),
              if (ficha.fechaListoRecojo != null)
                _DatoDetalle(
                  etiqueta: 'Listo para recojo',
                  valor: _formatearFechaHora(ficha.fechaListoRecojo),
                ),
              if (ficha.entregadoPorNombre != null ||
                  ficha.fechaEntrega != null)
                _DatoDetalle(
                  etiqueta: 'Entrega / recepción confirmada',
                  valor:
                      '${_formatearFechaHora(ficha.fechaEntrega)} · ${ficha.entregadoPorNombre ?? "Farmacia"}',
                ),
              _DatoDetalle(
                etiqueta: 'Unidades (Despachado / Solicitado)',
                valor:
                    '${ficha.totalUnidadesEntregadas} / ${ficha.totalUnidadesSolicitadas} und.',
                destacado: true,
              ),
              if (ficha.montoTotalSolicitado > 0)
                _DatoDetalle(
                  etiqueta: 'Valorización referencial Kairos',
                  valor:
                      'Solicitado: S/ ${ficha.montoTotalSolicitado.toStringAsFixed(2)} · Despachado: S/ ${ficha.montoTotalEntregado.toStringAsFixed(2)}',
                ),
            ],
          ),
          if ((ficha.observaciones ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                'Observación clínica de solicitud: ${ficha.observaciones}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF334155),
                ),
              ),
            ),
          ],
          if ((ficha.notasFarmacia ?? '').trim().isNotEmpty &&
              (widget.soloLectura ||
                  !ficha.puedeEditarDespacho(_rolUsuario))) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8E1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFFE082)),
              ),
              child: Text(
                'Nota de Farmacia: ${ficha.notasFarmacia}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF4E342E),
                ),
              ),
            ),
          ],
          if ((ficha.observacionEntrega ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFA5D6A7)),
              ),
              child: Text(
                'Conformidad de recepción del área: ${ficha.observacionEntrega}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF1B5E20),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNotaModoPreparacion(FichaRegistrada ficha) {
    return MensajesApp.nota(
      'Ajusta la cantidad a preparar de cada producto. Si es menor o mayor que la solicitada, indica la justificación. El descuento ocurre al marcar listo para recojo; recibir no vuelve a descontar.',
      tipo: TipoMensaje.informacion,
    );
  }

  Widget _buildSeccionItemsCategoria({
    required FichaRegistrada ficha,
    required TemaArea tema,
    required String titulo,
    required IconData icono,
    required List<FichaRegistradaItem> items,
  }) {
    final puedeEditar =
        !widget.soloLectura && ficha.puedeEditarDespacho(_rolUsuario);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FranjaPedidos(titulo: titulo, icono: icono),
          const SizedBox(height: 12),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Sin ítems registrados en esta categoría.',
                style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 20, color: Color(0xFFE2E8F0)),
              itemBuilder: (context, index) {
                final item = items[index];
                final edicion = _edicionItems
                    .where((e) => e.itemId == item.id)
                    .firstOrNull;
                final cantDespachada =
                    edicion?.cantidadEntregada ?? item.cantidadEntregada;
                final esParcial = cantDespachada != item.cantidadSolicitada;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  NombreProductoLaboratorio(
                                    nombre: item.nombreComercial,
                                    laboratorio: item.laboratorio,
                                    color: tema.principal,
                                  ),
                                  if (item.origenKit)
                                    const _ChipEtiqueta(
                                      texto: 'Kit',
                                      colorTexto: Color(0xFF0D47A1),
                                      colorFondo: Color(0xFFE3F2FD),
                                    ),
                                  if (esParcial &&
                                      (puedeEditar ||
                                          ficha.estado != 'SOLICITADO'))
                                    _ChipEtiqueta(
                                      texto: ficha.estado == 'ENTREGADO'
                                          ? 'Cantidad diferente'
                                          : 'Cantidad ajustada',
                                      colorTexto: Color(0xFFE65100),
                                      colorFondo: Color(0xFFFFF3E0),
                                    ),
                                ],
                              ),
                              if (item.precioUnitarioAplicado != null ||
                                  item.precioKairosAplicado != null ||
                                  (item.porcentajeDescuentoAplicado ?? 0) >
                                      0) ...[
                                const SizedBox(height: 3),
                                Text(
                                  [
                                    if (item.precioUnitarioAplicado != null)
                                      'Neto: S/ ${item.precioUnitarioAplicado!.toStringAsFixed(2)}'
                                    else if (item.precioKairosAplicado != null)
                                      'Kairos: S/ ${item.precioKairosAplicado!.toStringAsFixed(2)}',
                                    if ((item.porcentajeDescuentoAplicado ??
                                            0) >
                                        0)
                                      'Desc. ${item.porcentajeDescuentoAplicado!.toStringAsFixed(0)}%',
                                  ].join(' · '),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _ChipEtiqueta(
                              texto: 'Solicitado: ${item.cantidadSolicitada}',
                              colorTexto: const Color(0xFF1E293B),
                              colorFondo: const Color(0xFFF1F5F9),
                            ),
                            if (ficha.estado == 'ENTREGADO')
                              _ChipEtiqueta(
                                texto: 'Entregado: ${item.cantidadEntregada}',
                                colorTexto: tema.principal,
                                colorFondo: tema.suave,
                              ),
                            if (ficha.estado == 'LISTO_PARA_RECOJO' &&
                                !puedeEditar)
                              _ChipEtiqueta(
                                texto: 'Preparado: ${item.cantidadEntregada}',
                                colorTexto: tema.principal,
                                colorFondo: tema.suave,
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ExistenciasProducto(
                      farmacia: item.farmaciaDisponible,
                      almacen: item.almacenDisponible ?? 0,
                      color: tema.principal,
                      farmaciaPrevista: puedeEditar
                          ? item.farmaciaDisponible - cantDespachada
                          : null,
                    ),
                    if (puedeEditar) ...[
                      const SizedBox(height: 10),
                      CantidadProducto(
                        key: ValueKey('preparar-${item.id}'),
                        cantidad: cantDespachada,
                        minimo: 0,
                        maximo: item.farmaciaDisponible,
                        etiqueta: 'Cantidad a preparar',
                        color: tema.principal,
                        habilitada: !_procesandoAccion,
                        onChanged: (n) => _cambiarCantidadItem(item.id, n),
                      ),
                      const SizedBox(height: 12),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _obsItemCtrls[item.id],
                        minLines: 1,
                        maxLines: null,
                        maxLength: 500,
                        keyboardType: TextInputType.multiline,
                        enabled: !_procesandoAccion,
                        onChanged: (v) => _cambiarObservacionItem(item.id, v),
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: esParcial
                              ? 'Justificación por cantidad diferente *'
                              : 'Observación del ítem (opcional)',
                          hintText:
                              'Ej. Stock parcial en Farmacia, ajuste de dosis o pendiente de reposición',
                          border: const OutlineInputBorder(),
                          filled: esParcial,
                          fillColor: esParcial
                              ? const Color(0xFFFFFBF0)
                              : Colors.transparent,
                        ),
                      ),
                      if (esParcial) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: const Text(
                                'Stock parcial en Farmacia',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              onPressed: () => _aplicarSugerenciaObservacion(
                                item.id,
                                'Stock disponible parcial en Farmacia ($cantDespachada de ${item.cantidadSolicitada} und.)',
                              ),
                            ),
                            ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: const Text(
                                'Sin stock vigente en Farmacia',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              onPressed: () => _aplicarSugerenciaObservacion(
                                item.id,
                                'Sin stock vigente disponible en Farmacia al momento del despacho',
                              ),
                            ),
                            ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: const Text(
                                'Ajuste coordinado con piso',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              onPressed: () => _aplicarSugerenciaObservacion(
                                item.id,
                                'Cantidad ajustada en coordinación con el área clínica',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                    if (!puedeEditar &&
                        (item.observacionItem ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Observación de despacho: ${item.observacionItem}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          color: Color(0xFF9A3412),
                        ),
                      ),
                    ],
                    if (item.lotesDespachados.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Lotes FEFO descontados de Farmacia:',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF334155),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: item.lotesDespachados.map((lote) {
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: lote.fueReingresado
                                        ? const Color(0xFFFFEBEE)
                                        : const Color(0xFFE8F5E9),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'Lote ${lote.numeroLote} · Vence: ${_formatearFechaCorta(lote.fechaVencimiento)} · '
                                    '${lote.cantidad} und.${lote.fueReingresado ? " (Reingresado: ${lote.cantidadReingresada})" : ""}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: lote.fueReingresado
                                          ? const Color(0xFFB71C1C)
                                          : const Color(0xFF1B5E20),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildPanelOperacionAtencion(FichaRegistrada ficha, TemaArea tema) {
    if (widget.soloLectura) return const SizedBox.shrink();
    final puedeIniciar = ficha.puedeIniciarPreparacion(_rolUsuario);
    final puedeEditar =
        !widget.soloLectura && ficha.puedeEditarDespacho(_rolUsuario);
    final puedeMarcarListo = ficha.puedeMarcarListoRecojo(_rolUsuario);
    final puedeEntregar =
        ficha.estado == 'LISTO_PARA_RECOJO' &&
        ficha.puedeConfirmarEntrega(
          rol: _rolUsuario,
          areasUsuario: _areasUsuario,
        );
    final puedeAnular =
        ficha.puedeAnular(rol: _rolUsuario, areasUsuario: _areasUsuario) &&
        (_rolUsuario != 'ENFERMERIA' ||
            ficha.solicitadoPor == _contexto?.usuarioId);
    final preparacionValida =
        _edicionItems.isNotEmpty &&
        _edicionItems.any((i) => i.cantidadEntregada > 0) &&
        _edicionItems.every((i) => !i.superaStockFarmacia);

    if (!puedeIniciar &&
        !puedeEditar &&
        !puedeMarcarListo &&
        !puedeEntregar &&
        !puedeAnular) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tema.principal.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FranjaPedidos(
            titulo: 'Atender pedido',
            icono: Icons.published_with_changes_rounded,
          ),
          const SizedBox(height: 14),
          AccionesAdaptables(
            anchoMinimo: 210,
            acciones: [
              if (puedeIniciar)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: tema.principal,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _procesandoAccion
                      ? null
                      : () => _ejecutarAccionAtencion(
                          accion: 'INICIAR_PREPARACION',
                          mensajeExito:
                              'Ficha ${ficha.numeroFicha} marcada EN PREPARACIÓN.',
                        ),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Iniciar preparación'),
                ),
              if (puedeMarcarListo)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: tema.principal,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _procesandoAccion || !preparacionValida
                      ? null
                      : _confirmarListo,
                  icon: const Icon(Icons.fact_check_rounded),
                  label: const Text('Marcar listo para recojo'),
                ),
              if (puedeEntregar)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: tema.principal,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _procesandoAccion
                      ? null
                      : _abrirDialogoConfirmarEntrega,
                  icon: const Icon(Icons.verified_rounded),
                  label: Text(
                    _rolUsuario == 'ENFERMERIA'
                        ? 'Confirmar recepción'
                        : 'Confirmar entrega',
                  ),
                ),
              if (puedeAnular)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: tema.principal,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _procesandoAccion
                      ? null
                      : _abrirDialogoAnularFicha,
                  icon: const Icon(Icons.cancel_outlined),
                  label: Text(
                    ficha.estado == 'ENTREGADO'
                        ? 'Anular con contra-asiento'
                        : 'Cancelar pedido',
                  ),
                ),
            ],
          ),
          if (puedeMarcarListo && !preparacionValida) ...[
            const SizedBox(height: 12),
            MensajesApp.nota(
              _edicionItems.any((i) => i.superaStockFarmacia)
                  ? 'No se puede marcar listo: falta stock en Farmacia. Recibe el abastecimiento o ajusta las cantidades con justificación.'
                  : 'Prepara al menos una unidad para marcar el pedido listo. Si no se atenderá, cancélalo indicando el motivo.',
              tipo: TipoMensaje.advertencia,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSeccionHistorialAuditoria(FichaRegistrada ficha, TemaArea tema) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FranjaPedidos(
            titulo: 'Historial (${ficha.historial.length})',
            icono: Icons.timeline_rounded,
          ),
          const SizedBox(height: 12),
          if (ficha.historial.isEmpty)
            const Text(
              'Aún no se registran eventos detallados en la bitácora para esta ficha.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: ficha.historial.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 16, color: Color(0xFFE2E8F0)),
              itemBuilder: (context, index) {
                final ev = ficha.historial[index];
                final fotografia = ev.detallesExtra['confirmacion_kit'];
                final esReingreso =
                    ev.tipoEvento.contains('ANULA') ||
                    ev.tipoEvento.contains('REINGRESO');
                final esConsumo =
                    ev.tipoEvento == 'CONSUMO_FICHA_AREA' ||
                    ev.tipoEvento == 'FICHA_ENTREGADA';
                final colorIcono = esReingreso
                    ? const Color(0xFFB3261E)
                    : esConsumo
                    ? const Color(0xFF1B5E20)
                    : tema.principal;

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 2),
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: colorIcono.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        esReingreso
                            ? Icons.replay_circle_filled_rounded
                            : esConsumo
                            ? Icons.check_circle_rounded
                            : Icons.history_edu_rounded,
                        size: 16,
                        color: colorIcono,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                ev.etiquetaEvento,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: colorIcono,
                                ),
                              ),
                              Text(
                                _formatearFechaHora(ev.fechaEvento),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              _ChipEtiqueta(
                                texto: ev.usuarioRol != null
                                    ? '${ev.usuarioNombre} (${ev.usuarioRol})'
                                    : ev.usuarioNombre,
                                colorTexto: const Color(0xFF334155),
                                colorFondo: const Color(0xFFF1F5F9),
                              ),
                              if (ev.numeroLote != null)
                                _ChipEtiqueta(
                                  texto: 'Lote ${ev.numeroLote}',
                                  colorTexto: const Color(0xFF1B5E20),
                                  colorFondo: const Color(0xFFE8F5E9),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            ev.descripcion,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                          if (fotografia is Map) ...[
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: () => showDialog<void>(
                                context: context,
                                builder: (dialogContext) => Theme(
                                  data: _temaDetalle,
                                  child: AlertaAdaptable(
                                    content: ResumenConfirmacionKit(
                                      confirmacion: ConfirmacionKitFicha(
                                        Map<String, dynamic>.from(fotografia),
                                      ),
                                      tema: tema,
                                      historico: true,
                                    ),
                                    actions: [
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.of(dialogContext).pop(),
                                        child: const Text('Cerrar'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.fact_check_outlined),
                              label: const Text('Ver confirmación'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _DatoDetalle extends StatelessWidget {
  final String etiqueta;
  final String valor;
  final bool destacado;

  const _DatoDetalle({
    required this.etiqueta,
    required this.valor,
    this.destacado = false,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 160, maxWidth: 310),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            etiqueta,
            style: const TextStyle(
              fontSize: 11.5,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            valor,
            style: TextStyle(
              fontSize: destacado ? 13.5 : 13,
              fontWeight: destacado ? FontWeight.w800 : FontWeight.w600,
              color: const Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChipEtiqueta extends StatelessWidget {
  final String texto;
  final Color colorTexto;
  final Color colorFondo;
  final IconData? icono;

  const _ChipEtiqueta({
    required this.texto,
    required this.colorTexto,
    required this.colorFondo,
    this.icono,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: colorFondo,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icono != null) ...[
            Icon(icono, size: 14, color: colorTexto),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              texto,
              softWrap: true,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: colorTexto,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DialogoRecepcionPedido extends StatefulWidget {
  final String numero, receptor;
  final int unidades, productos;
  final Color color;
  const _DialogoRecepcionPedido({
    required this.numero,
    required this.receptor,
    required this.unidades,
    required this.productos,
    required this.color,
  });
  @override
  State<_DialogoRecepcionPedido> createState() =>
      _DialogoRecepcionPedidoState();
}

class _DialogoRecepcionPedidoState extends State<_DialogoRecepcionPedido> {
  final _observacion = TextEditingController();
  @override
  void dispose() {
    _observacion.dispose();
    super.dispose();
  }

  Widget _datoResumen(String etiqueta, int cantidad, IconData icono) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: widget.color.withValues(alpha: .07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: widget.color.withValues(alpha: .18)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icono, color: widget.color, size: 18),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    etiqueta,
                    style: TextStyle(
                      fontSize: 13,
                      color: widget.color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '$cantidad',
              style: TextStyle(
                fontSize: 24,
                color: widget.color,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => AlertaAdaptable(
    title: const FranjaPedidos(
      titulo: 'Confirmar recepción',
      icono: Icons.assignment_turned_in_rounded,
    ),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Confirma la recepción del pedido ${widget.numero}.'),
        const SizedBox(height: 14),
        CuadriculaPanel(
          esResumen: true,
          children: [
            _datoResumen(
              'Unidades',
              widget.unidades,
              Icons.inventory_2_outlined,
            ),
            _datoResumen(
              'Productos',
              widget.productos,
              Icons.medication_outlined,
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          'Sin otro descuento de stock.',
          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 16),
        InputDecorator(
          decoration: const InputDecoration(
            labelText: 'Personal que recibe',
            prefixIcon: Icon(Icons.person_outline_rounded),
          ),
          child: Text(widget.receptor),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _observacion,
          minLines: 2,
          maxLines: 4,
          maxLength: 500,
          decoration: const InputDecoration(
            labelText: 'Observación de recepción (opcional)',
            prefixIcon: Icon(Icons.edit_note_rounded),
          ),
        ),
      ],
    ),
    actions: [
      TextButton.icon(
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.arrow_back_rounded),
        label: const Text('Volver'),
      ),
      FilledButton.icon(
        onPressed: () => Navigator.pop(context, _observacion.text.trim()),
        icon: const Icon(Icons.check_circle_outline_rounded),
        label: const Text('Confirmar recepción'),
      ),
    ],
  );
}
