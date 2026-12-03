import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/tema_area.dart';
import 'diseno_adaptable.dart';
import 'menu_modulos.dart';
import 'mensajes_app.dart';
import 'opcion_multiple.dart';
import 'producto_editable.dart';

/// Datos visuales comunes; los adaptadores conservan los datos de cada flujo.
class ProductoParaSeleccion {
  final String id, nombre;
  final String? presentacion, laboratorio;
  final int farmacia, almacen, transito;
  final bool activo;
  const ProductoParaSeleccion({
    required this.id,
    required this.nombre,
    this.presentacion,
    this.laboratorio,
    required this.farmacia,
    required this.almacen,
    required this.transito,
    required this.activo,
  });
}

class ProductoPreparado {
  final ProductoParaSeleccion producto;
  final int cantidad;
  final bool esInsumo;
  const ProductoPreparado(
    this.producto, {
    this.cantidad = 1,
    required this.esInsumo,
  });
  ProductoPreparado copyWith({int? cantidad, bool? esInsumo}) =>
      ProductoPreparado(
        producto,
        cantidad: cantidad ?? this.cantidad,
        esInsumo: esInsumo ?? this.esInsumo,
      );
}

/// Borrador local de ambas secciones. Cancelar no escribe ni modifica al padre.
class SelectorProductosMultiple extends StatefulWidget {
  final TemaArea tema;
  final Future<List<ProductoParaSeleccion>> Function(String) buscar;
  final Future<List<ProductoParaSeleccion>> Function(String, int)? buscarPagina;
  final int tamanoPagina;
  final ValueChanged<List<ProductoPreparado>> onGuardar;
  final Set<String> idsYaSeleccionados;
  final bool limitarPorStock, iniciarEnInsumos;
  final String? aviso;
  const SelectorProductosMultiple({
    super.key,
    required this.tema,
    required this.buscar,
    this.buscarPagina,
    this.tamanoPagina = 100,
    required this.onGuardar,
    this.idsYaSeleccionados = const {},
    this.limitarPorStock = false,
    this.iniciarEnInsumos = false,
    this.aviso,
  });
  @override
  State<SelectorProductosMultiple> createState() =>
      _SelectorProductosMultipleState();
}

class _SelectorProductosMultipleState extends State<SelectorProductosMultiple> {
  final _busqueda = TextEditingController();
  final _seleccion = <String, ProductoPreparado>{};
  Timer? _espera;
  int _revision = 0;
  List<ProductoParaSeleccion> _catalogo = [];
  bool _cargando = true, _soloStock = false;
  bool _hayMas = false, _cargandoMas = false;
  String? _errorPagina;
  late bool _insumos;
  String? _error;

  @override
  void initState() {
    super.initState();
    _insumos = widget.iniciarEnInsumos;
    _buscar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _busqueda.dispose();
    super.dispose();
  }

  void _programar(String _) {
    _espera?.cancel();
    _revision++;
    setState(() {
      _cargando = true;
      _error = null;
    });
    _espera = Timer(const Duration(milliseconds: 300), _buscar);
  }

  Future<void> _buscar() async {
    final revision = ++_revision;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final datos = widget.buscarPagina == null
          ? await widget.buscar(_busqueda.text)
          : await widget.buscarPagina!(_busqueda.text, 0);
      if (!mounted || revision != _revision) return;
      setState(() {
        _catalogo = datos;
        _hayMas =
            widget.buscarPagina != null && datos.length == widget.tamanoPagina;
        _cargandoMas = false;
        _errorPagina = null;
        _cargando = false;
      });
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _error = 'No se pudo cargar el catálogo. Reintenta la búsqueda.';
        _cargando = false;
      });
    }
  }

  Future<void> _cargarMas() async {
    if (_cargando || _cargandoMas || !_hayMas || widget.buscarPagina == null) {
      return;
    }
    final revision = _revision;
    setState(() {
      _cargandoMas = true;
      _errorPagina = null;
    });
    try {
      final datos = await widget.buscarPagina!(
        _busqueda.text,
        _catalogo.length,
      );
      if (!mounted || revision != _revision) return;
      setState(() {
        _catalogo = [..._catalogo, ...datos];
        _hayMas = datos.length == widget.tamanoPagina;
        _cargandoMas = false;
      });
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _cargandoMas = false;
        _errorPagina =
            'No se pudo cargar la siguiente página. Puedes reintentar.';
      });
    }
  }

  Widget _stock(ProductoParaSeleccion p) => Wrap(
    spacing: 10,
    runSpacing: 4,
    children: [
      Text(
        'Farmacia: ${p.farmacia}',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: p.farmacia == 0 ? Colors.red.shade700 : widget.tema.principal,
        ),
      ),
      Text('Almacén: ${p.almacen}', style: const TextStyle(fontSize: 12)),
      if (p.transito > 0)
        Text(
          'En tránsito: ${p.transito}',
          style: const TextStyle(fontSize: 12),
        ),
    ],
  );

  Widget _preparado(ProductoPreparado item) {
    final p = item.producto;
    return ProductoEditable(
      key: ValueKey('preparado-${p.id}'),
      nombre: p.nombre,
      presentacion: p.presentacion,
      laboratorio: p.laboratorio,
      color: widget.tema.principal,
      informacion: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _stock(p),
          if (!widget.limitarPorStock && item.cantidad > p.farmacia)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: MensajesApp.nota(
                'Faltan ${item.cantidad - p.farmacia} en Farmacia. '
                '${p.almacen > 0 ? 'Requiere abastecimiento desde Almacén.' : 'Requiere reposición.'}',
                tipo: TipoMensaje.advertencia,
              ),
            ),
        ],
      ),
      opciones: PopupMenuButton<String>(
        tooltip: 'Opciones del producto',
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        menuPadding: const EdgeInsets.all(8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: widget.tema.principal.withValues(alpha: .18)),
        ),
        position: PopupMenuPosition.under,
        child: Container(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          decoration: BoxDecoration(
            color: widget.tema.suave,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.tema.principal.withValues(alpha: .18),
            ),
          ),
          child: Icon(Icons.more_vert_rounded, color: widget.tema.principal),
        ),
        onSelected: (accion) => setState(() {
          if (accion == 'MOVER') {
            _seleccion[p.id] = item.copyWith(esInsumo: !item.esInsumo);
          } else {
            _seleccion.remove(p.id);
          }
        }),
        itemBuilder: (_) => [
          _accionMenu(
            'MOVER',
            item.esInsumo ? 'Mover a medicamentos' : 'Mover a insumos',
            Icons.swap_horiz_rounded,
          ),
          _accionMenu(
            'QUITAR',
            'Quitar de la lista',
            Icons.delete_outline_rounded,
            solida: true,
          ),
        ],
      ),
      control: CantidadProducto(
        cantidad: item.cantidad,
        color: widget.tema.principal,
        maximo: widget.limitarPorStock ? p.farmacia : 999999999,
        onChanged: (n) =>
            setState(() => _seleccion[p.id] = item.copyWith(cantidad: n)),
      ),
    );
  }

  PopupMenuItem<String> _accionMenu(
    String valor,
    String titulo,
    IconData icono, {
    bool solida = false,
  }) => PopupMenuItem(
    value: valor,
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: solida ? widget.tema.principal : widget.tema.suave,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icono, color: solida ? Colors.white : widget.tema.principal),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              titulo,
              style: TextStyle(
                color: solida ? Colors.white : widget.tema.principal,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _opcion(ProductoParaSeleccion p) {
    final existente = widget.idsYaSeleccionados.contains(p.id);
    final habilitado =
        p.activo && !existente && (!widget.limitarPorStock || p.farmacia > 0);
    return OpcionMultiple(
      titulo: p.nombre,
      seleccionada: false,
      onChanged: habilitado
          ? (_) => setState(() {
              _seleccion[p.id] = ProductoPreparado(p, esInsumo: _insumos);
            })
          : null,
      subtitulo: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (p.presentacion?.isNotEmpty == true)
              Text(p.presentacion!, style: const TextStyle(fontSize: 12)),
            if (p.laboratorio?.isNotEmpty == true)
              Text(p.laboratorio!, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 6),
            _stock(p),
            if (existente)
              const Text(
                'Ya incluido en el formulario',
                style: TextStyle(fontSize: 12),
              ),
            if (!p.activo)
              const Text('Producto inactivo', style: TextStyle(fontSize: 12)),
            if (widget.limitarPorStock && p.farmacia == 0)
              const Text(
                'Sin stock disponible en Farmacia',
                style: TextStyle(fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preparados = _seleccion.values
        .where((p) => p.esInsumo == _insumos)
        .toList();
    final visibles = _catalogo
        .where(
          (p) =>
              !_seleccion.containsKey(p.id) &&
              (!_soloStock || (p.activo && p.farmacia > 0)),
        )
        .toList();
    return DialogoAdaptable(
      anchoMaximo: 620,
      desplazable: false,
      child: SizedBox(
        height: DisenoAdaptable.altoDialogo(context),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(
                    Icons.playlist_add_rounded,
                    color: widget.tema.principal,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Seleccionar productos',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancelar',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: CustomScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PestanasProductos(
                            izquierda: !_insumos,
                            color: widget.tema.principal,
                            contadorIzquierda: _seleccion.values
                                .where((p) => !p.esInsumo)
                                .length,
                            contadorDerecha: _seleccion.values
                                .where((p) => p.esInsumo)
                                .length,
                            onChanged: (v) => setState(() => _insumos = !v),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _busqueda,
                            onChanged: _programar,
                            decoration: InputDecoration(
                              labelText: 'Buscar productos',
                              hintText: 'Nombre, presentación o laboratorio',
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: _busqueda.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Limpiar búsqueda',
                                      icon: const Icon(Icons.close_rounded),
                                      onPressed: () {
                                        _busqueda.clear();
                                        _programar('');
                                      },
                                    ),
                            ),
                          ),
                          if (widget.limitarPorStock)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: FilterChip(
                                  label: const Text(
                                    'Solo con stock en Farmacia',
                                  ),
                                  selected: _soloStock,
                                  onSelected: (v) =>
                                      setState(() => _soloStock = v),
                                ),
                              ),
                            ),
                          if (widget.aviso != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Text(
                                widget.aviso!,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          const SizedBox(height: 14),
                          CabeceraMenu(
                            titulo: 'Tu selección',
                            icono: Icons.checklist_rounded,
                            color: widget.tema.principal,
                          ),
                          const SizedBox(height: 12),
                          if (preparados.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(bottom: 14),
                              child: Text(
                                'Selecciona productos del catálogo para esta sección.',
                              ),
                            ),
                        ],
                      ),
                    ),
                    SliverList.builder(
                      itemCount: preparados.length,
                      itemBuilder: (_, i) => _preparado(preparados[i]),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: CabeceraMenu(
                          titulo: 'Catálogo de productos',
                          icono: Icons.inventory_2_outlined,
                          color: widget.tema.principal,
                        ),
                      ),
                    ),
                    if (_cargando)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      )
                    else if (_error != null)
                      SliverToBoxAdapter(
                        child: Column(
                          children: [
                            Text(_error!),
                            TextButton.icon(
                              onPressed: _buscar,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Reintentar'),
                            ),
                          ],
                        ),
                      )
                    else if (visibles.isEmpty)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'No hay más productos para esta búsqueda.',
                          ),
                        ),
                      )
                    else
                      SliverList.builder(
                        itemCount: visibles.length,
                        itemBuilder: (_, i) => _opcion(visibles[i]),
                      ),
                    if (!_cargando && _error == null && _hayMas)
                      SliverToBoxAdapter(
                        child: Column(
                          children: [
                            if (_errorPagina != null) Text(_errorPagina!),
                            OutlinedButton.icon(
                              onPressed: _cargandoMas ? null : _cargarMas,
                              icon: _cargandoMas
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.expand_more_rounded),
                              label: const Text('Cargar más productos'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 24),
              AccionesAdaptables(
                acciones: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: widget.tema.principal,
                      backgroundColor: widget.tema.suave,
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancelar'),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: widget.tema.principal,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: widget.tema.suave,
                      disabledForegroundColor: widget.tema.principal.withValues(
                        alpha: .45,
                      ),
                    ),
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Guardar'),
                    onPressed: _seleccion.isEmpty
                        ? null
                        : () {
                            FocusScope.of(context).unfocus();
                            widget.onGuardar(
                              _seleccion.values.toList(growable: false),
                            );
                          },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
