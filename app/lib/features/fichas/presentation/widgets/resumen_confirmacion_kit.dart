import '../../../../core/utils/fecha_peru.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/tema_area.dart';
import '../../../../core/theme/tema_pedidos.dart';
import '../../domain/confirmacion_kit_ficha.dart';

/// Mismo desglose en la decisión de envío y en el detalle histórico de Farmacia.
class ResumenConfirmacionKit extends StatelessWidget {
  final ConfirmacionKitFicha confirmacion;
  final TemaArea tema;
  final bool historico;
  const ResumenConfirmacionKit({
    super.key,
    required this.confirmacion,
    required this.tema,
    this.historico = false,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FranjaPedidos(
        titulo: historico ? 'Confirmación al enviar' : 'Confirmar pedido',
        icono: Icons.fact_check_outlined,
      ),
      const SizedBox(height: 16),
      Text(
        confirmacion.nombreKit,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      Text(
        confirmacion.personalizado
            ? 'Pedido personalizado'
            : 'Contenido original del kit',
      ),
      if (historico && _fechaConfirmacion != null) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(Icons.schedule_rounded, size: 16, color: tema.principal),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _fechaConfirmacion!,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: confirmacion.completo ? tema.suave : const Color(0xFFFFF4DF),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              confirmacion.completo
                  ? Icons.check_circle_outline_rounded
                  : Icons.inventory_2_outlined,
              color: confirmacion.completo
                  ? tema.principal
                  : const Color(0xFF946000),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                confirmacion.completo
                    ? 'Pedido completo: hay stock en Farmacia.'
                    : 'Pedido incompleto: revisa los faltantes y productos excluidos.',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      for (final p in confirmacion.productos) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tema.principal.withValues(alpha: .18)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                p['nombre'] as String? ?? 'Producto',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if ((p['laboratorio'] as String? ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  p['laboratorio'] as String,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF626675),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Table(
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(
                    children: [
                      _titulo(Icons.shopping_bag_outlined, 'Solicitado'),
                      _titulo(Icons.medication_outlined, 'Farmacia'),
                      _titulo(Icons.remove_circle_outline_rounded, 'Falta'),
                    ],
                  ),
                  TableRow(
                    children: [
                      for (final campo in [
                        'solicitado',
                        'disponible',
                        'faltante',
                      ])
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            '${p[campo] ?? 0}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color:
                                  campo == 'faltante' &&
                                      (p[campo] as num? ?? 0) > 0
                                  ? const Color(0xFFB3261E)
                                  : tema.principal,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
      if (confirmacion.excluidos.isNotEmpty) ...[
        const SizedBox(height: 4),
        const FranjaPedidos(
          titulo: 'Productos excluidos',
          icono: Icons.block_rounded,
        ),
        const SizedBox(height: 8),
        const Text(
          'Deshabilitados: no se incluyen en el pedido.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        for (final p in confirmacion.excluidos)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.block_rounded,
                  size: 18,
                  color: Color(0xFF946000),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text('${p['nombre']} · ${p['cantidad']} und.')),
              ],
            ),
          ),
      ],
      const SizedBox(height: 8),
      Text(
        historico
            ? 'Disponibilidad registrada al confirmar. No representa el stock actual.'
            : 'Al confirmar se guardará este detalle para Farmacia y auditoría. '
                  'El stock de Almacén no se cuenta como disponible en Farmacia.',
        style: const TextStyle(
          fontSize: 12,
          height: 1.4,
          color: Color(0xFF626675),
        ),
      ),
    ],
  );

  String? get _fechaConfirmacion {
    final fecha = FechaPeru.interpretar(confirmacion.datos['confirmada_en']);
    if (fecha == null) return null;
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(fecha.day)}/${dos(fecha.month)}/${fecha.year} · ${dos(fecha.hour)}:${dos(fecha.minute)}';
  }

  Widget _titulo(IconData icono, String texto) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      Icon(icono, color: tema.principal, size: 16),
      Text(
        texto,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 12),
      ),
    ],
  );
}
