import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/theme/tema_area.dart';
import '../../../../core/theme/app_theme.dart';

String solesDashboard(Object? valor) {
  if (valor is! num) return 'Sin valoración';
  final partes = valor.abs().toStringAsFixed(2).split('.');
  final entero = partes.first.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return '${valor < 0 ? '−' : ''}S/ $entero.${partes.last}';
}

int numeroDashboard(Object? valor) => (valor as num?)?.toInt() ?? 0;
List<Map<String, dynamic>> filasDashboard(Object? filas) =>
    (filas as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

class DonaAreas extends StatelessWidget {
  final List<Map<String, dynamic>> areas;
  final int? seleccion;
  final ValueChanged<int> onSelected;
  const DonaAreas({
    super.key,
    required this.areas,
    required this.seleccion,
    required this.onSelected,
  });
  @override
  Widget build(BuildContext context) {
    final total = areas.fold<int>(
      0,
      (s, a) => s + numeroDashboard(a['cantidad']),
    );
    return Center(
      child: SizedBox.square(
        dimension: 200,
        child: GestureDetector(
          onTapUp: (d) {
            final x = d.localPosition.dx - 100, y = d.localPosition.dy - 100;
            final radio = math.sqrt(x * x + y * y);
            if (total == 0 || radio < 59 || radio > 99) return;
            final angulo =
                (math.atan2(y, x) + math.pi / 2 + math.pi * 2) % (math.pi * 2);
            double acumulado = 0;
            for (var i = 0; i < areas.length; i++) {
              acumulado +=
                  numeroDashboard(areas[i]['cantidad']) / total * math.pi * 2;
              if (angulo < acumulado) {
                onSelected(i);
                return;
              }
            }
          },
          child: Stack(
            alignment: Alignment.center,
            children: [
              ExcludeSemantics(
                child: CustomPaint(
                  size: const Size.square(200),
                  painter: _DonaPainter(areas, seleccion),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(48),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${seleccion == null ? total : areas[seleccion!]['cantidad']}',
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: AppColors.jefaturaColor,
                      ),
                    ),
                    Text(
                      seleccion == null
                          ? 'Pedidos'
                          : '${areas[seleccion!]['porcentaje']}%',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DonaPainter extends CustomPainter {
  final List<Map<String, dynamic>> areas;
  final int? seleccion;
  _DonaPainter(this.areas, this.seleccion);
  @override
  void paint(Canvas canvas, Size size) {
    final centro = Offset(size.width / 2, size.height / 2),
        radio = size.width / 2 - 16;
    final rect = Rect.fromCircle(center: centro, radius: radio);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 25
      ..color = const Color(0xFFEDF1F7);
    canvas.drawCircle(centro, radio, base);
    final total = areas.fold<int>(
      0,
      (s, a) => s + numeroDashboard(a['cantidad']),
    );
    if (total == 0) return;
    double inicio = -math.pi / 2;
    for (var i = 0; i < areas.length; i++) {
      final arco = numeroDashboard(areas[i]['cantidad']) / total * math.pi * 2;
      final color = TemaArea.desde('${areas[i]['tema']}').principal;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (seleccion == i ? 31 : 25)
        ..color = color.withValues(
          alpha: seleccion == null || seleccion == i ? 1 : .3,
        );
      canvas.drawArc(
        rect,
        inicio,
        math.max(0, arco - math.min(.025, arco * .1)),
        false,
        paint,
      );
      inicio += arco;
    }
  }

  @override
  bool shouldRepaint(covariant _DonaPainter old) =>
      old.areas != areas || old.seleccion != seleccion;
}

class BarrasCompras extends StatelessWidget {
  final List<Map<String, dynamic>> meses;
  final int seleccionado;
  final ValueChanged<int> onSelected;
  const BarrasCompras({
    super.key,
    required this.meses,
    required this.seleccionado,
    required this.onSelected,
  });
  @override
  Widget build(BuildContext context) {
    final maximo = meses.fold<double>(
      0,
      (s, m) => math.max(s, (m['importe'] as num).toDouble()),
    );
    return SizedBox(
      height: 164,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final m in meses.indexed)
            Expanded(
              child: Semantics(
                button: true,
                selected: seleccionado == m.$1,
                label:
                    '${m.$2['mes']}: ${solesDashboard(m.$2['importe'])}${numeroDashboard(m.$2['sin_costo']) > 0 ? ', valoración parcial' : ''}',
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onSelected(m.$1),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 4,
                    ),
                    child: Column(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              widthFactor: .8,
                              heightFactor: maximo == 0
                                  ? 0
                                  : (m.$2['importe'] as num).toDouble() /
                                        maximo,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: seleccionado == m.$1
                                        ? [
                                            const Color(0xFF4F81BB),
                                            AppColors.jefaturaColor,
                                          ]
                                        : [
                                            const Color(0xFFD0DFF1),
                                            const Color(0xFF8FABCD),
                                          ],
                                  ),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(8),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          const [
                            'Ene',
                            'Feb',
                            'Mar',
                            'Abr',
                            'May',
                            'Jun',
                            'Jul',
                            'Ago',
                            'Sep',
                            'Oct',
                            'Nov',
                            'Dic',
                          ][DateTime.parse('${m.$2['mes']}').month - 1],
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: seleccionado == m.$1
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
