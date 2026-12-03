import 'opcion_multiple.dart';
import 'package:flutter/material.dart';
import 'diseno_adaptable.dart';
import 'menu_modulos.dart';

/// El diálogo posee el controlador hasta desmontarse, incluida su animación de salida.
class DialogoMotivoPedido extends StatefulWidget {
  final String titulo, mensaje, accion;
  final String? confirmacionObligatoria;
  final Color color;
  final List<String> opciones;
  final String? Function(String) validar;

  /// Devuelve un mensaje si falla; null confirma la operación.
  final Future<String?> Function(String)? ejecutar;
  const DialogoMotivoPedido({
    super.key,
    required this.titulo,
    required this.mensaje,
    required this.accion,
    required this.color,
    required this.validar,
    this.opciones = const [],
    this.confirmacionObligatoria,
    this.ejecutar,
  });
  @override
  State<DialogoMotivoPedido> createState() => _DialogoMotivoPedidoState();
}

class _DialogoMotivoPedidoState extends State<DialogoMotivoPedido> {
  final _detalle = TextEditingController();
  late String _motivo;
  String? _error;
  bool _guardando = false;
  bool _confirmado = false;
  @override
  void initState() {
    super.initState();
    _motivo = widget.opciones.firstOrNull ?? '';
  }

  @override
  void dispose() {
    _detalle.dispose();
    super.dispose();
  }

  Future<void> _confirmar() async {
    if (_guardando) return;
    final motivo = widget.opciones.isEmpty || _motivo == 'Otro motivo'
        ? _detalle.text.trim()
        : _motivo;
    if (widget.confirmacionObligatoria != null && !_confirmado) {
      setState(
        () => _error =
            'Confirma primero la existencia física de todos los productos.',
      );
      return;
    }
    final error = widget.validar(motivo);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    FocusScope.of(context).unfocus();
    if (widget.ejecutar == null) {
      Navigator.pop(context, motivo);
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final fallo = await widget.ejecutar!(motivo);
      if (!mounted) return;
      if (fallo == null) {
        Navigator.pop(context, motivo);
      } else {
        setState(() {
          _guardando = false;
          _error = fallo;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error =
            'No se pudo completar la acción. Revisa la conexión e intenta nuevamente.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pastel = Color.alphaBlend(
      widget.color.withValues(alpha: .10),
      Colors.white,
    );
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: Theme.of(context).colorScheme.copyWith(
          primary: widget.color,
          onPrimary: Colors.white,
          secondary: widget.color,
          secondaryContainer: pastel,
          onSecondaryContainer: widget.color,
        ),
      ),
      child: PopScope(
        canPop: !_guardando,
        child: AlertaAdaptable(
          title: CabeceraMenu(
            titulo: widget.titulo,
            icono: Icons.cancel_outlined,
            color: widget.color,
          ),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.mensaje),
              const SizedBox(height: 16),
              if (widget.opciones.isNotEmpty) ...[
                const Text(
                  'Selecciona el motivo',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.opciones
                      .map(
                        (opcion) => ChoiceChip(
                          label: Text(opcion),
                          selected: opcion == _motivo,
                          selectedColor: pastel,
                          checkmarkColor: widget.color,
                          onSelected: _guardando
                              ? null
                              : (_) => setState(() {
                                  _motivo = opcion;
                                  _error = null;
                                }),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 14),
              ],
              if (widget.opciones.isEmpty || _motivo == 'Otro motivo')
                TextField(
                  controller: _detalle,
                  enabled: !_guardando,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 500,
                  decoration: InputDecoration(
                    labelText: 'Motivo obligatorio',
                    filled: true,
                    fillColor: pastel,
                    prefixIcon: Icon(
                      Icons.edit_note_rounded,
                      color: widget.color,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              if (widget.confirmacionObligatoria != null) ...[
                const SizedBox(height: 12),
                OpcionMultiple(
                  titulo: widget.confirmacionObligatoria,
                  color: widget.color,
                  compacta: true,
                  seleccionada: _confirmado,
                  onChanged: _guardando
                      ? null
                      : (v) => setState(() {
                          _confirmado = v ?? false;
                          _error = null;
                        }),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: pastel,
                foregroundColor: widget.color,
              ),
              onPressed: _guardando ? null : () => Navigator.pop(context),
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('Volver'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: widget.color,
                foregroundColor: Colors.white,
              ),
              onPressed: _guardando ? null : _confirmar,
              icon: _guardando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.cancel_outlined),
              label: Text(widget.accion),
            ),
          ],
        ),
      ),
    );
  }
}
