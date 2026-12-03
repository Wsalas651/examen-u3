import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Misma presentación de producto y cantidad en fichas y plantillas de kits.
class ProductoEditable extends StatelessWidget {
  final String nombre;
  final String? presentacion, laboratorio;
  final Color color;
  final Widget? opciones, informacion, control;
  const ProductoEditable({
    super.key,
    required this.nombre,
    required this.color,
    this.presentacion,
    this.laboratorio,
    this.opciones,
    this.informacion,
    this.control,
  });
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: .18)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    nombre,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                  if (presentacion?.trim().isNotEmpty == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        presentacion!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF626675),
                        ),
                      ),
                    ),
                  if (laboratorio?.trim().isNotEmpty == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        laboratorio!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF626675),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (opciones != null) ...[const SizedBox(width: 8), opciones!],
          ],
        ),
        if (informacion != null) ...[const SizedBox(height: 10), informacion!],
        if (control != null) ...[const SizedBox(height: 12), control!],
      ],
    ),
  );
}

class CantidadProducto extends StatefulWidget {
  final int cantidad, maximo, minimo;
  final String etiqueta;
  final Color color;
  final bool habilitada;
  final ValueChanged<int> onChanged;
  const CantidadProducto({
    super.key,
    required this.cantidad,
    required this.color,
    required this.onChanged,
    this.maximo = 999999999,
    this.minimo = 1,
    this.etiqueta = 'Cantidad',
    this.habilitada = true,
  });
  @override
  State<CantidadProducto> createState() => _CantidadProductoState();
}

class _CantidadProductoState extends State<CantidadProducto> {
  late final TextEditingController _texto;
  final _foco = FocusNode();
  @override
  void initState() {
    super.initState();
    _texto = TextEditingController(text: '${widget.cantidad}');
    _foco.addListener(_restaurar);
  }

  void _restaurar() {
    if (!_foco.hasFocus && _texto.text.isEmpty) {
      _texto.text = '${widget.cantidad}';
    }
  }

  @override
  void didUpdateWidget(covariant CantidadProducto old) {
    super.didUpdateWidget(old);
    if (old.cantidad != widget.cantidad &&
        _texto.text != '${widget.cantidad}') {
      _texto.text = '${widget.cantidad}';
    }
  }

  @override
  void dispose() {
    _foco.removeListener(_restaurar);
    _foco.dispose();
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton.filledTonal(
        tooltip: 'Disminuir cantidad',
        onPressed: !widget.habilitada || widget.cantidad <= widget.minimo
            ? null
            : () => widget.onChanged(widget.cantidad - 1),
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: widget.color,
          backgroundColor: widget.color.withValues(alpha: .10),
        ),
        icon: const Icon(Icons.remove_rounded),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: TextFormField(
          controller: _texto,
          focusNode: _foco,
          enabled: widget.habilitada,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(9),
            TextInputFormatter.withFunction((viejo, nuevo) {
              if (nuevo.text.isEmpty) return nuevo;
              final n = int.tryParse(nuevo.text);
              return n != null && n >= widget.minimo && n <= widget.maximo
                  ? nuevo
                  : viejo;
            }),
          ],
          decoration: InputDecoration(
            labelText: widget.etiqueta,
            filled: true,
            fillColor: widget.color.withValues(alpha: .06),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 14,
            ),
          ),
          validator: (v) => (int.tryParse(v ?? '') ?? -1) < widget.minimo
              ? 'Mínimo ${widget.minimo}'
              : null,
          onChanged: (v) {
            final n = int.tryParse(v);
            if (n != null && n >= widget.minimo && n <= widget.maximo) {
              widget.onChanged(n);
            }
          },
          onFieldSubmitted: (_) => _foco.unfocus(),
          onTapOutside: (_) => _foco.unfocus(),
        ),
      ),
      const SizedBox(width: 8),
      IconButton.filled(
        tooltip: 'Aumentar cantidad',
        onPressed: !widget.habilitada || widget.cantidad >= widget.maximo
            ? null
            : () => widget.onChanged(widget.cantidad + 1),
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: Colors.white,
          backgroundColor: widget.color,
        ),
        icon: const Icon(Icons.add_rounded),
      ),
    ],
  );
}

class PestanasProductos extends StatelessWidget {
  final bool izquierda;
  final ValueChanged<bool> onChanged;
  final Color color;
  final String tituloIzquierda, tituloDerecha;
  final IconData iconoIzquierda, iconoDerecha;
  final bool habilitarIzquierda;
  final int? contadorIzquierda, contadorDerecha;
  const PestanasProductos({
    super.key,
    required this.izquierda,
    required this.onChanged,
    required this.color,
    this.tituloIzquierda = 'Medicamentos',
    this.tituloDerecha = 'Insumos y dispositivos',
    this.iconoIzquierda = Icons.medication_outlined,
    this.iconoDerecha = Icons.healing_outlined,
    this.habilitarIzquierda = true,
    this.contadorIzquierda,
    this.contadorDerecha,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limites) {
      Widget opcion(bool lado, String texto, IconData icono) {
        final activa = !lado || habilitarIzquierda;
        final marcada = izquierda == lado;
        final contador = lado ? contadorIzquierda : contadorDerecha;
        final boton = Semantics(
          selected: marcada,
          child: OutlinedButton.icon(
            onPressed: activa ? () => onChanged(lado) : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: color,
              backgroundColor: marcada
                  ? color.withValues(alpha: .10)
                  : Colors.white,
              minimumSize: const Size(48, 56),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              side: BorderSide(
                color: activa
                    ? color.withValues(alpha: marcada ? .5 : .18)
                    : const Color(0xFFE5E7EB),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: Icon(icono, size: 21),
            label: Text(
              texto,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        );
        if (contador == null) return boton;
        return Stack(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 10, left: 6),
              child: SizedBox(width: double.infinity, child: boton),
            ),
            Positioned(
              top: 0,
              left: 0,
              child: Semantics(
                label: '$contador productos en $texto',
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '$contador',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      }

      final a = opcion(true, tituloIzquierda, iconoIzquierda);
      final b = opcion(false, tituloDerecha, iconoDerecha);
      if (limites.maxWidth <
          260 * (MediaQuery.textScalerOf(context).scale(14) / 14)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [a, const SizedBox(height: 10), b],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: a),
            const SizedBox(width: 10),
            Expanded(child: b),
          ],
        ),
      );
    },
  );
}
