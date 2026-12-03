import '../../../../core/services/periodo_consulta_pedidos.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../../core/widgets/mensajes_app.dart';
import '../../../../core/utils/periodo_pedidos.dart';
import '../../../../core/widgets/filtro_mes_pedidos.dart';
import '../../../../core/widgets/panel_filtros_pedidos.dart';
import '../../../../core/widgets/paginacion_pedidos.dart';
import '../../../../core/utils/fecha_peru.dart';
import '../../../../core/widgets/filtros_fecha_pedidos.dart';
import '../../../../core/widgets/nombre_producto_laboratorio.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../data/repositories/stock_ubicaciones_repository.dart';
import '../../domain/entities/stock_ubicacion_entity.dart';
import '../../../../core/widgets/existencias_producto.dart';
import '../../../../core/widgets/producto_editable.dart';
import '../../../../core/widgets/selector_catalogo.dart';
import '../../../../core/widgets/dialogo_motivo_pedido.dart';
import '../../../../core/theme/tema_pedidos.dart';
import 'dart:math';
import '../../../../core/widgets/diseno_adaptable.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../domain/entities/pedido_abastecimiento_entity.dart';
import '../states/almacen_state.dart';
import '../viewmodels/almacen_viewmodel.dart';
import 'crear_solicitud_abastecimiento_view.dart';
import 'diferencias_abastecimiento_view.dart';
import '../widgets/historial_pedido_abastecimiento.dart';

/// HU-029 / HU-030: Visualización, despacho y seguimiento de solicitudes de abastecimiento.
/// Utilizable tanto por Almacén General (HU-030) como por Farmacia Central.
class SolicitudesAbastecimientoView extends StatefulWidget {
  final bool esModoFarmacia;
  final bool soloLectura;
  final String? solicitudId;
  final String? estadoInicial;
  final String origenInicial;
  final bool soloPorCompletarInicial;
  final StockUbicacionesRepository existenciasRepository;

  const SolicitudesAbastecimientoView({
    super.key,
    this.esModoFarmacia = false,
    this.soloLectura = false,
    this.solicitudId,
    this.estadoInicial,
    this.origenInicial = 'SOLICITUD_FARMACIA',
    this.soloPorCompletarInicial = false,
    this.existenciasRepository = const StockUbicacionesRepository(),
  });

  @override
  State<SolicitudesAbastecimientoView> createState() =>
      _SolicitudesAbastecimientoViewState();
}

class _SolicitudesAbastecimientoViewState
    extends State<SolicitudesAbastecimientoView> {
  int _revisionHistorial = 0;
  final _periodoUsuario = PeriodoConsultaPedidos.instance;
  String? _usuarioPeriodo;
  bool _ignorarPeriodo = false, _periodoPreparado = false;
  Map<String, StockUbicacionEntity> _stock = {};
  bool _cargandoStock = true;
  String? _errorStock;

  Future<void> _cargarStock() async {
    try {
      final datos = await widget.existenciasRepository.cargar();
      if (mounted) {
        setState(() {
          _stock = {for (final p in datos) p.id: p};
          _errorStock = null;
          _cargandoStock = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorStock = 'No se pudieron actualizar las existencias.';
          _cargandoStock = false;
        });
      }
    }
  }

  Future<void> _actualizar() async {
    await Future.wait([
      context.read<AlmacenViewModel>().cargarInventario(
        pedidosDesde: widget.solicitudId == null
            ? PeriodoPedidos.limites(_fechaInicio, _fechaFin).inicio
            : null,
        pedidosHasta: widget.solicitudId == null
            ? PeriodoPedidos.limites(_fechaInicio, _fechaFin).fin
            : null,
        pedidoId: widget.solicitudId,
        incluirArrastre:
            widget.solicitudId == null &&
            PeriodoPedidos.esMesCompleto(_fechaInicio, _fechaFin),
      ),
      _cargarStock(),
    ]);
    if (mounted) setState(() => _revisionHistorial++);
  }

  Future<void> _inicializarPeriodo() async {
    if (widget.solicitudId != null) {
      setState(() => _periodoPreparado = true);
      await _actualizar();
      return;
    }
    try {
      _usuarioPeriodo = context.read<AuthViewModel>().currentUser?.uid;
    } catch (_) {
      _usuarioPeriodo = null;
    }
    await _periodoUsuario.prepararUsuario(_usuarioPeriodo);
    if (!mounted || _periodoUsuario.usuarioId != _usuarioPeriodo) return;
    setState(() {
      _copiarPeriodo();
      _periodoPreparado = true;
    });
    _periodoUsuario.addListener(_alCambiarPeriodo);
    await _actualizar();
  }

  void _copiarPeriodo() {
    for (final filtros in _porOrigen.values) {
      filtros.inicio = _periodoUsuario.inicio;
      filtros.fin = _periodoUsuario.fin;
      filtros.pagina = 0;
    }
  }

  void _alCambiarPeriodo() {
    if (!mounted ||
        _ignorarPeriodo ||
        _periodoUsuario.usuarioId != _usuarioPeriodo) {
      return;
    }
    setState(_copiarPeriodo);
    if (ModalRoute.of(context)?.isCurrent != false) _actualizar();
  }

  void _avisarSincronizacion(bool guardado) {
    if (!guardado && mounted && _periodoUsuario.usuarioId == _usuarioPeriodo) {
      MensajesApp.mostrar(
        context,
        'Período aplicado. No se pudo sincronizar con tu cuenta.',
      );
    }
  }

  Future<void> _aplicarPeriodo(DateTime? inicio, DateTime? fin) async {
    if (_periodoUsuario.usuarioId != _usuarioPeriodo) return;
    _avisarSincronizacion(await _periodoUsuario.cambiar(inicio, fin));
  }

  Future<void> _limpiarFiltros() async {
    if (_periodoUsuario.usuarioId != _usuarioPeriodo) return;
    _ignorarPeriodo = true;
    final guardar = _periodoUsuario.cambiar(
      PeriodoPedidos.mesActual,
      PeriodoPedidos.finMes(PeriodoPedidos.mesActual),
    );
    _ignorarPeriodo = false;
    setState(() {
      _buscar.clear();
      _porOrigen[_origen] = _FiltrosAbastecimiento();
      _copiarPeriodo();
    });
    final consultar = _actualizar();
    _avisarSincronizacion(await guardar);
    await consultar;
  }

  Widget _existencias(String id, {int? cantidad}) {
    if (_cargandoStock) return const Text('Consultando existencias…');
    if (_errorStock != null) return Text(_errorStock!);
    final producto = _stock[id];
    if (producto == null) {
      return const Text('Existencias no disponibles para este producto.');
    }
    return ExistenciasProducto(
      farmacia: producto.farmacia,
      almacen: producto.almacen,
      color: _acento,
      almacenPrevisto: cantidad == null ? null : producto.almacen - cantidad,
    );
  }

  final _buscar = TextEditingController();
  String _origen = 'SOLICITUD_FARMACIA';
  final _porOrigen = <String, _FiltrosAbastecimiento>{
    'SOLICITUD_FARMACIA': _FiltrosAbastecimiento(estado: 'PENDIENTES'),
    'TRASLADO_ALMACEN': _FiltrosAbastecimiento(),
  };
  bool _incluyeOrigen(PedidoAbastecimientoEntity p) => p.iniciativa == _origen;
  _FiltrosAbastecimiento get _actual => _porOrigen[_origen]!;
  DateTime? get _fechaInicio => _actual.inicio;
  DateTime? get _fechaFin => _actual.fin;
  int get _pagina => _actual.pagina;
  set _pagina(int v) => _actual.pagina = v;
  String get _filtroEstado => _actual.estado;
  set _filtroEstado(String v) => _actual.estado = v;

  void _cambiarPestana(String origen, {bool recargar = true}) {
    setState(() {
      _actual.busqueda = _buscar.text;
      _origen = origen;
      _ajustarEstadoEnvios();
      _buscar.text = _actual.busqueda;
    });
    if (recargar) _actualizar();
  }

  void _ajustarEstadoEnvios() {
    if (_origen == 'TRASLADO_ALMACEN' &&
        !const {'TODOS', 'LISTO', 'COMPLETADOS'}.contains(_actual.estado)) {
      _actual.estado = 'TODOS';
      _actual.pagina = 0;
    }
  }

  bool _coincideEstado(PedidoAbastecimientoEntity s, String filtro) =>
      switch (filtro) {
        'PENDIENTES' => s.esPendiente,
        'EN_PREPARACION' => s.esEnPreparacion,
        'LISTO' => s.esListo && !s.confirmadoFarmacia,
        'COMPLETADOS' => s.esCompletado,
        'ARCHIVADOS' => s.esCancelado || s.esRechazado,
        _ => true,
      };

  Widget _pestanas() => AccionesAdaptables(
    anchoMinimo: 145,
    acciones: [
      for (final o in [
        (
          'SOLICITUD_FARMACIA',
          'Solicitudes de Farmacia',
          Icons.receipt_long_outlined,
        ),
        (
          'TRASLADO_ALMACEN',
          'Envíos de Almacén',
          Icons.local_shipping_outlined,
        ),
      ])
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: _origen == o.$1
                ? _acento
                : _acento.withValues(alpha: .08),
            foregroundColor: _origen == o.$1 ? Colors.white : _acento,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          ),
          onPressed: () => _cambiarPestana(o.$1),
          icon: Icon(o.$3),
          label: Text(o.$2, textAlign: TextAlign.center),
        ),
    ],
  );

  Color _colorFiltroEstado(String estado) =>
      estado == 'ARCHIVADOS' ? const Color(0xFFB71C1C) : _acento;

  Widget _tarjetasEstados(
    List<PedidoAbastecimientoEntity> pedidos,
  ) => CuadriculaPanel(
    esResumen: true,
    children: [
      for (final e in [
        ('TODOS', 'Total', Icons.folder_copy_outlined),
        if (_origen != 'TRASLADO_ALMACEN') ...[
          ('PENDIENTES', 'Pendientes', Icons.mark_email_unread_outlined),
          ('EN_PREPARACION', 'En preparación', Icons.inventory_2_outlined),
        ],
        ('LISTO', 'Por recibir', Icons.local_shipping_outlined),
        ('COMPLETADOS', 'Completados', Icons.verified_outlined),
        if (_origen != 'TRASLADO_ALMACEN')
          ('ARCHIVADOS', 'Cancelados', Icons.cancel_outlined),
      ])
        Semantics(
          button: true,
          selected: _filtroEstado == e.$1,
          child: Material(
            color: _filtroEstado == e.$1
                ? _colorFiltroEstado(e.$1).withValues(alpha: .10)
                : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: _colorFiltroEstado(
                  e.$1,
                ).withValues(alpha: _filtroEstado == e.$1 ? .90 : .40),
                width: _filtroEstado == e.$1 ? 2 : 1.5,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => setState(() {
                _filtroEstado = e.$1;
                _actual.soloPorCompletar = false;
                _pagina = 0;
              }),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: _colorFiltroEstado(e.$1).withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _colorFiltroEstado(
                            e.$1,
                          ).withValues(alpha: .20),
                        ),
                      ),
                      child: Icon(
                        e.$3,
                        color: _colorFiltroEstado(e.$1),
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${pedidos.where((s) => _coincideEstado(s, e.$1)).length}',
                            style: TextStyle(
                              color: _colorFiltroEstado(e.$1),
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(e.$2, style: const TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Future<void> _nuevo() async {
    if (widget.soloLectura) return;
    final vm = context.read<AlmacenViewModel>();
    final anterior = vm.ultimoPedidoCreadoId;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CrearSolicitudAbastecimientoView(
          iniciadoPorAlmacen: !widget.esModoFarmacia,
        ),
      ),
    );
    if (!mounted) return;
    if (vm.ultimoPedidoCreadoId != null &&
        vm.ultimoPedidoCreadoId != anterior) {
      _cambiarPestana(
        widget.esModoFarmacia ? 'SOLICITUD_FARMACIA' : 'TRASLADO_ALMACEN',
        recargar: false,
      );
      setState(() {
        _filtroEstado = 'TODOS';
        _pagina = 0;
      });
    }
    await _actualizar();
  }

  static const _porPagina = 10;

  @override
  void dispose() {
    _periodoUsuario.removeListener(_alCambiarPeriodo);
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _verPedido(PedidoAbastecimientoEntity item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SolicitudesAbastecimientoView(
          esModoFarmacia: widget.esModoFarmacia,
          soloLectura: widget.soloLectura,
          solicitudId: item.id,
          existenciasRepository: widget.existenciasRepository,
        ),
      ),
    );
    if (mounted) await _actualizar();
  }

  String _etiquetaEstado(PedidoAbastecimientoEntity item) =>
      switch (item.estado) {
        'PENDIENTE' => 'Pendiente',
        'EN_PREPARACION' => 'En preparación',
        'LISTO' =>
          item.modalidadEntrega == 'RECOJO'
              ? 'Listo para recojo'
              : 'Enviado a Farmacia',
        'COMPLETADO' => 'Completado',
        'CANCELADO' => 'Cancelado',
        'RECHAZADO' => 'Rechazado',
        _ => item.estado,
      };

  Widget _resumen(PedidoAbastecimientoEntity item) {
    final envio = item.iniciativa == 'TRASLADO_ALMACEN';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _acento.withValues(alpha: .2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                envio
                    ? Icons.local_shipping_outlined
                    : Icons.receipt_long_outlined,
                color: _acento,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: _acento,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      item.codigo,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Chip(label: Text(_etiquetaEstado(item))),
              Chip(
                label: Text(
                  envio ? 'Envío de Almacén' : 'Solicitud de Farmacia',
                ),
              ),
            ],
          ),
          _datoPedido(
            Icons.person_outline_rounded,
            envio ? 'Enviado por' : 'Solicitado por',
            item.solicitanteNombre,
          ),
          if ((item.responsableAlmacenNombre ?? '').isNotEmpty &&
              (!envio ||
                  item.responsableAlmacenNombre != item.solicitanteNombre))
            _datoPedido(
              Icons.inventory_2_outlined,
              'Atendido por Almacén',
              item.responsableAlmacenNombre!,
            ),
          _datoPedido(
            Icons.schedule_rounded,
            'Fecha y hora',
            _fechaHora(
              envio
                  ? item.fechaDespacho ?? item.fechaSolicitud
                  : item.fechaSolicitud,
            ),
          ),
          _datoPedido(Icons.wb_twilight_rounded, 'Turno', switch (item.turno) {
            'DIA' => 'Día',
            'TARDE' => 'Tarde',
            'NOCHE' => 'Noche',
            _ => item.turno,
          }),
          const SizedBox(height: 6),
          Text(
            '${item.items.length} productos · ${envio ? item.items.fold<int>(0, (n, i) => n + i.cantidadDespachada) : item.totalUnidadesSolicitadas} unidades ${envio ? 'enviadas' : 'solicitadas'}',
            style: const TextStyle(fontSize: 14),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => _verPedido(item),
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('Ver detalle e historial'),
          ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (_porOrigen.containsKey(widget.origenInicial)) {
      _origen = widget.origenInicial;
    }
    if (widget.soloLectura) _porOrigen['SOLICITUD_FARMACIA']!.estado = 'TODOS';
    if (const {
      'TODOS',
      'PENDIENTES',
      'EN_PREPARACION',
      'LISTO',
      'COMPLETADOS',
      'ARCHIVADOS',
    }.contains(widget.estadoInicial)) {
      _actual.estado = widget.estadoInicial!;
      if (widget.esModoFarmacia &&
          const {
            'TODOS',
            'LISTO',
            'COMPLETADOS',
          }.contains(widget.estadoInicial)) {
        for (final filtros in _porOrigen.values) {
          filtros.estado = widget.estadoInicial!;
        }
      }
    }
    if (widget.soloPorCompletarInicial) {
      for (final filtros in _porOrigen.values) {
        filtros.estado = 'TODOS';
        filtros.soloPorCompletar = true;
      }
    }
    _ajustarEstadoEnvios();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inicializarPeriodo();
    });
  }

  String get _modulo => widget.soloLectura
      ? 'JEFATURA_FARMACIA'
      : widget.esModoFarmacia
      ? 'FARMACIA'
      : 'ALMACEN';
  Color get _acento {
    final state = context.read<AlmacenViewModel>().state;
    if (widget.solicitudId != null && state is AlmacenLoaded) {
      final pedidos = state.solicitudes.where(
        (s) => s.id == widget.solicitudId,
      );
      if (pedidos.isNotEmpty) {
        return TemaPedidos.colorRol(
          pedidos.first.iniciativa == 'TRASLADO_ALMACEN'
              ? 'ALMACEN'
              : 'FARMACIA',
        );
      }
    }
    return TemaPedidos.colorRol(_modulo);
  }

  Color get _rojo => _acento;
  static const _grisFondo = Color(0xFFF4F6FB);
  static const _grisBorde = Color(0xFFE5E7EB);
  static const _blanco = Colors.white;
  static const _texto = Color(0xFF27272A);
  static const _textoSecundario = Color(0xFF6B7280);
  Color get _azulMarino => _acento;
  // Estilo local: mantiene las demás pantallas y unifica las vistas de pedidos.
  ThemeData _temaPedidos(BuildContext context) {
    final base = Theme.of(context);
    final botones = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
    return TemaPedidos.aplicar(
      context,
      _modulo,
      colorPrincipal: _acento,
      base: base.copyWith(
        colorScheme: base.colorScheme.copyWith(
          primary: _rojo,
          onPrimary: _blanco,
          secondary: _rojo,
          onSecondary: _blanco,
          surface: _blanco,
          surfaceTint: Colors.transparent,
          onSurface: _texto,
          error: const Color(0xFFC62828),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: botones.copyWith(
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.disabled) ? _grisBorde : _rojo,
            ),
            foregroundColor: const WidgetStatePropertyAll(_blanco),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: botones.copyWith(
            foregroundColor: WidgetStatePropertyAll(_rojo),
            side: WidgetStatePropertyAll(
              BorderSide(color: _acento.withValues(alpha: .30)),
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: botones.copyWith(
            foregroundColor: const WidgetStatePropertyAll(_textoSecundario),
          ),
        ),
        chipTheme: base.chipTheme.copyWith(
          backgroundColor: _blanco,
          selectedColor: _acento.withValues(alpha: .10),
          checkmarkColor: _acento,
          side: const BorderSide(color: _grisBorde),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          labelStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: _texto,
          ),
        ),
        inputDecorationTheme: base.inputDecorationTheme.copyWith(
          filled: true,
          fillColor: _grisFondo,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
          labelStyle: const TextStyle(fontSize: 13, color: _textoSecundario),
          hintStyle: const TextStyle(fontSize: 13, color: _textoSecundario),
          errorStyle: TextStyle(fontSize: 12, color: _rojo),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _grisBorde),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: _rojo, width: 1.5),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: _rojo),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: _rojo, width: 1.5),
          ),
        ),
      ),
    );
  }

  Future<T?> _mostrarModal<T>(Widget Function(BuildContext) contenido) =>
      showDialog<T>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => Theme(data: _temaPedidos(ctx), child: contenido(ctx)),
      );

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AlmacenViewModel>();
    final state = vm.state;

    final themeColor = _acento;
    final pedidoDetalle = state is AlmacenLoaded
        ? state.solicitudes.where((p) => p.id == widget.solicitudId).firstOrNull
        : null;

    return Theme(
      data: _temaPedidos(context),
      child: Scaffold(
        backgroundColor: _grisFondo,
        appBar: AppBar(
          toolbarHeight: DisenoAdaptable.altoCabecera(
            context,
            base: widget.solicitudId == null ? kToolbarHeight : 72,
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.solicitudId != null
                    ? 'Detalle de pedido'
                    : widget.soloLectura
                    ? 'Historial de Almacén'
                    : widget.esModoFarmacia
                    ? 'Solicitudes y recepción'
                    : 'Abastecimiento de Farmacia',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              if (widget.solicitudId != null)
                Text(
                  pedidoDetalle?.codigo ?? 'Consultando pedido…',
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  maxLines: 2,
                ),
            ],
          ),
          backgroundColor: themeColor,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          elevation: 0,
          actions: [
            if (widget.solicitudId == null)
              FiltroMesPedidos(
                inicio: _fechaInicio,
                fin: _fechaFin,
                color: _acento,
                habilitado:
                    _periodoPreparado && !vm.isSaving && state is AlmacenLoaded,
                cargarMeses: () =>
                    widget.existenciasRepository.mesesAbastecimiento(_origen),
                onCambio: _aplicarPeriodo,
              ),
            IconButton(
              tooltip: 'Actualizar',
              onPressed: vm.isSaving || !_periodoPreparado ? null : _actualizar,
              icon: const Icon(Icons.refresh_rounded),
            ),
            if (!widget.esModoFarmacia)
              IconButton(
                tooltip: 'Diferencias e historial',
                icon: const Icon(Icons.fact_check_outlined),
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DiferenciasAbastecimientoView(
                        esFarmacia: widget.esModoFarmacia,
                        soloLectura: widget.soloLectura,
                      ),
                    ),
                  );
                  if (mounted) await _actualizar();
                },
              ),
          ],
        ),
        floatingActionButton: widget.solicitudId != null || widget.soloLectura
            ? null
            : FloatingActionButton.extended(
                backgroundColor: _acento,
                foregroundColor: Colors.white,
                onPressed: vm.isSaving || !_periodoPreparado ? null : _nuevo,
                icon: Icon(
                  widget.esModoFarmacia
                      ? Icons.add_shopping_cart_rounded
                      : Icons.add_rounded,
                ),
                label: Text(
                  widget.esModoFarmacia ? 'Nueva solicitud' : 'Nuevo envío',
                ),
              ),
        body: ContenidoAdaptable(
          anchoMaximo: 1100,
          padding: EdgeInsets.zero,
          child: SafeArea(
            child: !_periodoPreparado
                ? Center(child: CircularProgressIndicator(color: themeColor))
                : state is AlmacenLoaded
                ? _buildBody(context, state, vm.isSaving, themeColor)
                : state is AlmacenError
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.cloud_off_rounded,
                            size: 40,
                            color: _textoSecundario,
                          ),
                          const SizedBox(height: 12),
                          Text(state.message, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _actualizar,
                            child: const Text('Reintentar'),
                          ),
                        ],
                      ),
                    ),
                  )
                : Center(child: CircularProgressIndicator(color: themeColor)),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AlmacenLoaded loaded,
    bool isSaving,
    Color themeColor,
  ) {
    final solicitudes = loaded.solicitudes;
    if (widget.solicitudId != null) {
      final encontrados = solicitudes.where((s) => s.id == widget.solicitudId);
      return RefreshIndicator(
        onRefresh: _actualizar,
        child: ListView(
          padding: const EdgeInsets.all(16),
          physics: const AlwaysScrollableScrollPhysics(),
          children: encontrados.isEmpty
              ? [
                  const Text(
                    'No se encontró el pedido. Actualiza para volver a consultar.',
                  ),
                ]
              : [
                  _buildSolicitudCard(
                    context,
                    encontrados.first,
                    loaded,
                    isSaving,
                    numero: 1,
                  ),
                ],
        ),
      );
    }

    final candidatas = solicitudes.where((s) {
      if (!_incluyeOrigen(s)) {
        return false;
      }
      if (_actual.soloPorCompletar && !s.esEnCurso) return false;
      if (_actual.turno != 'TODOS' && s.turno != _actual.turno) {
        return false;
      }
      if (_origen == 'SOLICITUD_FARMACIA' &&
          _actual.justificacion != 'TODAS' &&
          s.justificacion != _actual.justificacion) {
        return false;
      }
      if (_origen != 'SOLICITUD_FARMACIA' &&
          _actual.modalidad != 'TODAS' &&
          s.modalidadEntrega != _actual.modalidad) {
        return false;
      }
      if (_actual.laboratorio != 'TODOS' &&
          !s.items.any(
            (i) => i.laboratorio.trim().toLowerCase() == _actual.laboratorio,
          )) {
        return false;
      }
      final texto = _buscar.text.trim().toLowerCase();
      if (!('${s.codigo} ${s.solicitanteNombre}'.toLowerCase().contains(
        texto,
      ))) {
        return false;
      }
      final fecha = s.iniciativa == 'TRASLADO_ALMACEN'
          ? s.fechaDespacho ?? s.fechaSolicitud
          : s.fechaSolicitud;
      if (!PeriodoPedidos.incluye(
        fecha,
        s.esEnCurso,
        _fechaInicio,
        _fechaFin,
      )) {
        return false;
      }
      return true;
    }).toList();
    final filtradas = candidatas
        .where((s) => _coincideEstado(s, _filtroEstado))
        .toList();
    final laboratorios = <String, String>{};
    for (final pedido in solicitudes.where(_incluyeOrigen)) {
      for (final i in pedido.items) {
        final nombre = i.laboratorio.trim();
        if (nombre.isNotEmpty) {
          laboratorios.putIfAbsent(nombre.toLowerCase(), () => nombre);
        }
      }
    }
    if (_actual.laboratorio != 'TODOS') {
      laboratorios.putIfAbsent(_actual.laboratorio, () => _actual.laboratorio);
    }
    final labs = laboratorios.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final justificaciones =
        solicitudes.where(_incluyeOrigen).map((s) => s.justificacion).toSet()
          ..addAll(['STOCK_CERO', 'RELLENAR_STOCK']);
    if (_actual.justificacion != 'TODAS') {
      justificaciones.add(_actual.justificacion);
    }
    final paginas = max(1, (filtradas.length / _porPagina).ceil());
    final pagina = min(_pagina, paginas - 1);
    final visibles = filtradas
        .skip(pagina * _porPagina)
        .take(_porPagina)
        .toList();
    return RefreshIndicator(
      color: themeColor,
      onRefresh: _actualizar,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 100),
        children: [
          _pestanas(),
          const SizedBox(height: 20),
          PanelFiltrosPedidos(
            children: [
              const FranjaPedidos(
                titulo: 'Estado del abastecimiento',
                icono: Icons.inventory_2_outlined,
              ),
              const SizedBox(height: 12),
              if (_actual.soloPorCompletar)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    children: [
                      InputChip(
                        avatar: Icon(
                          Icons.pending_actions_rounded,
                          size: 18,
                          color: _acento,
                        ),
                        label: const Text('Solo pedidos por completar'),
                        tooltip:
                            'Incluye pendientes, en preparación y por recibir',
                        onDeleted: () => setState(() {
                          _actual.soloPorCompletar = false;
                          _pagina = 0;
                        }),
                      ),
                    ],
                  ),
                ),
              _tarjetasEstados(candidatas),
            ],
          ),
          const SizedBox(height: 20),
          PanelFiltrosPedidos(
            children: [
              const FranjaPedidos(
                titulo: 'Buscar pedidos',
                icono: Icons.manage_search_rounded,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _buscar,
                onChanged: (v) => setState(() {
                  _actual.busqueda = v;
                  _pagina = 0;
                }),
                decoration: const InputDecoration(
                  labelText: 'Buscar código o usuario',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
              const SizedBox(height: 10),
              SelectorCatalogo(
                compacto: true,
                value: _actual.turno,
                mostrarBorde: true,
                decoration: const InputDecoration(
                  labelText: 'Turno',
                  prefixIcon: Icon(Icons.wb_twilight_rounded),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'TODOS',
                    child: Text('Todos los turnos'),
                  ),
                  DropdownMenuItem(value: 'DIA', child: Text('Día')),
                  DropdownMenuItem(value: 'TARDE', child: Text('Tarde')),
                  DropdownMenuItem(value: 'NOCHE', child: Text('Noche')),
                ],
                onChanged: (v) => setState(() {
                  _actual.turno = v ?? 'TODOS';
                  _pagina = 0;
                }),
              ),
              const SizedBox(height: 10),
              SelectorCatalogo(
                compacto: true,
                value: _actual.laboratorio,
                mostrarBorde: true,
                decoration: const InputDecoration(
                  labelText: 'Laboratorio',
                  prefixIcon: Icon(Icons.science_outlined),
                ),
                items: [
                  const DropdownMenuItem(
                    value: 'TODOS',
                    child: Text('Todos los laboratorios'),
                  ),
                  for (final lab in labs)
                    DropdownMenuItem(value: lab.key, child: Text(lab.value)),
                ],
                onChanged: (v) => setState(() {
                  _actual.laboratorio = v ?? 'TODOS';
                  _pagina = 0;
                }),
              ),
              const SizedBox(height: 10),
              if (_origen == 'SOLICITUD_FARMACIA') ...[
                SelectorCatalogo(
                  compacto: true,
                  value: _actual.justificacion,
                  mostrarBorde: true,
                  decoration: const InputDecoration(
                    labelText: 'Justificación',
                    prefixIcon: Icon(Icons.assignment_outlined),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 'TODAS',
                      child: Text('Todas las justificaciones'),
                    ),
                    for (final j in justificaciones)
                      DropdownMenuItem(
                        value: j,
                        child: Text(switch (j) {
                          'STOCK_CERO' => 'Stock cero',
                          'RELLENAR_STOCK' => 'Reposición de stock',
                          _ => j,
                        }),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _actual.justificacion = v ?? 'TODAS';
                    _pagina = 0;
                  }),
                ),
                const SizedBox(height: 10),
              ] else ...[
                SelectorCatalogo(
                  compacto: true,
                  value: _actual.modalidad,
                  mostrarBorde: true,
                  decoration: const InputDecoration(
                    labelText: 'Modalidad',
                    prefixIcon: Icon(Icons.route_outlined),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'TODAS',
                      child: Text('Entrega y recojo'),
                    ),
                    DropdownMenuItem(
                      value: 'ENTREGA',
                      child: Text('Almacén entrega'),
                    ),
                    DropdownMenuItem(
                      value: 'RECOJO',
                      child: Text('Farmacia recoge'),
                    ),
                  ],
                  onChanged: (v) => setState(() {
                    _actual.modalidad = v ?? 'TODAS';
                    _pagina = 0;
                  }),
                ),
                const SizedBox(height: 10),
              ],
              FiltrosFechaPedidos(
                inicio: _fechaInicio,
                fin: _fechaFin,
                color: _acento,
                onInicio: (fecha) => _aplicarPeriodo(fecha, _fechaFin),
                onFin: (fecha) => _aplicarPeriodo(_fechaInicio, fecha),
                onLimpiar: _limpiarFiltros,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${filtradas.length} pedidos encontrados',
            style: const TextStyle(fontSize: 14),
          ),
          const SizedBox(height: 12),
          // 2. Lista de Solicitudes
          if (filtradas.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: _blanco,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _grisBorde),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.inbox_outlined,
                    size: 48,
                    color: Colors.grey.shade400,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'No hay solicitudes en esta categoría',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visibles.length,
              separatorBuilder: (_, __) => const SizedBox(height: 16),
              itemBuilder: (context, index) {
                return _resumen(visibles[index]);
              },
            ),
          if (filtradas.isNotEmpty) ...[
            const SizedBox(height: 12),
            PaginacionPedidos(
              paginaActual: pagina + 1,
              totalPaginas: paginas,
              color: _acento,
              onAnterior: pagina == 0
                  ? null
                  : () => setState(() => _pagina = pagina - 1),
              onSiguiente: pagina + 1 >= paginas
                  ? null
                  : () => setState(() => _pagina = pagina + 1),
            ),
          ],
        ],
      ),
    );
  }

  Widget _datoPedido(IconData icono, String etiqueta, String valor) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icono, size: 18, color: _textoSecundario),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                etiqueta,
                style: const TextStyle(fontSize: 11, color: _textoSecundario),
              ),
              const SizedBox(height: 3),
              Text(
                valor,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _texto,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _cantidadPedido(
    String etiqueta,
    int cantidad, {
    bool devolucion = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            etiqueta,
            style: const TextStyle(fontSize: 12, color: _textoSecundario),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '$cantidad unid.',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: devolucion ? _rojo : _texto,
          ),
        ),
      ],
    ),
  );

  Widget _notaPedido({
    required String area,
    required String etiquetaUsuario,
    required String? usuario,
    required String texto,
    required DateTime? fecha,
    String etiquetaTexto = 'Justificación',
  }) {
    final color = area == 'Almacén'
        ? AppColors.almacenColor
        : AppColors.farmaciaColor;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: .18)),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 3,
            child: ColoredBox(color: color),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      area,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        children: [
                          const WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Icon(
                              Icons.schedule_rounded,
                              size: 13,
                              color: _textoSecundario,
                            ),
                          ),
                          TextSpan(
                            text:
                                ' ${fecha == null ? "Sin fecha registrada" : _fechaHora(fecha)}',
                          ),
                        ],
                      ),
                      style: const TextStyle(
                        fontSize: 12,
                        color: _textoSecundario,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                _textoNota(
                  etiquetaUsuario,
                  usuario?.trim().isNotEmpty == true
                      ? usuario!.trim()
                      : 'Usuario no disponible',
                ),
                const SizedBox(height: 5),
                _textoNota(etiquetaTexto, texto.trim()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _textoNota(String etiqueta, String valor) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$etiqueta: ',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        TextSpan(text: valor),
      ],
    ),
    style: const TextStyle(fontSize: 13, height: 1.35, color: _texto),
  );

  Widget _cabeceraDetalle(String titulo, IconData icono) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: CabeceraMenu(titulo: titulo, icono: icono, color: _acento),
  );

  List<Widget> _productosSeccion(
    List<PedidoAbastecimientoItemEntity> items,
    String categoria,
    String titulo,
    IconData icono,
  ) {
    final productos = items.where((i) => i.categoriaItem == categoria).toList();
    if (productos.isEmpty) return [];
    return [
      _cabeceraDetalle('$titulo (${productos.length})', icono),
      for (final it in productos)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _acento.withValues(alpha: .04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _acento.withValues(alpha: .15)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NombreProductoLaboratorio(
                nombre: it.nombreMedicamento,
                laboratorio: it.laboratorio,
                color: _acento,
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.farmaciaColor.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Solicitado: ${it.cantidadSolicitada} und.',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.farmaciaColor,
                    ),
                  ),
                ),
              ),
              if (it.cantidadDespachada > 0)
                _cantidadPedido('Despachado', it.cantidadDespachada),
              if (it.cantidadDevuelta > 0)
                _cantidadPedido(
                  'Devuelto a Almacén',
                  it.cantidadDevuelta,
                  devolucion: true,
                ),
              const SizedBox(height: 10),
              _existencias(it.medicamentoId),
            ],
          ),
        ),
    ];
  }

  /// Numera la posición en el filtro actual sin cambiar el código ni el ID del pedido.
  Widget _buildSolicitudCard(
    BuildContext context,
    PedidoAbastecimientoEntity item,
    AlmacenLoaded loaded,
    bool isSaving, {
    required int numero,
  }) {
    final esPendiente = item.esPendiente;
    final esEnPreparacion = item.esEnPreparacion;
    final esListo = item.esListo;
    final esCompletado = item.esCompletado;
    final esCancelado = item.esCancelado;
    final esRechazado = item.esRechazado;

    Color estadoColor = _textoSecundario;
    IconData estadoIcon = Icons.info_outline;

    if (esPendiente) {
      estadoColor = _rojo;
      estadoIcon = Icons.new_releases_rounded;
    } else if (esEnPreparacion) {
      estadoColor = _rojo;
      estadoIcon = Icons.inventory_2_rounded;
    } else if (esListo) {
      estadoColor = _rojo;
      estadoIcon = Icons.local_shipping_rounded;
    } else if (esCompletado) {
      estadoColor = _rojo;
      estadoIcon = Icons.check_circle_rounded;
    } else if (esCancelado) {
      estadoColor = _textoSecundario;
      estadoIcon = Icons.cancel_outlined;
    } else if (esRechazado) {
      estadoColor = _rojo;
      estadoIcon = Icons.highlight_off_rounded;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _blanco,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: esPendiente ? _rojo.withValues(alpha: 0.2) : _grisBorde,
          width: esPendiente ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cabeceraDetalle('Datos del pedido', Icons.receipt_long_outlined),
          // Código y estado ocupan filas independientes para evitar recortes.
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: estadoColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '#$numero',
                      semanticsLabel: 'Solicitud número $numero',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: estadoColor,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  item.codigo,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: _texto,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: estadoColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(estadoIcon, size: 16, color: estadoColor),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    esCompletado && item.observacionRecepcion != null
                        ? 'Completado con observación'
                        : switch (item.estado) {
                            'PENDIENTE' => 'Pendiente',
                            'EN_PREPARACION' => 'En preparación',
                            'LISTO' => 'Listo para entrega o recojo',
                            'COMPLETADO' => 'Completado',
                            'CANCELADO' => 'Cancelado',
                            'RECHAZADO' => 'Rechazado',
                            _ => item.estado,
                          },
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: estadoColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _datoPedido(
            Icons.person_outline_rounded,
            item.iniciativa == 'TRASLADO_ALMACEN'
                ? 'Envío iniciado por Almacén'
                : 'Solicitado por',
            item.solicitanteNombre,
          ),
          if ((item.responsableAlmacenNombre ?? '').isNotEmpty)
            _datoPedido(
              Icons.inventory_2_outlined,
              'Responsable de Almacén',
              item.responsableAlmacenNombre!,
            ),
          _datoPedido(
            Icons.schedule_rounded,
            'Fecha de solicitud',
            _fechaHora(item.fechaSolicitud),
          ),
          _datoPedido(Icons.wb_twilight_rounded, 'Turno', switch (item.turno) {
            'DIA' => 'Día',
            'TARDE' => 'Tarde',
            'NOCHE' => 'Noche',
            _ => item.turno,
          }),
          _datoPedido(
            Icons.assignment_outlined,
            'Justificación',
            item.justificacion == 'STOCK_CERO'
                ? 'Stock cero'
                : 'Reposición de stock',
          ),

          if (item.notas?.trim().isNotEmpty ?? false)
            _notaPedido(
              area: item.iniciativa == 'TRASLADO_ALMACEN'
                  ? 'Almacén'
                  : 'Farmacia',
              etiquetaUsuario: 'Registrado por',
              usuario: item.solicitanteNombre,
              etiquetaTexto: item.iniciativa == 'TRASLADO_ALMACEN'
                  ? 'Justificación'
                  : 'Nota',
              texto: item.notas!,
              fecha: item.fechaSolicitud,
            ),
          if ((item.notasAlmacen?.trim().isNotEmpty ?? false) &&
              (item.iniciativa != 'TRASLADO_ALMACEN' ||
                  item.notasAlmacen!.trim() != item.notas?.trim()))
            _notaPedido(
              area: 'Almacén',
              etiquetaUsuario: 'Despachado por',
              usuario: item.responsableAlmacenNombre,
              etiquetaTexto: 'Nota de despacho',
              texto: item.notasAlmacen!,
              fecha: item.fechaDespacho ?? item.fechaListo,
            ),
          if (item.motivoCancelacion?.trim().isNotEmpty ?? false)
            _notaPedido(
              area: 'Farmacia',
              etiquetaUsuario: 'Cancelado por',
              usuario: item.canceladoPorNombre,
              texto: item.motivoCancelacion!,
              fecha: item.fechaCancelacion,
            ),
          if (item.motivoRechazo?.trim().isNotEmpty ?? false)
            _notaPedido(
              area: 'Almacén',
              etiquetaUsuario: 'Rechazado por',
              usuario: item.rechazadoPorNombre,
              texto: item.motivoRechazo!,
              fecha: item.fechaRechazo,
            ),
          if (item.observacionRecepcion?.trim().isNotEmpty ?? false)
            _notaPedido(
              area: 'Farmacia',
              etiquetaUsuario: 'Recibido por',
              usuario: item.responsableFarmaciaNombre,
              etiquetaTexto: 'Observación de recepción',
              texto: item.observacionRecepcion!,
              fecha: item.fechaConfirmacionFarmacia ?? item.fechaCompletado,
            ),
          if (item.modalidadEntrega != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  item.modalidadEntrega == 'ENTREGA'
                      ? Icons.local_shipping_rounded
                      : Icons.directions_walk_rounded,
                  size: 16,
                  color: _rojo,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    item.modalidadEntrega == 'ENTREGA'
                        ? 'Almacén entrega en Farmacia'
                        : 'Farmacia recoge en Almacén',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: _rojo,
                    ),
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),

          ..._productosSeccion(
            item.items,
            'MEDICAMENTO',
            'Medicamentos',
            Icons.medication_outlined,
          ),
          ..._productosSeccion(
            item.items,
            'DISPOSITIVO_MEDICO',
            'Insumos',
            Icons.medical_services_outlined,
          ),

          const SizedBox(height: 20),
          if (esPendiente || esEnPreparacion || esListo) ...[
            const Divider(height: 1, color: _grisBorde),
            const SizedBox(height: 16),
          ],

          if (!widget.soloLectura &&
              (esPendiente || esEnPreparacion || esListo))
            _cabeceraDetalle('Atender pedido', Icons.inventory_2_outlined),
          if (!widget.soloLectura) ...[
            // Acciones en modo Farmacia
            if (widget.esModoFarmacia) ...[
              if (esPendiente)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _aviso(
                      Icons.hourglass_top_rounded,
                      'En espera de atención',
                      'Si hay un error, cancele este pedido y cree una nueva solicitud.',
                      _rojo,
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _acento,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: isSaving
                            ? null
                            : () => _mostrarDialogoCancelar(item),
                        icon: const Icon(Icons.cancel_outlined, size: 18),
                        label: const Text('Cancelar Solicitud'),
                      ),
                    ),
                  ],
                )
              else if (esListo && !item.confirmadoFarmacia)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _acento,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: isSaving
                        ? null
                        : () => _mostrarDialogoRecepcion(item),
                    icon: isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(
                            Icons.check_circle_outline_rounded,
                            size: 18,
                          ),
                    label: const Text('Confirmar recepción física'),
                  ),
                )
              else if (esEnPreparacion)
                _aviso(
                  Icons.inventory_2_outlined,
                  'Almacén está preparando el pedido',
                  'Si necesita cancelarlo, comuníquese físicamente con Almacén. Su personal puede rechazar la solicitud.',
                  _rojo,
                )
              else if (esCompletado)
                Wrap(
                  alignment: WrapAlignment.start,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Icon(Icons.verified_rounded, color: _rojo, size: 16),
                    Text(
                      'Recepción completada el ${_fechaHora(item.fechaCompletado)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: _rojo,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
            ] else ...[
              // HU-030: Acciones en modo Almacén.
              if (esPendiente || esEnPreparacion) ...[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (esPendiente)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: _rojo),
                        onPressed: isSaving
                            ? null
                            : () => _cambiarEstadoPedido(
                                item.id,
                                'EN_PREPARACION',
                              ),
                        icon: const Icon(Icons.back_hand_rounded, size: 18),
                        label: const Text('Tomar pedido'),
                      ),
                    if (esEnPreparacion)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: _rojo),
                        onPressed: isSaving
                            ? null
                            : () => _mostrarDialogoDespacho(item, loaded),
                        icon: const Icon(
                          Icons.local_shipping_rounded,
                          size: 18,
                        ),
                        label: const Text('Preparar despacho'),
                      ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: _rojo),
                      onPressed: isSaving
                          ? null
                          : () => _mostrarDialogoRechazo(item),
                      icon: const Icon(Icons.highlight_off_rounded, size: 18),
                      label: const Text('Rechazar solicitud'),
                    ),
                  ],
                ),
              ] else if (esListo && !item.confirmadoFarmacia)
                _aviso(
                  Icons.hourglass_top_rounded,
                  item.modalidadEntrega == 'RECOJO'
                      ? 'Listo para recojo'
                      : 'Pedido enviado',
                  'Esperando la confirmación de recepción física de Farmacia.',
                  _rojo,
                )
              else if (esCompletado)
                Wrap(
                  alignment: WrapAlignment.start,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Icon(Icons.verified_rounded, color: _rojo, size: 16),
                    Text(
                      'Completado el ${_fechaHora(item.fechaCompletado)}',
                      style: TextStyle(
                        fontSize: 11,
                        color: _rojo,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
            ],
          ],
          const SizedBox(height: 20),
          _cabeceraDetalle('Historial del pedido', Icons.history_rounded),
          HistorialPedidoAbastecimiento(
            pedidoId: item.id,
            revision: Object.hash(_revisionHistorial, loaded),
            color: _acento,
          ),
        ],
      ),
    );
  }

  Future<void> _cambiarEstadoPedido(String pedidoId, String nuevoEstado) async {
    if (widget.soloLectura) return;
    final vm = context.read<AlmacenViewModel>();
    if (vm.isSaving) return;
    if (nuevoEstado == 'EN_PREPARACION') {
      final confirmar = await _mostrarModal<bool>(
        (ctx) => AlertaAdaptable(
          backgroundColor: _blanco,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          title: Row(
            children: [
              Icon(Icons.inventory_2_outlined, color: _rojo),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Confirmar toma de pedido',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: const Text(
            '¿Desea tomar este pedido y comenzar a prepararlo? Farmacia ya no podrá cancelarlo directamente.',
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: _textoSecundario,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('No'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Sí, tomar pedido'),
            ),
          ],
        ),
      );
      if (confirmar != true || !mounted) return;
      final exito = await vm.tomarPedidoAbastecimiento(pedidoId);
      if (exito && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Pedido tomado en preparación.'),
            backgroundColor: _acento,
          ),
        );
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(vm.errorMessage ?? 'No se pudo tomar el pedido.'),
            backgroundColor: _acento,
          ),
        );
      }
    }
  }

  String _fechaHora(DateTime? fecha) =>
      FechaPeru.fechaHora(fecha, separador: ' • ');

  Widget _aviso(IconData icono, String titulo, String texto, Color color) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icono, size: 20, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    texto,
                    style: const TextStyle(
                      fontSize: 12,
                      color: _textoSecundario,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Future<void> _mostrarDialogoCancelar(PedidoAbastecimientoEntity item) async {
    await _mostrarDialogoMotivo(item, cancelar: true);
  }

  Future<bool> _mostrarDialogoRechazo(PedidoAbastecimientoEntity item) =>
      _mostrarDialogoMotivo(item, cancelar: false);

  Future<bool> _mostrarDialogoMotivo(
    PedidoAbastecimientoEntity item, {
    required bool cancelar,
  }) async {
    final opciones = cancelar
        ? [
            'Error en cantidad digitada',
            'Ítem equivocado',
            'Duplicado de turno',
            'Otro motivo',
          ]
        : [
            'Ruptura total de stock',
            'Medicamento en cuarentena',
            'Cancelación coordinada con Farmacia',
            'Solicitud duplicada o errónea',
            'Otro motivo',
          ];
    final vm = context.read<AlmacenViewModel>();
    final resultado = await _mostrarModal<String>(
      (_) => DialogoMotivoPedido(
        titulo: cancelar ? 'Cancelar solicitud' : 'Rechazar solicitud',
        color: _acento,
        mensaje:
            '${item.codigo}\n\n${cancelar ? 'La solicitud quedará archivada. Para corregir cantidades o medicamentos, cree una nueva solicitud.' : 'Se informará a Farmacia y el pedido quedará archivado con su motivo.'}',
        accion: cancelar ? 'Cancelar pedido' : 'Rechazar pedido',
        opciones: opciones,
        validar: (motivo) =>
            motivo.trim().isEmpty ? 'Escriba el motivo para continuar.' : null,
        ejecutar: (motivo) async {
          final exito = cancelar
              ? await vm.cancelarPedidoAbastecimiento(
                  pedidoId: item.id,
                  motivo: motivo,
                )
              : await vm.rechazarPedidoAbastecimiento(
                  pedidoId: item.id,
                  motivo: motivo,
                );
          return exito ? null : vm.errorMessage ?? 'Intente nuevamente.';
        },
      ),
    );
    if (resultado != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cancelar
                ? 'Solicitud cancelada. Puede crear una nueva.'
                : 'Solicitud rechazada y archivada.',
          ),
          backgroundColor: _acento,
          action: cancelar
              ? SnackBarAction(
                  label: 'Crear nueva',
                  textColor: Colors.white,
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const CrearSolicitudAbastecimientoView(),
                    ),
                  ),
                )
              : null,
        ),
      );
    }
    return resultado != null;
  }

  Future<void> _mostrarDialogoRecepcion(PedidoAbastecimientoEntity item) async {
    bool abrirReporte = false;
    final cantidades = {
      for (final it in item.items)
        it.id: TextEditingController(text: '${it.cantidadDespachada}'),
    };
    final motivo = TextEditingController();
    final vm = context.read<AlmacenViewModel>();
    final form = GlobalKey<FormState>();
    bool devolver = false;
    bool guardando = false;
    String? error;
    final resultado = await _mostrarModal<bool>(
      (ctx) => StatefulBuilder(
        builder: (ctx, actualizar) {
          final totalDevuelto = devolver
              ? item.items.fold<int>(
                  0,
                  (total, it) =>
                      total +
                      max(
                        0,
                        it.cantidadDespachada -
                            (int.tryParse(cantidades[it.id]!.text) ??
                                it.cantidadDespachada),
                      ),
                )
              : 0;
          return PopScope(
            canPop: !guardando,
            child: AlertaAdaptable(
              backgroundColor: _blanco,
              surfaceTintColor: Colors.transparent,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 24,
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
              contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              actionsOverflowButtonSpacing: 12,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: Row(
                children: [
                  Icon(Icons.fact_check_outlined, color: _rojo),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Confirmar recepción física',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 520,
                child: SingleChildScrollView(
                  child: Form(
                    key: form,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.codigo,
                          style: TextStyle(
                            color: _rojo,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Cuente físicamente las unidades. Solo lo aceptado quedará disponible en Farmacia; las diferencias requieren un motivo.',
                          style: TextStyle(
                            fontSize: 13,
                            color: _textoSecundario,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('Aceptar conforme'),
                              showCheckmark: false,
                              avatar: const Icon(
                                Icons.check_circle_outline,
                                size: 18,
                              ),
                              selected: !devolver,
                              onSelected: guardando
                                  ? null
                                  : (_) => actualizar(() {
                                      devolver = false;
                                      error = null;
                                    }),
                            ),
                            ChoiceChip(
                              label: const Text('Devolver exceso'),
                              showCheckmark: false,
                              avatar: const Icon(
                                Icons.assignment_return_outlined,
                                size: 18,
                              ),
                              selected: devolver,
                              onSelected: guardando
                                  ? null
                                  : (_) => actualizar(() {
                                      devolver = true;
                                      error = null;
                                    }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        ...item.items.map((it) {
                          final aceptado = devolver
                              ? int.tryParse(cantidades[it.id]!.text)
                              : it.cantidadDespachada;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: _grisBorde.withValues(alpha: 0.4),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: _grisBorde),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  it.nombreMedicamento,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 16,
                                  runSpacing: 6,
                                  children: [
                                    Text(
                                      'Despachado: ${it.cantidadDespachada}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    Text(
                                      'Aceptado: ${aceptado ?? "—"}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    Text(
                                      'Devuelto: ${aceptado == null ? "—" : max(0, it.cantidadDespachada - aceptado)}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: devolver
                                            ? _rojo
                                            : _textoSecundario,
                                      ),
                                    ),
                                  ],
                                ),
                                if (devolver) ...[
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    style: const TextStyle(
                                      fontSize: 14,
                                      color: _texto,
                                    ),
                                    controller: cantidades[it.id],
                                    enabled: !guardando,
                                    keyboardType: TextInputType.number,
                                    decoration: InputDecoration(
                                      labelText: 'Unidades aceptadas',
                                      isDense: false,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: const BorderSide(
                                          color: _grisBorde,
                                        ),
                                      ),
                                    ),
                                    onChanged: (_) => actualizar(() {}),
                                    validator: (texto) {
                                      final valor = int.tryParse(texto ?? '');
                                      if (valor == null ||
                                          valor < 0 ||
                                          valor > it.cantidadDespachada) {
                                        return 'Ingrese de 0 a ${it.cantidadDespachada} unidades.';
                                      }
                                      return null;
                                    },
                                  ),
                                ],
                              ],
                            ),
                          );
                        }),
                        if (devolver) ...[
                          _aviso(
                            Icons.assignment_return_rounded,
                            '$totalDevuelto unidades a devolver',
                            'Entregue físicamente el exceso a Almacén. Se registrará el retorno al inventario al confirmar.',
                            _rojo,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            style: const TextStyle(fontSize: 14, color: _texto),
                            controller: motivo,
                            enabled: !guardando,
                            maxLines: 2,
                            decoration: InputDecoration(
                              labelText: 'Motivo de devolución',
                              hintText:
                                  'Exceso solicitado por error de guardia',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: _grisBorde),
                              ),
                            ),
                            validator: (texto) => (texto ?? '').trim().isEmpty
                                ? 'Indique el motivo de devolución.'
                                : null,
                          ),
                        ] else
                          _aviso(
                            Icons.verified_outlined,
                            'Recepción conforme',
                            'Se aceptarán todas las unidades despachadas y el pedido quedará completado.',
                            _rojo,
                          ),
                        if (error != null) ...[
                          const SizedBox(height: 12),
                          _aviso(
                            Icons.info_outline,
                            'Revise antes de continuar',
                            error!,
                            _rojo,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                if (item.despachoEnTransito)
                  OutlinedButton.icon(
                    onPressed: guardando
                        ? null
                        : () {
                            abrirReporte = true;
                            Navigator.of(ctx).pop(false);
                          },
                    icon: const Icon(Icons.report_problem_outlined),
                    label: const Text('Reportar diferencia'),
                  ),
                TextButton(
                  onPressed: guardando
                      ? null
                      : () => Navigator.of(ctx).pop(false),
                  child: const Text('Volver'),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _rojo),
                  icon: guardando
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          devolver
                              ? Icons.assignment_return_rounded
                              : Icons.check_circle_outline,
                          size: 18,
                        ),
                  label: Text(
                    devolver ? 'Confirmar devolución' : 'Aceptar conforme',
                  ),
                  onPressed: guardando
                      ? null
                      : () async {
                          if (!form.currentState!.validate()) {
                            return;
                          }
                          if (devolver && totalDevuelto == 0) {
                            actualizar(
                              () => error =
                                  'Reduzca la cantidad aceptada o seleccione Aceptar conforme.',
                            );
                            return;
                          }
                          actualizar(() {
                            guardando = true;
                            error = null;
                          });
                          final exito = devolver
                              ? await vm.confirmarRecepcionConAjuste(
                                  pedidoId: item.id,
                                  cantidadesAceptadas: {
                                    for (final it in item.items)
                                      it.id: int.parse(cantidades[it.id]!.text),
                                  },
                                  motivoObservacion: motivo.text.trim(),
                                )
                              : await vm.marcarConfirmacionFarmacia(item.id);
                          if (!ctx.mounted) return;
                          if (exito) {
                            Navigator.of(ctx).pop(true);
                          } else {
                            actualizar(() {
                              guardando = false;
                              error =
                                  vm.errorMessage ??
                                  'No se pudo confirmar la recepción.';
                            });
                          }
                        },
                ),
              ],
            ),
          );
        },
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    motivo.dispose();
    for (final controller in cantidades.values) {
      controller.dispose();
    }
    if (abrirReporte && mounted) {
      final registrado = await reportarDiferencia(context, item);
      if (registrado && mounted) await _actualizar();
      return;
    }
    if (resultado == true && mounted) {
      await _cargarStock();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            devolver
                ? 'Recepción completada con observación. Devolución registrada.'
                : 'Recepción conforme. Pedido completado.',
          ),
          backgroundColor: _acento,
        ),
      );
    }
  }

  /// Almacén elige la modalidad y confirma el despacho real de stock.
  Future<void> _mostrarDialogoDespacho(
    PedidoAbastecimientoEntity item,
    AlmacenLoaded loaded,
  ) async {
    int disponible(String medicamentoId) => loaded.inventario
        .where(
          (s) =>
              s.medicamento.id == medicamentoId &&
              s.areaCodigo == 'ALMACEN' &&
              s.lote.activo &&
              s.lote.diasParaVencer > 0,
        )
        .fold(0, (total, s) => total + s.cantidad);
    final cantidades = {
      for (final it in item.items)
        it.id: TextEditingController(
          text: '${min(it.cantidadSolicitada, disponible(it.medicamentoId))}',
        ),
    };
    final notas = TextEditingController();
    final form = GlobalKey<FormState>();
    final vm = context.read<AlmacenViewModel>();
    String modalidad = item.modalidadEntrega ?? 'RECOJO';
    bool guardando = false;
    bool hayFaltantes = item.items.any(
      (it) => disponible(it.medicamentoId) < it.cantidadSolicitada,
    );
    String? error;
    final resultado = await _mostrarModal<bool>(
      (ctx) => StatefulBuilder(
        builder: (ctx, actualizar) => PopScope(
          canPop: !guardando,
          child: AlertaAdaptable(
            backgroundColor: _blanco,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 24,
            ),
            titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
            contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            actionsOverflowButtonSpacing: 12,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Row(
              children: [
                Icon(Icons.local_shipping_outlined, color: _rojo),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Preparar despacho',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Form(
                  key: form,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.codigo,
                        style: TextStyle(
                          color: _rojo,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Indique las unidades alistadas y cómo llegarán a Farmacia.',
                        style: TextStyle(fontSize: 13, color: _textoSecundario),
                      ),
                      const SizedBox(height: 16),
                      if (hayFaltantes) ...[
                        _aviso(
                          Icons.inventory_2_outlined,
                          'Stock insuficiente para completar el pedido',
                          'Puede ajustar las unidades a despachar o rechazar la solicitud indicando un motivo.',
                          _azulMarino,
                        ),
                        const SizedBox(height: 16),
                      ],
                      ...item.items.map(
                        (it) => Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: _grisBorde.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: _grisBorde),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                it.nombreMedicamento,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Solicitado: ${it.cantidadSolicitada}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: _textoSecundario,
                                ),
                              ),
                              const SizedBox(height: 12),
                              CantidadProducto(
                                cantidad:
                                    int.tryParse(cantidades[it.id]!.text) ?? 0,
                                minimo: 0,
                                maximo: disponible(it.medicamentoId),
                                color: _acento,
                                habilitada: !guardando,
                                etiqueta: 'Cantidad a despachar',
                                onChanged: (n) => actualizar(
                                  () => cantidades[it.id]!.text = '$n',
                                ),
                              ),
                              const SizedBox(height: 10),
                              _existencias(
                                it.medicamentoId,
                                cantidad:
                                    int.tryParse(cantidades[it.id]!.text) ?? 0,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Modalidad de entrega',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('Farmacia recoge'),
                            showCheckmark: false,
                            avatar: const Icon(
                              Icons.directions_walk_rounded,
                              size: 18,
                            ),
                            selected: modalidad == 'RECOJO',
                            onSelected: guardando
                                ? null
                                : (_) => actualizar(() => modalidad = 'RECOJO'),
                          ),
                          ChoiceChip(
                            label: const Text('Almacén entrega'),
                            showCheckmark: false,
                            avatar: const Icon(
                              Icons.local_shipping_outlined,
                              size: 18,
                            ),
                            selected: modalidad == 'ENTREGA',
                            onSelected: guardando
                                ? null
                                : (_) =>
                                      actualizar(() => modalidad = 'ENTREGA'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        style: const TextStyle(fontSize: 14, color: _texto),
                        controller: notas,
                        enabled: !guardando,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: 'Observaciones de despacho (opcional)',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: _grisBorde),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _aviso(
                        Icons.inventory_2_outlined,
                        'Confirmación de Almacén',
                        'Al confirmar se transfiere el stock y el pedido queda listo. Farmacia confirmará la recepción física.',
                        _rojo,
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        _aviso(
                          Icons.info_outline,
                          'No se pudo despachar',
                          error!,
                          _rojo,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: guardando
                    ? null
                    : () => Navigator.of(ctx).pop(false),
                child: const Text('Volver'),
              ),
              if (hayFaltantes)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _azulMarino,
                      foregroundColor: _blanco,
                    ),
                    icon: const Icon(Icons.highlight_off_rounded, size: 18),
                    label: const Text('Rechazar'),
                    onPressed: guardando
                        ? null
                        : () async {
                            actualizar(() => guardando = true);
                            final rechazado = await _mostrarDialogoRechazo(
                              item,
                            );
                            if (!ctx.mounted) return;
                            if (rechazado) {
                              Navigator.of(ctx).pop(false);
                            } else {
                              actualizar(() => guardando = false);
                            }
                          },
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _rojo),
                  icon: guardando
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          modalidad == 'RECOJO'
                              ? Icons.inventory_2_outlined
                              : Icons.local_shipping_outlined,
                          size: 18,
                        ),
                  label: Text(
                    modalidad == 'RECOJO'
                        ? 'Marcar listo para recojo'
                        : 'Confirmar despacho',
                  ),
                  onPressed: guardando
                      ? null
                      : () async {
                          if (!form.currentState!.validate()) {
                            return;
                          }
                          final valores = {
                            for (final it in item.items)
                              it.id: int.parse(cantidades[it.id]!.text),
                          };
                          if (valores.values.every(
                            (cantidad) => cantidad == 0,
                          )) {
                            actualizar(
                              () => error =
                                  'No hay unidades a despachar. Si no puede atender el pedido, utilice Rechazar solicitud.',
                            );
                            return;
                          }
                          actualizar(() {
                            guardando = true;
                            error = null;
                          });
                          final exito = await vm.despacharPedidoAbastecimiento(
                            pedidoId: item.id,
                            cantidadesDespachadas: valores,
                            modalidadEntrega: modalidad,
                            notasDespacho: notas.text.trim(),
                          );
                          if (!ctx.mounted) return;
                          if (exito) {
                            Navigator.of(ctx).pop(true);
                          } else {
                            actualizar(() {
                              guardando = false;
                              error =
                                  vm.errorMessage ??
                                  'Actualice el stock e intente nuevamente.';
                              hayFaltantes =
                                  hayFaltantes ||
                                  error!.toLowerCase().contains('stock');
                            });
                          }
                        },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    notas.dispose();
    for (final controller in cantidades.values) {
      controller.dispose();
    }
    if (resultado == true && mounted) {
      await _cargarStock();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Pedido listo. Stock transferido y modalidad informada a Farmacia.',
          ),
          backgroundColor: _acento,
        ),
      );
    }
  }
}

/// Independent query state for each origin, retained on refresh and tab changes.
class _FiltrosAbastecimiento {
  bool soloPorCompletar = false;
  String estado,
      busqueda = '',
      turno = 'TODOS',
      laboratorio = 'TODOS',
      justificacion = 'TODAS',
      modalidad = 'TODAS';
  DateTime? inicio, fin;
  int pagina = 0;
  _FiltrosAbastecimiento({this.estado = 'TODOS'})
    : inicio = PeriodoPedidos.mesActual,
      fin = PeriodoPedidos.finMes(PeriodoPedidos.mesActual);
}
