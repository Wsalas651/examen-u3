import 'package:flutter/material.dart';

/// Los controles permanecen en una fila sin reducir la escala de texto.
class PaginacionPedidos extends StatelessWidget {
  final int paginaActual, totalPaginas;
  final Color color;
  final VoidCallback? onAnterior, onSiguiente;
  const PaginacionPedidos({
    super.key,
    required this.paginaActual,
    required this.totalPaginas,
    required this.color,
    required this.onAnterior,
    required this.onSiguiente,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limites) {
      final compacto =
          limites.maxWidth < 300 ||
          MediaQuery.textScalerOf(context).scale(14) > 18;
      Widget boton(
        String titulo,
        IconData icono,
        VoidCallback? accion,
      ) => Tooltip(
        message: titulo,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            minimumSize: const Size(0, 48),
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          onPressed: accion,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icono, size: 18, semanticLabel: compacto ? titulo : null),
              if (!compacto) ...[const SizedBox(width: 2), Text(titulo)],
            ],
          ),
        ),
      );
      return Row(
        children: [
          Expanded(
            child: boton('Anterior', Icons.chevron_left_rounded, onAnterior),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: compacto ? 2 : 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Página $paginaActual de $totalPaginas',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: boton('Siguiente', Icons.chevron_right_rounded, onSiguiente),
          ),
        ],
      );
    },
  );
}
