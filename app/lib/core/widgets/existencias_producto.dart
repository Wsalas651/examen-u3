import 'package:flutter/material.dart';

/// Disponibilidad por ubicación; una proyección nunca acredita la recepción.
class ExistenciasProducto extends StatelessWidget {
  final int farmacia, almacen;
  final Color color;
  final int? farmaciaPrevista, almacenPrevisto;
  const ExistenciasProducto({
    super.key,
    required this.farmacia,
    required this.almacen,
    required this.color,
    this.farmaciaPrevista,
    this.almacenPrevisto,
  });

  Widget _ubicacion(String titulo, IconData icono, int actual, int? previsto) =>
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icono, size: 18, color: color),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      titulo,
                      style: TextStyle(fontSize: 14, color: color),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                previsto == null
                    ? '$actual'
                    : previsto < 0
                    ? '$actual · faltan ${-previsto}'
                    : '$actual → $previsto',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: previsto != null && previsto < 0
                      ? const Color(0xFFB45309)
                      : color,
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        decoration: BoxDecoration(
          color: color.withValues(alpha: .07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: .2)),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ubicacion(
                'Farmacia',
                Icons.local_pharmacy_outlined,
                farmacia,
                farmaciaPrevista,
              ),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: color.withValues(alpha: .18),
              ),
              _ubicacion(
                'Almacén',
                Icons.warehouse_outlined,
                almacen,
                almacenPrevisto,
              ),
            ],
          ),
        ),
      ),
      if (farmaciaPrevista != null || almacenPrevisto != null) ...[
        const SizedBox(height: 4),
        Text(
          farmaciaPrevista != null
              ? 'Disponible ahora → previsto al marcar listo.'
              : 'Disponible ahora → previsto al despachar. Farmacia confirma la recepción.',
          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
      ],
    ],
  );
}
