import '../../../almacen/presentation/views/escaner_gtin_view.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/tema_pedidos.dart';
import '../../../../core/widgets/accion_gestion.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../../../core/widgets/paginacion_pedidos.dart';
import '../../../../core/widgets/selector_catalogo.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../auth/domain/entities/user_entity.dart';
import '../../../almacen/data/models/medicamento_model.dart';
import '../../../almacen/data/repositories/kardex_repository.dart';
import '../../../almacen/presentation/views/editar_medicamento_view.dart';
import '../../../almacen/presentation/views/kardex_producto_view.dart';
import '../../../almacen/presentation/widgets/kardex_presentacion.dart';
import '../../../fichas/data/repositories/fichas_repository.dart';

/// Entrada al Kardex: un registro por producto, incluyendo productos sin stock.
class GestionInventarioAlmacenView extends StatefulWidget {
  final String filtroInicial;
  final bool soloLectura;
  const GestionInventarioAlmacenView({
    super.key,
    this.filtroInicial = 'TODOS',
    this.soloLectura = false,
  });
  @override
  State<GestionInventarioAlmacenView> createState() => _CatalogoKardexState();
}

class _CatalogoKardexState extends State<GestionInventarioAlmacenView> {
  final _repo = const KardexRepository();
  final _buscar = TextEditingController();
  Timer? _espera;
  List<Map<String, dynamic>> _productos = [];
  List<String> _laboratorios = [], _familias = [];
  String? _laboratorio, _familia, _error;
  late String _filtro;
  int _desde = 0, _total = 0, _revision = 0;
  int get _tamanoPagina => _buscar.text.trim().isEmpty ? 5 : 30;
  bool _cargando = true;
  static const _prefijos = [
    'FARM-AMP',
    'FARM-SUT',
    'FARM-GOT',
    'FARM-MGE',
    'FARM-MCO',
    'FARM-VAC',
    'FARM-DEM',
    'FARM-PSI',
    'FARM-PSA',
    'FARM-DER',
    'FARM-MAR',
    'FARM-REF',
  ];
  static const _filtros = {
    'TODOS': 'Todos',
    'CON_STOCK': 'Con stock en Almacén',
    'FEFO': 'FEFO crítico',
    'FRIO': 'Cadena de frío',
    'BAJO_STOCK': 'Bajo stock',
  };
  bool get _lectura =>
      widget.soloLectura ||
      ![
        'ADMINISTRADOR',
        'ALMACEN',
      ].contains(context.read<AuthViewModel>().currentUser?.rol.dbValue);
  String get _rol =>
      widget.soloLectura ||
          context.read<AuthViewModel>().currentUser?.rol.dbValue ==
              'JEFATURA_FARMACIA'
      ? 'JEFATURA_FARMACIA'
      : 'ALMACEN';
  Color get _color => TemaPedidos.colorRol(_rol);
  @override
  void initState() {
    super.initState();
    _filtro = _filtros.containsKey(widget.filtroInicial)
        ? widget.filtroInicial
        : 'TODOS';
    _cargar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _cargar({bool reiniciar = false}) async {
    _espera?.cancel();
    final revision = ++_revision;
    if (reiniciar) _desde = 0;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final datos = await _repo.catalogo(
        busqueda: _buscar.text.trim(),
        laboratorio: _laboratorio,
        familia: _familia,
        filtro: _filtro,
        desde: _desde,
        limite: _tamanoPagina,
      );
      if (!mounted || revision != _revision) return;
      if (_laboratorio != null &&
          !(datos['laboratorios'] as List).contains(_laboratorio)) {
        _laboratorio = null;
        await _cargar(reiniciar: true);
        return;
      }
      if ((datos['productos'] as List).isEmpty && _desde > 0) {
        _desde = 0;
        await _cargar();
        return;
      }
      setState(() {
        _productos = (datos['productos'] as List)
            .map((p) => Map<String, dynamic>.from(p as Map))
            .toList();
        _total = enteroKardex(datos['total']);
        _laboratorios = (datos['laboratorios'] as List).cast<String>();
        _familias = {
          ..._prefijos,
          ...(datos['familias'] as List).cast<String>(),
        }.toList()..sort();
        _cargando = false;
      });
    } catch (e) {
      if (mounted && revision == _revision) {
        setState(() {
          _cargando = false;
          _error = FichasRepository.mensajeError(e);
        });
      }
    }
  }

  Future<void> _escanear() async {
    final codigo = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => EscanerGtinView(devolverCodigo: true, rolVisual: _rol),
      ),
    );
    if (!mounted || codigo == null || codigo.trim().isEmpty) return;
    _buscar.text = codigo;
    await _cargar(reiniciar: true);
  }

  void _buscarCambio(String texto) {
    _espera?.cancel();
    _revision++;
    setState(() => _cargando = true);
    _espera = Timer(
      const Duration(milliseconds: 350),
      () => _cargar(reiniciar: true),
    );
  }

  Future<void> _abrir(Map<String, dynamic> producto) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => KardexProductoView(
          medicamentoId: producto['id'] as String,
          soloLectura: _lectura,
        ),
      ),
    );
    if (mounted) await _cargar();
  }

  Future<void> _editar(Map<String, dynamic> producto) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditarMedicamentoView(
          medicamento: MedicamentoModel.fromMap(producto),
        ),
      ),
    );
    if (mounted) await _cargar();
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: TemaPedidos.aplicar(context, _rol),
    child: Builder(
      builder: (context) => Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Kardex'),
          actions: [
            IconButton(
              tooltip: 'Actualizar',
              onPressed: _cargando ? null : () => _cargar(),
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
                  SeccionMenu(
                    titulo: 'Buscar medicamentos',
                    icono: Icons.manage_search_rounded,
                    color: _color,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _buscar,
                              onChanged: _buscarCambio,
                              decoration: const InputDecoration(
                                labelText: 'Nombre, código, GTIN o lote',
                                prefixIcon: Icon(Icons.search_rounded),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            tooltip: 'Escanear código de barras',
                            onPressed: _escanear,
                            icon: const Icon(Icons.camera_alt_outlined),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SelectorCatalogo(
                        value: _laboratorio,
                        compacto: true,
                        decoration: const InputDecoration(
                          labelText: 'Laboratorio',
                          prefixIcon: Icon(Icons.science_outlined),
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('Todos los laboratorios'),
                          ),
                          for (final lab in _laboratorios)
                            DropdownMenuItem(value: lab, child: Text(lab)),
                        ],
                        onChanged: (v) {
                          setState(() => _laboratorio = v);
                          _cargar(reiniciar: true);
                        },
                      ),
                      const SizedBox(height: 10),
                      SelectorCatalogo(
                        value: _familia,
                        compacto: true,
                        decoration: const InputDecoration(
                          labelText: 'Familia',
                          prefixIcon: Icon(Icons.category_outlined),
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('Todas las familias'),
                          ),
                          for (final f in _familias)
                            DropdownMenuItem(value: f, child: Text(f)),
                          const DropdownMenuItem(
                            value: 'SIN_GRUPO',
                            child: Text('Sin código de familia'),
                          ),
                        ],
                        onChanged: (v) {
                          setState(() => _familia = v);
                          _cargar(reiniciar: true);
                        },
                      ),
                      const SizedBox(height: 10),
                      FiltrosKardex(
                        valor: _filtro,
                        color: _color,
                        opciones: const [
                          ('TODOS', 'Todos', Icons.apps_rounded),
                          ('CON_STOCK', 'Stock', Icons.inventory_2_outlined),
                          ('FEFO', 'FEFO', Icons.event_busy_outlined),
                          ('FRIO', 'Frío', Icons.ac_unit_rounded),
                          (
                            'BAJO_STOCK',
                            'Bajo stock',
                            Icons.inventory_outlined,
                          ),
                        ],
                        onChanged: (v) {
                          setState(() => _filtro = v);
                          _cargar(reiniciar: true);
                        },
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed: () {
                          setState(() {
                            _buscar.clear();
                            _laboratorio = null;
                            _familia = null;
                            _filtro = 'TODOS';
                          });
                          _cargar(reiniciar: true);
                        },
                        icon: const Icon(Icons.filter_alt_off_outlined),
                        label: const Text('Limpiar filtros'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_cargando)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null)
                    SeccionMenu(
                      titulo: 'No se pudo consultar',
                      icono: Icons.cloud_off_outlined,
                      color: _color,
                      children: [
                        Text(_error!),
                        FilledButton(
                          onPressed: () => _cargar(),
                          child: const Text('Reintentar'),
                        ),
                      ],
                    )
                  else ...[
                    if (_productos.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'No hay medicamentos que coincidan con los filtros.',
                        ),
                      ),
                    for (final p in _productos)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Material(
                          color: Colors.white,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: _color.withValues(alpha: .18),
                            ),
                          ),
                          child: InkWell(
                            onTap: () => _abrir(p),
                            child: FondoMedicamentoKardex(
                              color: _color,
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    CabeceraProductoKardex(
                                      producto: p,
                                      color: _color,
                                      encuadrar: false,
                                    ),
                                    const SizedBox(height: 12),
                                    StockKardex(
                                      almacen: enteroKardex(
                                        p['almacen_fisico'],
                                      ),
                                      farmacia: enteroKardex(
                                        p['farmacia_fisico'],
                                      ),
                                      transito: enteroKardex(p['en_transito']),
                                      color: _color,
                                    ),
                                    const SizedBox(height: 8),
                                    if (_filtro == 'FEFO')
                                      Text(
                                        '${p['lotes_fefo']} lotes próximos a vencer',
                                        style: TextStyle(
                                          color: _color,
                                          fontSize: 12,
                                        ),
                                      ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: FilledButton.icon(
                                            onPressed: () => _abrir(p),
                                            icon: const Icon(
                                              Icons.inventory_2_outlined,
                                            ),
                                            label: const Text(
                                              'Ver lotes y movimientos',
                                            ),
                                          ),
                                        ),
                                        if (!_lectura) ...[
                                          const SizedBox(width: 8),
                                          AccionGestion(
                                            ayuda: 'Editar medicamento',
                                            icono: Icons.edit_outlined,
                                            colorTarjeta: _color,
                                            onPressed: () => _editar(p),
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
                    PaginacionPedidos(
                      paginaActual: _desde ~/ _tamanoPagina + 1,
                      totalPaginas: (_total / _tamanoPagina).ceil().clamp(
                        1,
                        1 << 30,
                      ),
                      color: _color,
                      onAnterior: _desde == 0
                          ? null
                          : () {
                              _desde -= _tamanoPagina;
                              _cargar();
                            },
                      onSiguiente: _desde + _tamanoPagina >= _total
                          ? null
                          : () {
                              _desde += _tamanoPagina;
                              _cargar();
                            },
                    ),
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
