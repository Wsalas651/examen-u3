import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../data/repositories/fichas_repository.dart';
import 'fichas_listado_view.dart';

/// Historial personal, sin botones de registro ni acciones de preparación.
class HistorialFarmaciaView extends StatefulWidget {
  final FichasRepository? registradas, atendidas;
  const HistorialFarmaciaView({super.key, this.registradas, this.atendidas});
  @override
  State<HistorialFarmaciaView> createState() => _HistorialFarmaciaState();
}

class _HistorialFarmaciaState extends State<HistorialFarmaciaView> {
  int _pestana = 0;
  late final _registradas =
      widget.registradas ?? FichasRepository(historialFarmacia: 'REGISTRADAS');
  late final _atendidas =
      widget.atendidas ?? FichasRepository(historialFarmacia: 'ATENDIDAS');

  Widget _cabecera() => CuadriculaPanel(
    esResumen: true,
    children: [
      for (final p in [
        (0, 'Registradas por mí', Icons.post_add_rounded),
        (1, 'Atendidas por mí', Icons.fact_check_outlined),
      ])
        Semantics(
          selected: _pestana == p.$1,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _pestana == p.$1
                  ? AppColors.farmaciaColor
                  : AppColors.farmaciaColor.withValues(alpha: .08),
              foregroundColor: _pestana == p.$1
                  ? Colors.white
                  : AppColors.farmaciaColor,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            ),
            onPressed: () => setState(() => _pestana = p.$1),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(p.$3),
                const SizedBox(height: 8),
                Text(p.$2, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => IndexedStack(
    index: _pestana,
    children: [
      FichasListadoView(
        key: const ValueKey('historial-registradas'),
        repositorio: _registradas,
        soloLectura: true,
        titulo: 'Mi historial de fichas',
        cabecera: _cabecera(),
      ),
      FichasListadoView(
        key: const ValueKey('historial-atendidas'),
        repositorio: _atendidas,
        soloLectura: true,
        titulo: 'Mi historial de fichas',
        cabecera: _cabecera(),
      ),
    ],
  );
}
