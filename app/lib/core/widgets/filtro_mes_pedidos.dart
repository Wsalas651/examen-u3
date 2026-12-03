import 'package:flutter/material.dart';
import '../utils/periodo_pedidos.dart';
import 'diseno_adaptable.dart';
import 'selector_catalogo.dart';

class FiltroMesPedidos extends StatelessWidget {
  final DateTime? inicio, fin;
  final Color color;
  final bool habilitado;
  final Future<List<DateTime>> Function() cargarMeses;
  final void Function(DateTime? inicio, DateTime? fin) onCambio;
  const FiltroMesPedidos({
    super.key,
    required this.inicio,
    required this.fin,
    required this.color,
    required this.cargarMeses,
    required this.onCambio,
    this.habilitado = true,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Período: ${PeriodoPedidos.etiqueta(inicio, fin)}',
    icon: Icon(
      PeriodoPedidos.esMesCompleto(inicio, fin)
          ? Icons.calendar_month_outlined
          : Icons.date_range_outlined,
    ),
    onPressed: !habilitado
        ? null
        : () async {
            final seleccion = await showDialog<_PeriodoElegido>(
              context: context,
              builder: (_) => _ElegirMes(
                inicio: inicio,
                fin: fin,
                color: color,
                cargarMeses: cargarMeses,
              ),
            );
            if (seleccion != null && context.mounted) {
              onCambio(seleccion.inicio, seleccion.fin);
            }
          },
  );
}

class _PeriodoElegido {
  final DateTime? inicio, fin;
  const _PeriodoElegido(this.inicio, this.fin);
}

class _ElegirMes extends StatefulWidget {
  final DateTime? inicio, fin;
  final Color color;
  final Future<List<DateTime>> Function() cargarMeses;
  const _ElegirMes({
    required this.inicio,
    required this.fin,
    required this.color,
    required this.cargarMeses,
  });
  @override
  State<_ElegirMes> createState() => _ElegirMesState();
}

class _ElegirMesState extends State<_ElegirMes> {
  bool _cargando = true;
  String? _error;
  List<DateTime> _meses = [];
  late String _elegido;
  @override
  void initState() {
    super.initState();
    _elegido = widget.inicio == null && widget.fin == null
        ? PeriodoPedidos.fechaSql(PeriodoPedidos.mesActual)
        : PeriodoPedidos.esMesCompleto(widget.inicio, widget.fin)
        ? PeriodoPedidos.fechaSql(widget.inicio!)
        : 'PERSONALIZADO';
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final disponibles = await widget.cargarMeses();
      final mapa = <String, DateTime>{};
      for (final fecha in [
        PeriodoPedidos.mesActual,
        ...disponibles,
        if (PeriodoPedidos.esMesCompleto(widget.inicio, widget.fin))
          widget.inicio!,
      ]) {
        final mes = PeriodoPedidos.inicioMes(fecha);
        mapa[PeriodoPedidos.fechaSql(mes)] = mes;
      }
      final meses = mapa.values.toList()..sort((a, b) => b.compareTo(a));
      if (mounted) {
        setState(() {
          _meses = meses;
          _cargando = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'No se pudieron consultar los meses disponibles.';
          _cargando = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(
      colorScheme: Theme.of(
        context,
      ).colorScheme.copyWith(primary: widget.color, onPrimary: Colors.white),
    ),
    child: AlertaAdaptable(
      title: Row(
        children: [
          Icon(Icons.calendar_month_outlined, color: widget.color),
          const SizedBox(width: 10),
          const Expanded(child: Text('¿Qué mes deseas consultar?')),
        ],
      ),
      content: _cargando
          ? Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: CircularProgressIndicator(color: widget.color),
              ),
            )
          : _error != null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: _cargar,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Reintentar'),
                  style: TextButton.styleFrom(foregroundColor: widget.color),
                ),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SelectorCatalogo(
                  value: _elegido,
                  mostrarBorde: true,
                  decoration: const InputDecoration(
                    labelText: 'Mes y año',
                    prefixIcon: Icon(Icons.event_outlined),
                  ),
                  items: [
                    if (_elegido == 'PERSONALIZADO')
                      const DropdownMenuItem(
                        value: 'PERSONALIZADO',
                        enabled: false,
                        child: Text('Rango personalizado'),
                      ),
                    for (final mes in _meses)
                      DropdownMenuItem(
                        value: PeriodoPedidos.fechaSql(mes),
                        child: Text(PeriodoPedidos.nombreMes(mes)),
                      ),
                  ],
                  onChanged: (valor) {
                    if (valor != null) setState(() => _elegido = valor);
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  _elegido == 'PERSONALIZADO'
                      ? 'Se conservará el rango que indicaste en Inicio y Fin.'
                      : 'Incluye pendientes de ${PeriodoPedidos.nombreMes(DateTime(DateTime.parse(_elegido).year, DateTime.parse(_elegido).month - 1))}. Puedes ajustar un rango específico con Inicio y Fin.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          style: OutlinedButton.styleFrom(
            foregroundColor: widget.color,
            backgroundColor: widget.color.withValues(alpha: .08),
            side: BorderSide(color: widget.color.withValues(alpha: .30)),
          ),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _cargando || _error != null || _elegido == 'PERSONALIZADO'
              ? null
              : () {
                  final fecha = DateTime.parse(_elegido);
                  Navigator.of(
                    context,
                  ).pop(_PeriodoElegido(fecha, PeriodoPedidos.finMes(fecha)));
                },
          style: FilledButton.styleFrom(
            backgroundColor: widget.color,
            foregroundColor: Colors.white,
          ),
          icon: const Icon(Icons.check_rounded),
          label: const Text('Aplicar'),
        ),
      ],
    ),
  );
}
