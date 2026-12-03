import '../../../../core/services/periodo_consulta_pedidos.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:provider/provider.dart';
import '../../../../core/utils/periodo_pedidos.dart';
import '../../../../core/widgets/filtro_mes_pedidos.dart';
import '../../../../core/widgets/panel_filtros_pedidos.dart';
import '../../../../core/widgets/paginacion_pedidos.dart';
import '../../../../core/utils/fecha_peru.dart';
import '../../../../core/widgets/filtros_fecha_pedidos.dart';
import 'dart:async';
import '../../../../core/widgets/menu_modulos.dart';
import '../../../../core/widgets/selector_catalogo.dart';
import '../../../../core/theme/tema_pedidos.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/tema_area.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/mensajes_app.dart';
import '../../data/repositories/fichas_repository.dart';
import '../../domain/entities/ficha_catalogo_entities.dart';
import 'ficha_detalle_atencion_view.dart';
import 'registro_ficha_view.dart';

/// Vista de listado de fichas de pedido con filtros dinámicos, contadores operativos
/// por estado y acceso directo al detalle/atención transaccional (HU-006 / HU-007).
class FichasListadoView extends StatefulWidget {
  final String? areaInicial;
  final String? estadoInicial;
  final FichasRepository? repositorio;
  final bool soloLectura;
  final String? titulo;
  final Widget? cabecera;

  const FichasListadoView({
    super.key,
    this.areaInicial,
    this.estadoInicial,
    this.repositorio,
    this.soloLectura = false,
    this.titulo,
    this.cabecera,
  });

  @override
  State<FichasListadoView> createState() => _FichasListadoViewState();
}

class _FichasListadoViewState extends State<FichasListadoView> {
  late final FichasRepository _repository =
      widget.repositorio ?? FichasRepository();
  final TextEditingController _busquedaCtrl = TextEditingController();
  Timer? _esperaBusqueda;
  int _revisionConsulta = 0;

  ContextoRegistroFicha? _contexto;
  Map<String, int> _resumen = const {};
  int _total = 0, _desde = 0;
  static const int _tamanoPagina = 40;
  List<FichaRegistrada> _fichasFiltradas = const [];
  late FiltrosListadoFichas _filtros;
  final _periodoUsuario = PeriodoConsultaPedidos.instance;
  String? _usuarioPeriodo;
  bool _ignorarPeriodo = false;

  bool _cargando = true;
  String? _errorCarga;

  @override
  void initState() {
    super.initState();
    _filtros = FiltrosListadoFichas(
      area:
          (widget.areaInicial != null && widget.areaInicial!.trim().isNotEmpty)
          ? widget.areaInicial!.trim()
          : 'TODAS',
      fechaInicio: PeriodoPedidos.mesActual,
      fechaFin: PeriodoPedidos.finMes(PeriodoPedidos.mesActual),
      estado:
          (widget.estadoInicial != null &&
              widget.estadoInicial!.trim().isNotEmpty)
          ? widget.estadoInicial!.trim().toUpperCase()
          : 'TODOS',
    );
    _inicializarPeriodo();
  }

  @override
  void dispose() {
    _periodoUsuario.removeListener(_alCambiarPeriodo);
    _esperaBusqueda?.cancel();
    _busquedaCtrl.dispose();
    super.dispose();
  }

  Future<void> _inicializarPeriodo() async {
    try {
      _usuarioPeriodo = context.read<AuthViewModel>().currentUser?.uid;
    } catch (_) {
      _usuarioPeriodo = null;
    }
    await _periodoUsuario.prepararUsuario(_usuarioPeriodo);
    if (!mounted || _periodoUsuario.usuarioId != _usuarioPeriodo) return;
    _filtros = _conPeriodoUsuario(_filtros);
    _periodoUsuario.addListener(_alCambiarPeriodo);
    await _cargarListadoInicial();
  }

  FiltrosListadoFichas _conPeriodoUsuario(FiltrosListadoFichas filtros) =>
      filtros.copyWith(
        fechaInicio: _periodoUsuario.inicio,
        fechaFin: _periodoUsuario.fin,
        limpiarFechaInicio: _periodoUsuario.inicio == null,
        limpiarFechaFin: _periodoUsuario.fin == null,
      );

  void _alCambiarPeriodo() {
    if (!mounted ||
        _ignorarPeriodo ||
        _periodoUsuario.usuarioId != _usuarioPeriodo) {
      return;
    }
    _aplicarFiltros(_conPeriodoUsuario(_filtros));
  }

  void _avisarSincronizacion(bool guardado) {
    if (!guardado && mounted && _periodoUsuario.usuarioId == _usuarioPeriodo) {
      MensajesApp.mostrar(
        context,
        'Período aplicado. No se pudo sincronizar con tu cuenta.',
      );
    }
  }

  String get _rolUsuario => (_contexto?.rol ?? '').toUpperCase();

  bool get _puedeRegistrarNuevaFicha =>
      !widget.soloLectura &&
      (_rolUsuario == 'ENFERMERIA' ||
          _rolUsuario == 'FARMACIA' ||
          _rolUsuario == 'ADMINISTRADOR');

  Future<void> _cargarListadoInicial() async {
    final revision = ++_revisionConsulta;
    setState(() {
      _cargando = true;
      _errorCarga = null;
    });
    try {
      final ctx = await _repository.obtenerContexto();
      String areaAjustada = _filtros.area;
      if (areaAjustada != 'TODAS') {
        areaAjustada =
            ctx.areas
                .where(
                  (a) => a.codigo.toLowerCase() == areaAjustada.toLowerCase(),
                )
                .firstOrNull
                ?.codigo ??
            'TODAS';
      }
      if (ctx.rol.toUpperCase() == 'ENFERMERIA' &&
          ctx.areas.length == 1 &&
          areaAjustada == 'TODAS') {
        areaAjustada = ctx.areas.first.codigo;
      }
      final filtros = _filtros.copyWith(area: areaAjustada);
      final pagina = await _repository.consultarPaginaFichas(
        filtros: _paraConsulta(filtros),
        incluirArrastre: PeriodoPedidos.esMesCompleto(
          filtros.fechaInicio,
          filtros.fechaFin,
        ),
        limite: _tamanoPagina,
      );
      if (!mounted || revision != _revisionConsulta) return;
      setState(() {
        _contexto = ctx;
        _filtros = filtros;
        _aplicarPagina(pagina);
        _cargando = false;
      });
    } catch (e) {
      if (!mounted || revision != _revisionConsulta) return;
      setState(() {
        _errorCarga = FichasRepository.mensajeError(
          e,
          'No se pudo cargar el listado de fichas.',
        );
        _cargando = false;
      });
    }
  }

  FiltrosListadoFichas _paraConsulta(FiltrosListadoFichas filtros) {
    final rango = PeriodoPedidos.limites(filtros.fechaInicio, filtros.fechaFin);
    return filtros.copyWith(fechaInicio: rango.inicio, fechaFin: rango.fin);
  }

  Future<void> _aplicarPeriodo(DateTime? inicio, DateTime? fin) async {
    if (_periodoUsuario.usuarioId != _usuarioPeriodo) return;
    _avisarSincronizacion(await _periodoUsuario.cambiar(inicio, fin));
  }

  void _aplicarPagina(PaginaFichas pagina) {
    _fichasFiltradas = pagina.fichas;
    _resumen = pagina.resumen;
    _total = pagina.total;
    _desde = pagina.desde;
  }

  Future<void> _aplicarFiltros(
    FiltrosListadoFichas filtros, {
    int desde = 0,
  }) async {
    _esperaBusqueda?.cancel();
    final revision = ++_revisionConsulta;
    setState(() {
      _filtros = filtros;
      _cargando = true;
      _errorCarga = null;
    });
    try {
      final pagina = await _repository.consultarPaginaFichas(
        filtros: _paraConsulta(filtros),
        incluirArrastre: PeriodoPedidos.esMesCompleto(
          filtros.fechaInicio,
          filtros.fechaFin,
        ),
        desde: desde,
        limite: _tamanoPagina,
      );
      if (!mounted || revision != _revisionConsulta) return;
      // Si otra operación redujo la última página, volver a una página válida.
      if (pagina.fichas.isEmpty && desde > 0 && pagina.total > 0) {
        await _aplicarFiltros(
          filtros,
          desde: ((pagina.total - 1) ~/ _tamanoPagina) * _tamanoPagina,
        );
        return;
      }
      if (pagina.fichas.isEmpty && desde > 0 && pagina.total == 0) {
        await _aplicarFiltros(filtros);
        return;
      }
      setState(() {
        _aplicarPagina(pagina);
        _cargando = false;
      });
    } catch (e) {
      if (!mounted || revision != _revisionConsulta) return;
      setState(() {
        _errorCarga = FichasRepository.mensajeError(e);
        _cargando = false;
        _fichasFiltradas = const [];
      });
    }
  }

  void _programarBusqueda(String texto) {
    _esperaBusqueda?.cancel();
    // Una respuesta anterior no debe reemplazar lo que se está escribiendo.
    _revisionConsulta++;
    setState(() {
      _filtros = _filtros.copyWith(busqueda: texto);
      _cargando = true;
      _errorCarga = null;
    });
    _esperaBusqueda = Timer(
      const Duration(milliseconds: 350),
      () => _aplicarFiltros(_filtros),
    );
  }

  Future<void> _limpiarFiltros() async {
    if (_periodoUsuario.usuarioId != _usuarioPeriodo) return;
    _busquedaCtrl.clear();
    final areaInicial =
        (_rolUsuario == 'ENFERMERIA' && (_contexto?.areas.length ?? 0) == 1)
        ? _contexto!.areas.first.codigo
        : 'TODAS';
    _ignorarPeriodo = true;
    final guardar = _periodoUsuario.cambiar(
      PeriodoPedidos.mesActual,
      PeriodoPedidos.finMes(PeriodoPedidos.mesActual),
    );
    _ignorarPeriodo = false;
    final consultar = _aplicarFiltros(
      _conPeriodoUsuario(FiltrosListadoFichas(area: areaInicial)),
    );
    _avisarSincronizacion(await guardar);
    await consultar;
  }

  Future<void> _actualizarListado() =>
      _contexto == null ? _cargarListadoInicial() : _aplicarFiltros(_filtros);

  Future<void> _abrirDetalleFicha(FichaRegistrada ficha) async {
    final huboCambios = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FichaDetalleAtencionView(
          fichaId: ficha.id,
          fichaInicial: ficha,
          repositorio: _repository,
          soloLectura: widget.soloLectura,
        ),
      ),
    );
    if (huboCambios == true && mounted) {
      await _aplicarFiltros(_filtros);
    }
  }

  Future<void> _abrirRegistroNuevaFicha() async {
    final areaSugerida = _filtros.area != 'TODAS'
        ? _filtros.area
        : widget.areaInicial;
    final pedidoEnviado = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            RegistroFichaView(areaInicial: areaSugerida, volverAlListado: true),
      ),
    );
    if (mounted) {
      if (pedidoEnviado == true) _busquedaCtrl.clear();
      await _aplicarFiltros(
        pedidoEnviado == true
            ? _conPeriodoUsuario(const FiltrosListadoFichas())
            : _filtros,
      );
    }
  }

  int _contarPorEstado(String estado) => _resumen[estado] ?? 0;

  String _formatearFechaHora(DateTime fecha) {
    final f = FechaPeru.calendario(fecha);
    final d = f.day.toString().padLeft(2, '0');
    final m = f.month.toString().padLeft(2, '0');
    final hh = f.hour.toString().padLeft(2, '0');
    final mm = f.minute.toString().padLeft(2, '0');
    return '$d/$m/${f.year} $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: TemaPedidos.aplicar(context, TemaPedidos.rolActual(context)),
      child: Scaffold(
        backgroundColor: const Color(0xFFF6F7FB),
        appBar: AppBar(
          toolbarHeight: DisenoAdaptable.altoCabecera(
            context,
            base: kToolbarHeight,
          ),
          backgroundColor: TemaPedidos.colorRol(TemaPedidos.rolActual(context)),
          foregroundColor: Colors.white,
          title: Text(
            widget.titulo ??
                (TemaPedidos.rolActual(context) == 'JEFATURA_FARMACIA'
                    ? 'Supervisar pedidos'
                    : TemaPedidos.rolActual(context) == 'ENFERMERIA'
                    ? 'Pedidos de mis áreas'
                    : 'Atender pedidos de áreas'),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            FiltroMesPedidos(
              inicio: _filtros.fechaInicio,
              fin: _filtros.fechaFin,
              color: TemaPedidos.colorRol(TemaPedidos.rolActual(context)),
              habilitado: _contexto != null && !_cargando,
              cargarMeses: () =>
                  _repository.mesesDisponibles(area: _filtros.area),
              onCambio: _aplicarPeriodo,
            ),
            IconButton(
              tooltip: 'Actualizar listado',
              onPressed: _cargando ? null : _actualizarListado,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        floatingActionButton: _puedeRegistrarNuevaFicha
            ? FloatingActionButton.extended(
                onPressed: _cargando ? null : _abrirRegistroNuevaFicha,
                backgroundColor: TemaPedidos.colorRol(
                  TemaPedidos.rolActual(context),
                ),
                foregroundColor: Colors.white,
                icon: const Icon(Icons.post_add_rounded),
                label: const Text('Registrar pedido'),
              )
            : null,
        body: Padding(
          padding: EdgeInsets.only(bottom: _puedeRegistrarNuevaFicha ? 80 : 0),
          child: RefreshIndicator(
            onRefresh: _actualizarListado,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: ContenidoAdaptable(
                anchoMaximo: 1120,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.cabecera != null) ...[
                      widget.cabecera!,
                      const SizedBox(height: 16),
                    ],
                    PanelFiltrosPedidos(
                      children: [
                        const FranjaPedidos(
                          titulo: 'Estado de pedidos',
                          icono: Icons.inbox_outlined,
                        ),
                        const SizedBox(height: 12),
                        if (_errorCarga == null) _buildResumenEstados(),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _buildPanelFiltros(),
                    const SizedBox(height: 14),
                    if (_errorCarga != null) ...[
                      MensajesApp.nota(_errorCarga!, tipo: TipoMensaje.error),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _cargando ? null : _actualizarListado,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Reintentar consulta'),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_cargando)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_errorCarga != null)
                      const SizedBox.shrink()
                    else if (_fichasFiltradas.isEmpty)
                      _buildEstadoVacio()
                    else ...[
                      _buildListaTarjetasFichas(),
                      const SizedBox(height: 16),
                      _buildPaginacion(),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPaginacion() => Column(
    children: [
      Text(
        'Mostrando ${_desde + 1}–${_desde + _fichasFiltradas.length} de $_total pedidos',
        style: const TextStyle(fontSize: 13),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 10),
      PaginacionPedidos(
        paginaActual: _desde ~/ _tamanoPagina + 1,
        totalPaginas: (_total / _tamanoPagina).ceil(),
        color: TemaPedidos.colorRol(TemaPedidos.rolActual(context)),
        onAnterior: _cargando || _desde == 0
            ? null
            : () => _aplicarFiltros(
                _filtros,
                desde: (_desde - _tamanoPagina).clamp(0, _desde),
              ),
        onSiguiente: _cargando || _desde + _fichasFiltradas.length >= _total
            ? null
            : () => _aplicarFiltros(_filtros, desde: _desde + _tamanoPagina),
      ),
    ],
  );

  Widget _buildResumenEstados() {
    final tarjetas = [
      (
        'TODOS',
        'Total en área',
        (_resumen['TODOS'] ?? 0),
        TemaPedidos.colorRol(TemaPedidos.rolActual(context)),
        TemaPedidos.colorRol(
          TemaPedidos.rolActual(context),
        ).withValues(alpha: .10),
        Icons.folder_copy_outlined,
      ),
      (
        'SOLICITADO',
        'Pendientes',
        _contarPorEstado('SOLICITADO'),
        TemaPedidos.colorRol(TemaPedidos.rolActual(context)),
        TemaPedidos.colorRol(
          TemaPedidos.rolActual(context),
        ).withValues(alpha: .10),
        Icons.mark_email_unread_outlined,
      ),
      (
        'EN_PREPARACION',
        'En preparación',
        _contarPorEstado('EN_PREPARACION'),
        TemaPedidos.colorRol(TemaPedidos.rolActual(context)),
        TemaPedidos.colorRol(
          TemaPedidos.rolActual(context),
        ).withValues(alpha: .10),
        Icons.inventory_2_outlined,
      ),
      (
        'LISTO_PARA_RECOJO',
        'Listas recojo',
        _contarPorEstado('LISTO_PARA_RECOJO'),
        TemaPedidos.colorRol(TemaPedidos.rolActual(context)),
        TemaPedidos.colorRol(
          TemaPedidos.rolActual(context),
        ).withValues(alpha: .10),
        Icons.fact_check_outlined,
      ),
      (
        'ENTREGADO',
        'Entregadas',
        _contarPorEstado('ENTREGADO'),
        TemaPedidos.colorRol(TemaPedidos.rolActual(context)),
        TemaPedidos.colorRol(
          TemaPedidos.rolActual(context),
        ).withValues(alpha: .10),
        Icons.verified_outlined,
      ),
      (
        'CANCELADO',
        'Anuladas',
        _contarPorEstado('CANCELADO'),
        const Color(0xFFB71C1C),
        const Color(0xFFFFEBEE),
        Icons.cancel_outlined,
      ),
    ];

    return CuadriculaPanel(
      esResumen: true,
      children: tarjetas.map((t) {
        final seleccionado = _filtros.estado == t.$1;
        return Semantics(
          selected: seleccionado,
          button: true,
          child: Material(
            color: seleccionado ? t.$5 : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: seleccionado
                    ? t.$4.withValues(alpha: .35)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _aplicarFiltros(_filtros.copyWith(estado: t.$1)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 82),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: t.$4.withValues(alpha: .08),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(t.$6, color: t.$4, size: 21),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${t.$3}',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: t.$4,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              t.$2,
                              softWrap: true,
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.3,
                                color: Color(0xFF475569),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildPanelFiltros() {
    final areas = {
      for (final area in _contexto?.areas ?? const <AreaFicha>[])
        if (area.codigo != 'TODAS') area.codigo: area,
    }.values.toList();
    // El filtro inicial puede llegar desde un aviso antes de cargar el catálogo.
    // Conservarlo para la consulta, pero mostrar solo valores existentes en el menú.
    final areaVisible = areas.any((a) => a.codigo == _filtros.area)
        ? _filtros.area
        : 'TODAS';

    return PanelFiltrosPedidos(
      children: [
        const FranjaPedidos(
          titulo: 'Buscar pedidos',
          icono: Icons.filter_alt_outlined,
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _busquedaCtrl,
          enabled: _contexto != null,
          onChanged: _programarBusqueda,
          textInputAction: TextInputAction.search,
          onSubmitted: (val) =>
              _aplicarFiltros(_filtros.copyWith(busqueda: val)),
          decoration: InputDecoration(
            labelText: 'Buscar pedido',
            hintText: 'N.º de ficha, paciente o profesional',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _busquedaCtrl.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Limpiar búsqueda',
                    onPressed: () {
                      _busquedaCtrl.clear();
                      _aplicarFiltros(_filtros.copyWith(busqueda: ''));
                    },
                    icon: const Icon(Icons.clear_rounded),
                  ),
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, limites) {
            final columnas = DisenoAdaptable.columnasFormulario(
              context,
              limites.maxWidth,
              anchoMinimo: 220,
            );
            final ancho = columnas == 1
                ? limites.maxWidth
                : (limites.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: ancho,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: SelectorCatalogo(
                      compacto: true,
                      key: ValueKey('filtro-area-$areaVisible'),
                      value: areaVisible,
                      decoration: const InputDecoration(
                        labelText: 'Área clínica',
                        prefixIcon: Icon(Icons.apartment_rounded),
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'TODAS',
                          child: Text('Todas las áreas autorizadas'),
                        ),
                        ...areas.map(
                          (a) => DropdownMenuItem(
                            value: a.codigo,
                            child: Text(
                              a.nombre,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: _contexto == null
                          ? null
                          : (val) {
                              if (val != null) {
                                _aplicarFiltros(_filtros.copyWith(area: val));
                              }
                            },
                    ),
                  ),
                ),
                SizedBox(
                  width: ancho,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: SelectorCatalogo(
                      compacto: true,
                      value: _filtros.estado,
                      key: ValueKey('filtro-estado-${_filtros.estado}'),
                      decoration: const InputDecoration(
                        labelText: 'Estado',
                        prefixIcon: Icon(Icons.filter_alt_outlined),
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'TODOS',
                          child: Text('Todos los estados'),
                        ),
                        DropdownMenuItem(
                          value: 'SOLICITADO',
                          child: Text('Solicitado'),
                        ),
                        DropdownMenuItem(
                          value: 'EN_ATENCION',
                          child: Text(
                            'En atención (solicitados y en preparación)',
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'EN_PREPARACION',
                          child: Text('En preparación'),
                        ),
                        DropdownMenuItem(
                          value: 'LISTO_PARA_RECOJO',
                          child: Text('Listo para recojo'),
                        ),
                        DropdownMenuItem(
                          value: 'ENTREGADO',
                          child: Text('Entregado'),
                        ),
                        DropdownMenuItem(
                          value: 'CANCELADO',
                          child: Text('Anulado'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          _aplicarFiltros(_filtros.copyWith(estado: val));
                        }
                      },
                    ),
                  ),
                ),
                SizedBox(
                  width: ancho,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: SelectorCatalogo(
                      compacto: true,
                      value: _filtros.tipoFicha,
                      key: ValueKey('filtro-tipo-${_filtros.tipoFicha}'),
                      decoration: const InputDecoration(
                        labelText: 'Formato de ficha',
                        prefixIcon: Icon(Icons.assignment_outlined),
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'TODOS',
                          child: Text('General y Neonatología'),
                        ),
                        DropdownMenuItem(
                          value: 'GENERAL',
                          child: Text('Ficha General'),
                        ),
                        DropdownMenuItem(
                          value: 'NEONATOLOGIA',
                          child: Text('Ficha Neonatología'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          _aplicarFiltros(_filtros.copyWith(tipoFicha: val));
                        }
                      },
                    ),
                  ),
                ),
                SizedBox(
                  width: ancho,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: SelectorCatalogo(
                      compacto: true,
                      value: _filtros.prioridad,
                      decoration: const InputDecoration(
                        labelText: 'Prioridad',
                        prefixIcon: Icon(Icons.flag_outlined),
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'TODAS', child: Text('Todas')),
                        DropdownMenuItem(
                          value: 'URGENTE',
                          child: Text('Urgente'),
                        ),
                        DropdownMenuItem(
                          value: 'NORMAL',
                          child: Text('Normal'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          _aplicarFiltros(_filtros.copyWith(prioridad: val));
                        }
                      },
                    ),
                  ),
                ),
                SizedBox(
                  width: ancho,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: SelectorCatalogo(
                      compacto: true,
                      value: _filtros.turno,
                      decoration: const InputDecoration(
                        labelText: 'Turno',
                        prefixIcon: Icon(Icons.schedule_rounded),
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'TODOS', child: Text('Todos')),
                        DropdownMenuItem(value: 'DIA', child: Text('Día')),
                        DropdownMenuItem(value: 'TARDE', child: Text('Tarde')),
                        DropdownMenuItem(value: 'NOCHE', child: Text('Noche')),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          _aplicarFiltros(_filtros.copyWith(turno: val));
                        }
                      },
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        FiltrosFechaPedidos(
          inicio: _filtros.fechaInicio,
          fin: _filtros.fechaFin,
          color: TemaPedidos.colorRol(TemaPedidos.rolActual(context)),
          habilitado: _contexto != null,
          onInicio: (fecha) => _aplicarPeriodo(fecha, _filtros.fechaFin),
          onFin: (fecha) => _aplicarPeriodo(_filtros.fechaInicio, fecha),
          onLimpiar: _limpiarFiltros,
        ),
      ],
    );
  }

  Widget _buildEstadoVacio() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          const Icon(Icons.inbox_outlined, size: 46, color: Color(0xFF94A3B8)),
          const SizedBox(height: 10),
          const Text(
            'No se encontraron fichas con los filtros seleccionados.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            widget.soloLectura
                ? 'Puedes limpiar los filtros para consultar otras fichas de tu historial.'
                : 'Puedes limpiar los filtros o usar Registrar pedido para crear una nueva ficha clínica.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              if (_filtros.tieneFiltrosActivos)
                OutlinedButton.icon(
                  onPressed: _limpiarFiltros,
                  icon: const Icon(Icons.filter_alt_off_rounded),
                  label: const Text('Mostrar todas'),
                ),
              if (_puedeRegistrarNuevaFicha)
                FilledButton.icon(
                  onPressed: _abrirRegistroNuevaFicha,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Registrar nueva ficha'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildListaTarjetasFichas() {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _fichasFiltradas.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final f = _fichasFiltradas[index];
        final tema = TemaArea.desde(f.areaTemaColor);
        return _TarjetaFichaItem(
          ficha: f,
          tema: tema,
          rolUsuario: _rolUsuario,
          soloLectura: widget.soloLectura,
          fechaTexto: _formatearFechaHora(f.fechaCreacion),
          onAbrirDetalle: () => _abrirDetalleFicha(f),
        );
      },
    );
  }
}

class _TarjetaFichaItem extends StatelessWidget {
  final FichaRegistrada ficha;
  final TemaArea tema;
  final String rolUsuario;
  final bool soloLectura;
  final String fechaTexto;
  final VoidCallback onAbrirDetalle;

  const _TarjetaFichaItem({
    required this.ficha,
    required this.tema,
    required this.rolUsuario,
    this.soloLectura = false,
    required this.fechaTexto,
    required this.onAbrirDetalle,
  });

  Widget _datoPedido(IconData icono, String texto) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icono, size: 18, color: const Color(0xFF64748B)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            texto,
            style: const TextStyle(
              fontSize: 14,
              height: 1.4,
              color: Color(0xFF475569),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final (colorEstado, fondoEstado) = switch (ficha.estado) {
      'SOLICITADO' => (
        Theme.of(context).colorScheme.primary,
        Theme.of(context).colorScheme.primary.withValues(alpha: .10),
      ),
      'EN_PREPARACION' => (const Color(0xFFE65100), const Color(0xFFFFF3E0)),
      'LISTO_PARA_RECOJO' => (const Color(0xFF4A148C), const Color(0xFFF3E5F5)),
      'ENTREGADO' => (const Color(0xFF1B5E20), const Color(0xFFE8F5E9)),
      'CANCELADO' => (const Color(0xFFB71C1C), const Color(0xFFFFEBEE)),
      _ => (const Color(0xFF334155), const Color(0xFFF1F5F9)),
    };

    final etiquetaAccion = soloLectura
        ? 'Ver detalle e historial'
        : switch ((rolUsuario, ficha.estado)) {
            ('FARMACIA' || 'ADMINISTRADOR', 'SOLICITADO') => 'Revisar pedido',
            ('FARMACIA' || 'ADMINISTRADOR', 'EN_PREPARACION') =>
              'Continuar despacho',
            ('ENFERMERIA', 'LISTO_PARA_RECOJO') => 'Confirmar recepción',
            _ => 'Ver detalle e historial',
          };

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onAbrirDetalle,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: ficha.esUrgente
                ? const Color(0xFFC62828)
                : const Color(0xFFE2E8F0),
            width: ficha.esUrgente ? 1.5 : 1,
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
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tema.principal,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        ficha.numeroFicha,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tema.suave,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        ficha.areaNombre,
                        style: TextStyle(
                          color: tema.principal,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (ficha.esUrgente)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFC62828),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'URGENTE',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          size: 16,
                          color: Color(0xFF64748B),
                        ),
                        Text(
                          fechaTexto,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: fondoEstado,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    ficha.etiquetaEstado.toUpperCase(),
                    style: TextStyle(
                      color: colorEstado,
                      fontWeight: FontWeight.w800,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              ficha.esNeonatologia
                  ? 'RN: ${ficha.recienNacidoApellidos ?? "-"} (Madre: ${ficha.madreNombre ?? "-"} · Hab: ${ficha.habitacion ?? "-"})'
                  : 'Paciente: ${ficha.pacienteNombre} (${ficha.procedencia ?? "-"})',
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 4),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Chip(
                avatar: Icon(
                  ficha.origenRegistro == 'FARMACIA'
                      ? Icons.local_pharmacy_outlined
                      : Icons.assignment_outlined,
                  size: 18,
                  color: tema.principal,
                ),
                backgroundColor: tema.suave,
                label: Text(
                  ficha.etiquetaOrigenRegistro,
                  style: TextStyle(color: tema.principal),
                ),
              ),
            ),
            _datoPedido(
              Icons.person_outline_rounded,
              '${ficha.etiquetaRegistrador}: ${ficha.solicitadoPorNombre ?? "Usuario no disponible"}',
            ),
            if ((ficha.preparadoPorNombre ?? '').isNotEmpty)
              _datoPedido(
                Icons.inventory_2_outlined,
                'Preparado por: ${ficha.preparadoPorNombre}',
              ),
            _datoPedido(
              Icons.medical_services_outlined,
              'Médico: ${ficha.doctorNombre ?? "-"}',
            ),
            _datoPedido(
              Icons.badge_outlined,
              'Receptor: ${ficha.recibidoPor ?? "-"}',
            ),
            _datoPedido(
              Icons.account_balance_wallet_outlined,
              'Financiamiento: ${ficha.financiamientoNombreAplicado ?? ficha.tipoAtencion}',
            ),
            if (ficha.kitNombre != null && ficha.kitNombre!.isNotEmpty)
              _datoPedido(
                Icons.inventory_2_outlined,
                'Kit: ${ficha.kitNombre}',
              ),
            if (ficha.estado == 'CANCELADO' &&
                (ficha.motivoAnulacion ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Motivo de anulación: ${ficha.motivoAnulacion}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFB71C1C),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _ChipResumen(
                      icono: Icons.medication_outlined,
                      texto: '${ficha.medicamentos.length} med.',
                    ),
                    _ChipResumen(
                      icono: Icons.medical_services_outlined,
                      texto: '${ficha.dispositivosMedicos.length} disp.',
                    ),
                    _ChipResumen(
                      icono: Icons.inventory_rounded,
                      texto:
                          'Despachado: ${ficha.totalUnidadesEntregadas}/${ficha.totalUnidadesSolicitadas} und.',
                    ),
                    if (ficha.montoTotalSolicitado > 0)
                      _ChipResumen(
                        icono: Icons.payments_outlined,
                        texto:
                            'S/ ${(ficha.estado == 'SOLICITADO' ? ficha.montoTotalSolicitado : ficha.montoTotalEntregado).toStringAsFixed(2)}',
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: FilledButton.icon(
                    onPressed: onAbrirDetalle,
                    icon: const Icon(Icons.fact_check_outlined, size: 20),
                    label: Text(etiquetaAccion),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ChipResumen extends StatelessWidget {
  final IconData icono;
  final String texto;

  const _ChipResumen({required this.icono, required this.texto});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: 14, color: const Color(0xFF475569)),
          const SizedBox(width: 4),
          Text(
            texto,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF334155),
            ),
          ),
        ],
      ),
    );
  }
}
