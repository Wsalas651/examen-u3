import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import '../utils/fecha_peru.dart';
import 'menu_modulos.dart';

/// Fechas civiles compartidas: elegir o quitar aplica el filtro inmediatamente.
class FiltrosFechaPedidos extends StatelessWidget {
  final DateTime? inicio, fin;
  final Color color;
  final bool habilitado;
  final ValueChanged<DateTime?> onInicio, onFin;
  final VoidCallback onLimpiar;

  const FiltrosFechaPedidos({
    super.key,
    required this.inicio,
    required this.fin,
    required this.color,
    required this.onInicio,
    required this.onFin,
    required this.onLimpiar,
    this.habilitado = true,
  });

  String _fecha(DateTime? fecha) => fecha == null
      ? 'Seleccionar'
      : '${fecha.day.toString().padLeft(2, '0')}/${fecha.month.toString().padLeft(2, '0')}/${fecha.year}';

  Future<void> _seleccionar(BuildContext context, bool esInicio) async {
    final primera = esInicio
        ? DateTime(1900)
        : DateUtils.dateOnly(inicio ?? DateTime(1900));
    final ultima = esInicio
        ? DateUtils.dateOnly(fin ?? DateTime(2100, 12, 31))
        : DateTime(2100, 12, 31);
    final actual =
        (esInicio ? inicio : fin) ?? FechaPeru.calendario(DateTime.now());
    final inicial = actual.isBefore(primera)
        ? primera
        : actual.isAfter(ultima)
        ? ultima
        : DateUtils.dateOnly(actual);
    final base = Theme.of(context);
    final fecha = await showDatePicker(
      context: context,
      initialDate: inicial,
      firstDate: primera,
      lastDate: ultima,
      helpText: esInicio
          ? 'Fecha de inicio del pedido'
          : 'Fecha de fin del pedido',
      cancelText: 'Cancelar',
      confirmText: 'Seleccionar',
      builder: (ctx, child) => Localizations.override(
        context: ctx,
        locale: const Locale('es'),
        delegates: GlobalMaterialLocalizations.delegates,
        child: Theme(
          data: base.copyWith(
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(foregroundColor: color),
            ),
            colorScheme: base.colorScheme.copyWith(
              primary: color,
              onPrimary: Colors.white,
              surfaceTint: Colors.transparent,
            ),
          ),
          child: child!,
        ),
      ),
    );
    if (fecha != null && context.mounted) (esInicio ? onInicio : onFin)(fecha);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CuadriculaPanel(
        esResumen: true,
        children: [_campo(context, true), _campo(context, false)],
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: habilitado ? onLimpiar : null,
        icon: const Icon(Icons.filter_alt_off_rounded),
        label: const Text('Limpiar filtros'),
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          backgroundColor: color.withValues(alpha: .08),
          side: BorderSide(color: color.withValues(alpha: .30)),
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    ],
  );

  Widget _campo(BuildContext context, bool esInicio) {
    final fecha = esInicio ? inicio : fin;
    final etiqueta = esInicio ? 'Fecha de inicio' : 'Fecha de fin';
    final tinta = habilitado ? color : const Color(0xFF94A3B8);
    final borde = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: tinta.withValues(alpha: .25)),
    );
    return Semantics(
      button: true,
      label: '$etiqueta: ${_fecha(fecha)}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey(esInicio ? 'filtro-fecha-inicio' : 'filtro-fecha-fin'),
          borderRadius: BorderRadius.circular(8),
          onTap: habilitado ? () => _seleccionar(context, esInicio) : null,
          child: InputDecorator(
            decoration: InputDecoration(
              enabled: habilitado,
              isDense: true,
              labelText: etiqueta,
              labelStyle: const TextStyle(
                color: Color(0xFF64748B),
                fontSize: 14,
              ),
              floatingLabelBehavior: FloatingLabelBehavior.always,
              floatingLabelStyle: const TextStyle(
                color: Color(0xFF64748B),
                fontSize: 14,
              ),
              filled: true,
              fillColor: tinta.withValues(alpha: .07),
              border: borde,
              enabledBorder: borde,
              disabledBorder: borde,
              focusedBorder: borde.copyWith(
                borderSide: BorderSide(color: tinta),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 12,
              ),
              prefixIcon: Icon(
                Icons.calendar_month_outlined,
                size: 18,
                color: tinta,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 28,
                minHeight: 40,
              ),
              suffixIconConstraints: const BoxConstraints(
                minWidth: 28,
                minHeight: 40,
              ),
              suffixIcon: fecha == null
                  ? const SizedBox(width: 28, height: 40)
                  : IconButton(
                      tooltip: 'Quitar ${etiqueta.toLowerCase()}',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 40,
                      ),
                      onPressed: habilitado
                          ? () => (esInicio ? onInicio : onFin)(null)
                          : null,
                      icon: Icon(Icons.close_rounded, size: 18, color: tinta),
                    ),
            ),
            child: Text(
              _fecha(fecha),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: Color(0xFF334155)),
            ),
          ),
        ),
      ),
    );
  }
}
