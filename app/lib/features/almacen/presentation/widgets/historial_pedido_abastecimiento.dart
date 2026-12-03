import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/utils/fecha_peru.dart';

/// Solo eventos auditados del pedido. Nunca reconstruye acciones no registradas.
class HistorialPedidoAbastecimiento extends StatefulWidget {
  final String pedidoId;
  final int revision;
  final Color color;
  const HistorialPedidoAbastecimiento({
    super.key,
    required this.pedidoId,
    required this.revision,
    required this.color,
  });
  @override
  State<HistorialPedidoAbastecimiento> createState() => _HistorialPedidoState();
}

class _HistorialPedidoState extends State<HistorialPedidoAbastecimiento> {
  List<Map<String, dynamic>>? _eventos;
  bool _cargando = true;
  String? _error;
  int _consulta = 0;
  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant HistorialPedidoAbastecimiento oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pedidoId != widget.pedidoId ||
        oldWidget.revision != widget.revision) {
      if (oldWidget.pedidoId != widget.pedidoId) _eventos = null;
      _cargar();
    }
  }

  Future<void> _cargar() async {
    final revision = ++_consulta;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final datos = await Supabase.instance.client.rpc(
        'historial_pedido_abastecimiento',
        params: {'p_pedido_id': widget.pedidoId},
      );
      if (!mounted || revision != _consulta) return;
      setState(() {
        _eventos = (datos as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _cargando = false;
      });
    } catch (_) {
      if (mounted && revision == _consulta) {
        setState(() {
          _error = 'No se pudo consultar la trazabilidad. Reintentar';
          _cargando = false;
        });
      }
    }
  }

  String _fecha(Object? valor) {
    final fecha = FechaPeru.interpretar(valor);
    if (fecha == null) return 'Fecha no disponible';
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(fecha.day)}/${dos(fecha.month)}/${fecha.year} · ${dos(fecha.hour)}:${dos(fecha.minute)}';
  }

  String _titulo(String evento) => switch (evento) {
    'CREACION_PEDIDO' => 'Pedido registrado',
    'TOMA_PEDIDO' => 'Preparación iniciada',
    'CANCELACION_PEDIDO' => 'Pedido cancelado',
    'RECHAZO_PEDIDO' => 'Solicitud rechazada',
    'DESPACHO_PEDIDO' => 'Despacho confirmado',
    'RECEPCION_PEDIDO' => 'Recepción completada',
    'SALIDA_A_TRANSITO' => 'Salida de Almacén',
    'RECEPCION_LOTE_FARMACIA' => 'Lote recibido en Farmacia',
    'DEVOLUCION_EN_RECEPCION' => 'Unidades devueltas a Almacén',
    'SECCIONES_PEDIDO' => 'Productos organizados',
    'PEDIDO_EN_PREPARACION' => 'Preparación iniciada',
    'PEDIDO_LISTO' => 'Pedido listo',
    'PEDIDO_COMPLETADO' => 'Recepción completada',
    'PEDIDO_CANCELADO' => 'Pedido cancelado',
    'PEDIDO_RECHAZADO' => 'Solicitud rechazada',
    'DIFERENCIA_REPORTAR' => 'Diferencia reportada',
    'DIFERENCIA_RESOLVER' => 'Diferencia resuelta',
    'DIFERENCIA_RECHAZAR' => 'Reporte rechazado',
    'DIFERENCIA_CANCELAR' => 'Reporte cancelado',
    'DIFERENCIA_CONFIRMAR' => 'Corrección confirmada',
    'DIFERENCIA_DEVOLVER_PROPUESTA' => 'Propuesta devuelta para revisión',
    'CONCILIACION_LOTE' => 'Lote conciliado',
    _ => evento.toLowerCase().replaceAll('_', ' '),
  };
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_cargando && _eventos == null)
        Padding(
          padding: const EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator(color: widget.color)),
        ),
      if (_error != null)
        TextButton.icon(
          onPressed: _cargando ? null : _cargar,
          icon: const Icon(Icons.sync_problem_rounded),
          label: Text(_error!),
          style: TextButton.styleFrom(foregroundColor: widget.color),
        ),
      if (!_cargando && _error == null && (_eventos?.isEmpty ?? true))
        const Text('Este pedido no tiene eventos de auditoría disponibles.'),
      for (var i = 0; i < (_eventos?.length ?? 0); i++) ...[
        if (i > 0) const Divider(height: 16, color: Color(0xFFE2E8F0)),
        _evento(_eventos![i]),
      ],
    ],
  );

  Widget _chip(String texto, Color tinta, Color fondo) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: fondo,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      texto,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tinta),
    ),
  );

  Widget _evento(Map<String, dynamic> evento) {
    final codigo = evento['evento'] as String;
    final esReintegro = codigo.contains('DEVOLUC') || codigo.contains('CANCEL');
    final esRechazo = codigo.contains('RECHAZ');
    final esRecepcion =
        !esReintegro &&
        (codigo.contains('RECEPCION') || codigo.contains('COMPLETADO'));
    final color = esReintegro || esRechazo
        ? const Color(0xFFB3261E)
        : esRecepcion
        ? const Color(0xFF1B5E20)
        : widget.color;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            shape: BoxShape.circle,
          ),
          child: Icon(
            esReintegro
                ? Icons.replay_circle_filled_rounded
                : esRechazo
                ? Icons.block_rounded
                : esRecepcion
                ? Icons.check_circle_rounded
                : Icons.history_edu_rounded,
            size: 16,
            color: color,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    _titulo(codigo),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: color,
                    ),
                  ),
                  Text(
                    _fecha(evento['fecha']),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  _chip(
                    evento['usuario'] as String? ?? 'Usuario no disponible',
                    const Color(0xFF334155),
                    const Color(0xFFF1F5F9),
                  ),
                  if (evento['lote'] != null)
                    _chip(
                      'Lote ${evento['lote']}',
                      const Color(0xFF1B5E20),
                      const Color(0xFFE8F5E9),
                    ),
                  if (evento['cantidad'] != null)
                    _chip(
                      '${evento['cantidad']} und.',
                      widget.color,
                      widget.color.withValues(alpha: .08),
                    ),
                ],
              ),
              if ((evento['descripcion'] as String? ?? '').isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  evento['descripcion'] as String,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: Color(0xFF1E293B),
                  ),
                ),
              ],
              if ((evento['motivo'] as String? ?? '').isNotEmpty &&
                  evento['motivo'] != evento['descripcion']) ...[
                const SizedBox(height: 4),
                Text(
                  'Motivo: ${evento['motivo']}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: Color(0xFF1E293B),
                  ),
                ),
              ],
              if (evento['producto'] != null) ...[
                const SizedBox(height: 4),
                Text(
                  evento['producto'] as String,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: Color(0xFF1E293B),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
