import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/services/periodo_consulta_pedidos.dart';
import '../../../../core/utils/periodo_pedidos.dart';
import '../../../../core/widgets/filtro_mes_pedidos.dart';
import '../../../../core/widgets/mensajes_app.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/tema_pedidos.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/filtros_fecha_pedidos.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../../../core/widgets/paginacion_pedidos.dart';
import '../../../../core/widgets/selector_catalogo.dart';
import '../../../fichas/data/repositories/fichas_repository.dart';
import '../../data/repositories/kardex_repository.dart';
import '../widgets/kardex_presentacion.dart';

class MovimientosKardexView extends StatefulWidget {
  final Map<String, dynamic> producto;
  final List<Map<String, dynamic>> lotes;
  final String? loteInicial;
  final String rolVisual;
  final List<DateTime> meses;
  const MovimientosKardexView({
    super.key,
    required this.producto,
    required this.lotes,
    this.loteInicial,
    required this.rolVisual,
    required this.meses,
  });
  @override
  State<MovimientosKardexView> createState() => _MovimientosKardexState();
}

class _MovimientosKardexState extends State<MovimientosKardexView> {
  final _repo = const KardexRepository();
  final _buscar = TextEditingController();
  Timer? _espera;
  String? _lote, _tipo, _error;
  DateTime? _inicio, _fin;
  List<Map<String, dynamic>> _movimientos = [];
  int _desde = 0, _total = 0, _revision = 0;
  bool _cargando = true;
  final _periodo = PeriodoConsultaPedidos.instance;
  String? _usuario;
  bool _periodoListo = false, _ignorarPeriodo = false;
  Color get _color => TemaPedidos.colorRol(widget.rolVisual);
  List<String> _tipos = [];
  @override
  void initState() {
    super.initState();
    _lote = widget.loteInicial;
    _inicializarPeriodo();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _periodo.removeListener(_cambioPeriodo);
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _inicializarPeriodo() async {
    _usuario = context.read<AuthViewModel>().currentUser?.uid;
    await _periodo.prepararUsuario(_usuario);
    if (!mounted || _periodo.usuarioId != _usuario) return;
    _inicio = _periodo.inicio;
    _fin = _periodo.fin;
    _periodoListo = true;
    _periodo.addListener(_cambioPeriodo);
    await _cargar();
  }

  void _cambioPeriodo() {
    if (!mounted || _ignorarPeriodo || _periodo.usuarioId != _usuario) return;
    setState(() {
      _inicio = _periodo.inicio;
      _fin = _periodo.fin;
    });
    _cargar(reiniciar: true);
  }

  Future<void> _aplicarPeriodo(DateTime? inicio, DateTime? fin) async {
    if (!_periodoListo || _periodo.usuarioId != _usuario) return;
    _ignorarPeriodo = true;
    final guardado = _periodo.cambiar(inicio, fin);
    _ignorarPeriodo = false;
    setState(() {
      _inicio = _periodo.inicio;
      _fin = _periodo.fin;
    });
    final consultar = _cargar(reiniciar: true);
    if (!await guardado && mounted) {
      MensajesApp.mostrar(
        context,
        'Período aplicado. No se pudo sincronizar con tu cuenta.',
      );
    }
    await consultar;
  }

  Future<void> _cargar({bool reiniciar = false}) async {
    _espera?.cancel();
    final rev = ++_revision;
    if (reiniciar) _desde = 0;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final rango = PeriodoPedidos.limites(_inicio, _fin);
      final datos = await _repo.movimientos(
        widget.producto['id'] as String,
        lote: _lote,
        inicio: rango.inicio,
        fin: rango.fin,
        tipo: _tipo,
        busqueda: _buscar.text.trim(),
        desde: _desde,
      );
      if (!mounted || rev != _revision) return;
      final disponibles = (datos['tipos'] as List? ?? [])
          .map((t) => '$t')
          .toList();
      if (_tipo != null && !disponibles.contains(_tipo)) {
        setState(() => _tipo = null);
        await _cargar(reiniciar: true);
        return;
      }
      if ((datos['movimientos'] as List).isEmpty && _desde > 0) {
        _desde = 0;
        await _cargar();
        return;
      }
      setState(() {
        _tipos = (datos['tipos'] as List? ?? []).map((t) => '$t').toList();
        _movimientos = (datos['movimientos'] as List)
            .map((m) => Map<String, dynamic>.from(m as Map))
            .toList();
        _total = enteroKardex(datos['total']);
        _cargando = false;
      });
    } catch (e) {
      if (mounted && rev == _revision) {
        setState(() {
          _error = FichasRepository.mensajeError(e);
          _cargando = false;
        });
      }
    }
  }

  void _buscarCambio(String texto) {
    _espera?.cancel();
    _revision++;
    _espera = Timer(
      const Duration(milliseconds: 350),
      () => _cargar(reiniciar: true),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: TemaPedidos.aplicar(context, widget.rolVisual),
    child: Builder(
      builder: (context) => Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Movimientos del producto'),
          actions: [
            FiltroMesPedidos(
              inicio: _inicio,
              fin: _fin,
              color: _color,
              habilitado: _periodoListo && !_cargando,
              cargarMeses: () async => widget.meses,
              onCambio: _aplicarPeriodo,
            ),
            IconButton(
              tooltip: 'Actualizar movimientos',
              onPressed: _cargando || !_periodoListo ? null : () => _cargar(),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: ContenidoAdaptable(
            padding: EdgeInsets.zero,
            child: RefreshIndicator(
              onRefresh: _cargar,
              color: _color,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  CabeceraProductoKardex(
                    producto: widget.producto,
                    color: _color,
                  ),
                  const SizedBox(height: 14),
                  SeccionMenu(
                    titulo: 'Buscar movimientos',
                    icono: Icons.manage_search_rounded,
                    color: _color,
                    children: [
                      TextField(
                        controller: _buscar,
                        onChanged: _buscarCambio,
                        decoration: const InputDecoration(
                          labelText: 'Código, lote, documento o responsable',
                          prefixIcon: Icon(Icons.search_rounded),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SelectorCatalogo(
                        value: _lote,
                        compacto: true,
                        decoration: const InputDecoration(
                          labelText: 'Lote',
                          prefixIcon: Icon(Icons.inventory_2_outlined),
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('Todos los lotes'),
                          ),
                          for (final l in widget.lotes)
                            DropdownMenuItem(
                              value: l['id'] as String,
                              child: Text('${l['numero_lote']}'),
                            ),
                        ],
                        onChanged: (v) {
                          setState(() => _lote = v);
                          _cargar(reiniciar: true);
                        },
                      ),
                      const SizedBox(height: 10),
                      SelectorCatalogo(
                        value: _tipo,
                        compacto: true,
                        decoration: const InputDecoration(
                          labelText: 'Movimiento',
                          prefixIcon: Icon(Icons.swap_vert_rounded),
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('Todos los movimientos'),
                          ),
                          for (final t in {
                            ..._tipos,
                            if (_tipo != null) _tipo!,
                          })
                            DropdownMenuItem(
                              value: t,
                              child: Text(_tituloEvento(t)),
                            ),
                        ],
                        onChanged: (v) {
                          setState(() => _tipo = v);
                          _cargar(reiniciar: true);
                        },
                      ),
                      const SizedBox(height: 10),
                      FiltrosFechaPedidos(
                        inicio: _inicio,
                        fin: _fin,
                        color: _color,
                        habilitado: _periodoListo,
                        onInicio: (v) => _aplicarPeriodo(v, _fin),
                        onFin: (v) => _aplicarPeriodo(_inicio, v),
                        onLimpiar: () {
                          setState(() {
                            _buscar.clear();
                            _lote = widget.loteInicial;
                            _tipo = null;
                          });
                          _aplicarPeriodo(
                            PeriodoPedidos.mesActual,
                            PeriodoPedidos.finMes(PeriodoPedidos.mesActual),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SeccionMenu(
                    titulo: 'Cronología del producto',
                    icono: Icons.timeline_rounded,
                    color: _color,
                    children: [
                      Text(
                        'Período seleccionado · más recientes primero',
                        style: const TextStyle(fontSize: 12),
                      ),
                      if (_cargando)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_error != null) ...[
                        Text(_error!),
                        FilledButton(
                          onPressed: () => _cargar(),
                          child: const Text('Reintentar'),
                        ),
                      ] else ...[
                        const SizedBox(height: 12),
                        if (_movimientos.isEmpty)
                          const Text('No hay movimientos para esta consulta.'),
                        for (final m in _movimientos) _evento(m),
                        PaginacionPedidos(
                          paginaActual: _desde ~/ 30 + 1,
                          totalPaginas: (_total / 30).ceil().clamp(1, 1 << 30),
                          color: _color,
                          onAnterior: _desde == 0
                              ? null
                              : () {
                                  _desde -= 30;
                                  _cargar();
                                },
                          onSiguiente: _desde + 30 >= _total
                              ? null
                              : () {
                                  _desde += 30;
                                  _cargar();
                                },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  String _tituloEvento(String evento) {
    final conocido = {
      'INGRESO_ALMACEN': 'Ingreso a Almacén',
      'REGISTRO_MEDICAMENTO_LOTE': 'Ingreso de medicamento y lote',
      'INGRESO_LOTE_EXISTENTE': 'Ingreso de lote',
      'REINGRESO_ANULACION_FICHA': 'Reintegro por anulación',
      'SALIDA_FARMACIA_PREPARACION': 'Salida de Farmacia a área',
      'CONSUMO_FICHA_AREA': 'Consumo del área',
      'SALIDA_A_TRANSITO': 'Despacho a Farmacia',
      'TRANSFERENCIA_FARMACIA': 'Recepción / traslado a Farmacia',
      'CONFIRMAR_RECEPCION_FARMACIA': 'Recepción en Farmacia',
      'DESPACHO_PEDIDO': 'Despacho a Farmacia',
      'RECEPCION_PEDIDO': 'Recepción en Farmacia',
      'CORRECCION_DATOS_LOTE': 'Corrección de datos del lote',
      'MEDICAMENTO_EDITADO': 'Edición del medicamento',
      'PRECIOS_LOTE_ACTUALIZADOS': 'Actualización de precios del lote',
      'AJUSTE_INGRESO_LOTE': 'Ajuste del ingreso',
      'CANTIDAD_INGRESO_RECUPERADA': 'Recuperación del ingreso original',
      'CONCILIACION_INGRESO_HISTORICO': 'Conciliación del ingreso histórico',
    }[evento];
    if (conocido != null) return conocido;
    final texto = evento.replaceAll('_', ' ').toLowerCase();
    return texto.isEmpty
        ? 'Movimiento'
        : '${texto[0].toUpperCase()}${texto.substring(1)}';
  }

  Widget _evento(Map<String, dynamic> m) {
    final evento = '${m['tipo_evento']}';
    final titulo = _tituloEvento(evento);
    final icono =
        {
          'ENTRADA': Icons.south_west_rounded,
          'SALIDA': Icons.north_east_rounded,
          'TRANSFERENCIA': Icons.local_shipping_outlined,
          'DEVOLUCION': Icons.assignment_return_outlined,
          'AJUSTE': Icons.edit_note_rounded,
        }[m['naturaleza']] ??
        Icons.history_rounded;
    final actor = evento.contains('RECEPCION')
        ? 'Recibió'
        : evento == 'SALIDA_A_TRANSITO' || evento.contains('DESPACHO')
        ? 'Despachó'
        : 'Registró';
    return Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: _color.withValues(alpha: .25), width: 2),
          ),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -11,
              top: 12,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: _color,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(icono, size: 14, color: Colors.white),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 0, 14),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _color.withValues(alpha: .04),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _color.withValues(alpha: .14)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '$titulo${m['cantidad'] == null ? '' : ' · ${m['cantidad']} ${widget.producto['unidad_presentacion']}'}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: _color,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      fechaKardex(m['fecha'], hora: true),
                      style: const TextStyle(fontSize: 12),
                    ),
                    if (m['origen'] != null || m['destino'] != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        '${m['origen'] ?? 'Origen no registrado'} → ${m['destino'] ?? 'Destino no registrado'}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      children: [
                        CodigoKardex(
                          codigo: m['numero_lote']?.toString(),
                          color: _color,
                        ),
                        CodigoKardex(
                          codigo: m['codigo_pedido']?.toString(),
                          color: _color,
                        ),
                        CodigoKardex(
                          codigo: m['numero_ficha']?.toString(),
                          color: _color,
                        ),
                        CodigoKardex(
                          codigo: m['documento']?.toString(),
                          color: _color,
                        ),
                      ],
                    ),
                    if (m['costo_unitario'] != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Costo unitario: ${importeKardex(m['costo_unitario'])}',
                        style: const TextStyle(fontSize: 13),
                      ),
                      if (m['costo_total'] != null)
                        Text(
                          'Costo total: ${importeKardex(m['costo_total'])}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                    if (m['naturaleza'] == 'ENTRADA' &&
                        m['costo_unitario'] == null)
                      const Text(
                        'Costo histórico no registrado.',
                        style: TextStyle(fontSize: 12),
                      ),
                    if (m['valor_unitario'] != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Valor unitario registrado: ${importeKardex(m['valor_unitario'])}',
                        style: const TextStyle(fontSize: 13),
                      ),
                      if (m['valor_total'] != null)
                        Text(
                          'Valor total registrado: ${importeKardex(m['valor_total'])}',
                          style: const TextStyle(fontSize: 13),
                        ),
                    ],
                    if (m['cantidad_anterior'] != null &&
                        m['cantidad_nueva'] != null)
                      Text(
                        'Cantidad: ${m['cantidad_anterior']} → ${m['cantidad_nueva']}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    const SizedBox(height: 6),
                    Text(
                      '$actor: ${m['usuario'] ?? 'Usuario no registrado'}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    if (m['motivo'] != null &&
                        m['motivo'].toString().trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Motivo: ${m['motivo']}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
