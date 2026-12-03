import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/tema_pedidos.dart';
import '../../../../core/utils/periodo_pedidos.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../../../core/widgets/paginacion_pedidos.dart';
import '../../../almacen/presentation/views/kardex_producto_view.dart';
import '../../../almacen/presentation/views/solicitudes_abastecimiento_view.dart';
import '../../../almacen/presentation/widgets/kardex_presentacion.dart';
import '../../../fichas/data/repositories/fichas_repository.dart';
import '../../../fichas/presentation/views/ficha_detalle_atencion_view.dart';
import '../../data/dashboard_repository.dart';
import '../widgets/graficos_supervision.dart';

class DetalleDashboardView extends StatefulWidget {
  final String tipo, titulo;
  final DateTime inicio, fin;
  final String? area, estado;
  const DetalleDashboardView({
    super.key,
    required this.tipo,
    required this.titulo,
    required this.inicio,
    required this.fin,
    this.area,
    this.estado,
  });
  @override
  State<DetalleDashboardView> createState() => _DetalleState();
}

class _DetalleState extends State<DetalleDashboardView> {
  final _repo = const DashboardJefaturaRepository();
  List<Map<String, dynamic>> _filas = [];
  int _desde = 0, _total = 0;
  bool _cargando = true;
  String? _error;
  static const _color = AppColors.jefaturaColor;
  bool get _actual =>
      const ['CRITICO', 'FEFO', 'VENCIDOS'].contains(widget.tipo);
  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final d = await _repo.detalle(
        widget.tipo,
        widget.inicio,
        widget.fin,
        area: widget.area,
        estado: widget.estado,
        desde: _desde,
      );
      if (!mounted) return;
      if (_desde > 0 && filasDashboard(d['registros']).isEmpty) {
        _desde = 0;
        await _cargar();
        return;
      }
      setState(() {
        _filas = filasDashboard(d['registros']);
        _total = numeroDashboard(d['total']);
        _cargando = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _cargando = false;
          _error = FichasRepository.mensajeError(e);
        });
      }
    }
  }

  Future<void> _abrir(Map<String, dynamic> r) async {
    final Widget vista;
    if (widget.tipo == 'ABASTECIMIENTO') {
      vista = SolicitudesAbastecimientoView(
        solicitudId: '${r['id']}',
        soloLectura: true,
      );
    } else if (widget.tipo == 'FICHAS' || widget.tipo == 'CONSUMO') {
      vista = FichaDetalleAtencionView(
        fichaId: '${r['id']}',
        soloLectura: true,
      );
    } else {
      vista = KardexProductoView(
        medicamentoId: '${r['medicamento_id']}',
        soloLectura: true,
      );
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => vista));
    if (mounted) await _cargar();
  }

  String _estado(String valor) =>
      const {
        'SOLICITADO': 'Pendiente',
        'PENDIENTE': 'Pendiente',
        'EN_PREPARACION': 'En preparación',
        'LISTO_PARA_RECOJO': 'Listo para recoger',
        'LISTO': 'Por recibir',
        'ENTREGADO': 'Entregado',
        'COMPLETADO': 'Completado',
        'CANCELADO': 'Cancelado',
        'RECHAZADO': 'Rechazado',
        'CONSUMO': 'Consumo confirmado',
        'REVERSION': 'Reversión',
        'CRITICO': 'Stock crítico',
        'FEFO': 'Próximo a vencer',
        'VENCIDOS': 'Vencido',
      }[valor] ??
      valor;

  @override
  Widget build(BuildContext context) => Theme(
    data: TemaPedidos.aplicar(context, 'JEFATURA_FARMACIA'),
    child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(widget.titulo),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _cargando ? null : _cargar,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ContenidoAdaptable(
          padding: EdgeInsets.zero,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SeccionMenu(
                titulo: _actual
                    ? 'Existencias actuales'
                    : PeriodoPedidos.etiqueta(widget.inicio, widget.fin),
                icono: _actual
                    ? Icons.inventory_2_outlined
                    : Icons.date_range_outlined,
                color: _color,
                children: [
                  Text(
                    _actual
                        ? '$_total alertas de inventario'
                        : '$_total registros del período, sin arrastre de otros meses.',
                    style: const TextStyle(fontSize: 13),
                  ),
                  if (_cargando)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null) ...[
                    Text(_error!),
                    FilledButton(
                      onPressed: _cargar,
                      child: const Text('Reintentar'),
                    ),
                  ] else if (_filas.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Sin registros para esta consulta.'),
                    )
                  else ...[
                    for (final r in _filas)
                      Container(
                        margin: const EdgeInsets.only(top: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _color.withValues(alpha: .2),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '${r['nombre']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            if (r['codigo'] != null)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: CodigoKardex(
                                  codigo: '${r['codigo']}',
                                  color: _color,
                                ),
                              ),
                            Wrap(
                              spacing: 10,
                              runSpacing: 6,
                              children: [
                                if (r['fecha'] != null)
                                  Text(
                                    fechaKardex(r['fecha'], hora: true),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                Text(
                                  _estado('${r['estado']}'),
                                  style: const TextStyle(
                                    color: _color,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            if (r['responsable'] != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  'Solicitado por: ${r['responsable']}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            if (widget.tipo == 'FICHAS')
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  'Origen: ${const {'FARMACIA': 'Farmacia', 'AREA': 'Área solicitante', 'ADMINISTRACION': 'Administración'}[r['origen']] ?? 'Sin origen histórico registrado'}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            if (_actual && r['origen'] != null)
                              Text(
                                'Ubicación: ${r['origen']}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            if (r['cantidad'] != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  '${r['cantidad']} und.${const ['COMPRAS', 'CONSUMO'].contains(widget.tipo) ? ' · ${solesDashboard(r['importe'])}' : ''}',
                                  style: const TextStyle(
                                    color: _color,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            if (r['detalle'] != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  '${r['detalle']}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            const SizedBox(height: 10),
                            FilledButton.tonalIcon(
                              onPressed: () => _abrir(r),
                              icon: const Icon(Icons.manage_search_rounded),
                              label: Text(
                                widget.tipo == 'COMPRAS' || _actual
                                    ? 'Consultar Kardex'
                                    : 'Ver detalle e historial',
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),
                    PaginacionPedidos(
                      paginaActual: _desde ~/ 30 + 1,
                      totalPaginas: (_total / 30).ceil().clamp(1, 2147483647),
                      color: _color,
                      onAnterior: _cargando || _desde == 0
                          ? null
                          : () {
                              _desde = (_desde - 30).clamp(0, _total);
                              _cargar();
                            },
                      onSiguiente: _cargando || _desde + 30 >= _total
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
  );
}
