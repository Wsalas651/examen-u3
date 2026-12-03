import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/existencias_producto.dart';
import '../../../../core/theme/tema_pedidos.dart';
import '../../domain/entities/stock_ubicacion_entity.dart';
import '../widgets/stock_presentacion.dart';

/// Revisión local: volver o cancelar no crea pedidos ni mueve existencias.
class RevisionEnvioFarmaciaView extends StatefulWidget {
  final Map<StockUbicacionEntity, int> productos;
  final String modalidad, turno, justificacion, motivo;
  final Map<String, String> secciones;
  const RevisionEnvioFarmaciaView({
    super.key,
    required this.productos,
    required this.modalidad,
    required this.turno,
    required this.justificacion,
    required this.motivo,
    this.secciones = const {},
  });
  @override
  State<RevisionEnvioFarmaciaView> createState() =>
      _RevisionEnvioFarmaciaState();
}

class _RevisionEnvioFarmaciaState extends State<RevisionEnvioFarmaciaView> {
  static const _color = AppColors.almacenColor;
  bool _confirmando = false;
  bool get _recojo => widget.modalidad == 'RECOJO';
  String get _accion =>
      _recojo ? 'Marcar listo para recojo' : 'Confirmar despacho';
  int get _unidades => widget.productos.values.fold(0, (n, c) => n + c);
  String get _turno => switch (widget.turno) {
    'DIA' => 'Día',
    'TARDE' => 'Tarde',
    'NOCHE' => 'Noche',
    _ => widget.turno,
  };

  Widget _dato(IconData icono, String titulo, String valor) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icono, color: _color, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$titulo: ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: valor),
              ],
            ),
            style: const TextStyle(fontSize: 14),
          ),
        ),
      ],
    ),
  );

  Future<void> _confirmar() async {
    if (_confirmando) return;
    setState(() => _confirmando = true);
    final acepta = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Theme(
        data: TemaPedidos.aplicar(ctx, 'ALMACEN'),
        child: AlertaAdaptable(
          title: Row(
            children: [
              const Icon(Icons.fact_check_outlined, color: _color),
              const SizedBox(width: 10),
              Expanded(child: Text(_accion)),
            ],
          ),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _dato(
                Icons.local_pharmacy_outlined,
                'Destino',
                'Farmacia Central',
              ),
              _dato(
                _recojo
                    ? Icons.directions_walk_rounded
                    : Icons.local_shipping_outlined,
                'Modalidad',
                _recojo ? 'Farmacia recoge' : 'Almacén entrega',
              ),
              _dato(
                Icons.medication_outlined,
                'Productos',
                '${widget.productos.length}',
              ),
              _dato(Icons.inventory_2_outlined, 'Unidades', '$_unidades'),
              const SizedBox(height: 12),
              const Text(
                'Al confirmar, estas unidades dejarán de estar disponibles en Almacén. Farmacia deberá contar y confirmar su recepción para incorporarlas a su disponibilidad.',
                style: TextStyle(fontSize: 14, height: 1.4),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () => Navigator.of(ctx).pop(false),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Seguir revisando'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(ctx).pop(true),
              icon: Icon(
                _recojo
                    ? Icons.inventory_2_outlined
                    : Icons.local_shipping_outlined,
              ),
              label: Text(_accion),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _confirmando = false);
    if (acepta == true) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: TemaPedidos.aplicar(context, 'ALMACEN'),
    child: Scaffold(
      backgroundColor: stockFondo,
      appBar: AppBar(
        title: const Text('Revisar envío a Farmacia'),
        backgroundColor: _color,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: ContenidoAdaptable(
          padding: EdgeInsets.zero,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              StockSeccion(
                color: _color,
                titulo: 'Datos del envío',
                icono: Icons.local_shipping_outlined,
                children: [
                  _dato(
                    Icons.local_pharmacy_outlined,
                    'Destino',
                    'Farmacia Central',
                  ),
                  _dato(
                    Icons.route_outlined,
                    'Modalidad',
                    _recojo ? 'Farmacia recoge' : 'Almacén entrega',
                  ),
                  _dato(Icons.wb_twilight_rounded, 'Turno', _turno),
                  _dato(
                    Icons.assignment_outlined,
                    'Justificación',
                    widget.justificacion == 'STOCK_CERO'
                        ? 'Stock cero'
                        : 'Reposición de stock',
                  ),
                  _dato(Icons.description_outlined, 'Motivo', widget.motivo),
                  _dato(
                    Icons.inventory_2_outlined,
                    'Resumen',
                    '${widget.productos.length} productos · $_unidades unidades',
                  ),
                ],
              ),
              StockSeccion(
                color: _color,
                titulo: 'Productos del envío',
                icono: Icons.medication_outlined,
                children: [
                  for (final e in widget.productos.entries)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _color.withValues(alpha: .18),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            e.key.nombre,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            widget.secciones[e.key.id] == 'DISPOSITIVO_MEDICO'
                                ? 'Insumos'
                                : 'Medicamentos',
                            style: const TextStyle(fontSize: 12, color: _color),
                          ),
                          if (e.key.laboratorio.isNotEmpty)
                            Text(
                              e.key.laboratorio,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          const SizedBox(height: 8),
                          Text(
                            'Cantidad: ${e.value} ${e.key.unidad}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ExistenciasProducto(
                            farmacia: e.key.farmacia,
                            almacen: e.key.almacen,
                            almacenPrevisto: e.key.almacen - e.value,
                            color: _color,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: AccionesAdaptables(
            acciones: [
              OutlinedButton.icon(
                onPressed: _confirmando
                    ? null
                    : () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Seguir editando'),
              ),
              FilledButton.icon(
                onPressed: _confirmando ? null : _confirmar,
                icon: Icon(
                  _recojo
                      ? Icons.inventory_2_outlined
                      : Icons.local_shipping_outlined,
                ),
                label: Text(_accion),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
