import '../../../../core/widgets/opcion_multiple.dart';
import '../../../../core/widgets/selector_catalogo.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/tema_area.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/mensajes_app.dart';
import '../../../administracion/presentation/widgets/catalogo_estilo.dart';
import '../../domain/entities/ficha_catalogo_entities.dart';

/// Resultado de aplicar un kit a la ficha (HU-005).
class SeleccionKitResultado {
  final KitDisponibleFicha kit;
  final bool conservarExistentes;
  final bool confirmarFaltante;

  const SeleccionKitResultado({
    required this.kit,
    required this.conservarExistentes,
    required this.confirmarFaltante,
  });
}

/// Selección de kit para el pedido actual (HU-005 / RF-005).
class SelectorKitFichaDialog extends StatefulWidget {
  final List<KitDisponibleFicha> kitsDisponibles;
  final String areaNombre;
  final bool fichaYaTieneItems;
  final String? kitSeleccionadoId;
  final TemaArea tema;

  const SelectorKitFichaDialog({
    super.key,
    required this.kitsDisponibles,
    required this.areaNombre,
    required this.fichaYaTieneItems,
    this.kitSeleccionadoId,
    required this.tema,
  });

  @override
  State<SelectorKitFichaDialog> createState() => _SelectorKitFichaDialogState();
}

class _SelectorKitFichaDialogState extends State<SelectorKitFichaDialog> {
  KitDisponibleFicha? _seleccionado;
  bool _conservarExistentes = true;
  bool _confirmarFaltante = false;

  @override
  void initState() {
    super.initState();
    if (widget.kitsDisponibles.isNotEmpty) {
      _seleccionado =
          widget.kitsDisponibles
              .where((kit) => kit.id == widget.kitSeleccionadoId)
              .firstOrNull ??
          widget.kitsDisponibles.first;
    }
  }

  Future<void> _aplicar() async {
    final kit = _seleccionado;
    if (kit == null) return;
    if (!kit.tieneStockCompleto && !_confirmarFaltante) {
      MensajesApp.mostrar(
        context,
        'Este kit tiene ítems con stock insuficiente en Farmacia. Marca la casilla de confirmación para seleccionarlo. Después podrás personalizar este pedido.',
        tipo: TipoMensaje.advertencia,
      );
      return;
    }
    if (widget.fichaYaTieneItems && !_conservarExistentes) {
      final confirmado = await MensajesApp.confirmar(
        context,
        titulo: 'Reemplazar productos',
        mensaje:
            'Los productos actuales del pedido se reemplazarán por los de «${kit.nombre}». La plantilla original no cambia.',
        accion: 'Reemplazar',
      );
      if (!confirmado || !mounted) return;
    }
    Navigator.of(context).pop(
      SeleccionKitResultado(
        kit: kit,
        conservarExistentes: widget.fichaYaTieneItems
            ? _conservarExistentes
            : false,
        confirmarFaltante: _confirmarFaltante,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kit = _seleccionado;
    return Theme(
      data: CatalogoEstilo.tema(context, area: widget.tema),
      child: AlertaAdaptable(
        title: Text('Seleccionar kit de ${widget.areaNombre}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MensajesApp.nota(
              'Selecciona un kit para pedir sus productos juntos. '
              'Si necesitas cambios, podrás personalizar solo este pedido. El kit original se conserva.',
              tipo: TipoMensaje.informacion,
            ),
            const SizedBox(height: 12),
            if (widget.kitsDisponibles.isEmpty)
              MensajesApp.nota(
                'No hay kits activos configurados para el área ${widget.areaNombre}.',
                tipo: TipoMensaje.advertencia,
              )
            else ...[
              SelectorCatalogo(
                value: kit?.id,
                decoration: const InputDecoration(
                  labelText: 'Kit activo del área',
                  prefixIcon: Icon(Icons.medical_services_rounded),
                ),
                items: widget.kitsDisponibles
                    .map(
                      (k) => DropdownMenuItem<String>(
                        value: k.id,
                        child: Text(
                          '${k.nombre} (${k.items.length} ítem(s))'
                          '${k.tieneStockCompleto ? " · Stock completo" : " · Con faltante en Farmacia"}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (id) {
                  if (id == null) return;
                  final encontrado = widget.kitsDisponibles.firstWhere(
                    (k) => k.id == id,
                  );
                  setState(() {
                    _seleccionado = encontrado;
                    _confirmarFaltante = false;
                  });
                },
              ),
              if (kit != null) ...[
                if (kit.descripcion != null &&
                    kit.descripcion!.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    kit.descripcion!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF64646D),
                    ),
                  ),
                ],
                if (kit.items.any((i) => !i.activo)) ...[
                  const SizedBox(height: 12),
                  MensajesApp.nota(
                    'No se incluirán por estar deshabilitados: '
                    '${kit.items.where((i) => !i.activo).map((i) => i.nombreComercial).join(', ')}. '
                    'También se indicarán en la confirmación final.',
                    tipo: TipoMensaje.advertencia,
                  ),
                ],
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E2EA)),
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: kit.items.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, color: Color(0xFFEEEEF2)),
                      itemBuilder: (context, index) {
                        final item = kit.items[index];
                        final ok = item.tieneStockSuficiente;
                        return ListTile(
                          dense: true,
                          leading: Icon(
                            item.categoria == 'DISPOSITIVO_MEDICO'
                                ? Icons.healing_rounded
                                : Icons.medication_rounded,
                            color: ok
                                ? const Color(0xFF2E7D32)
                                : const Color(0xFFC62828),
                          ),
                          title: Text(
                            item.nombreComercial,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${item.presentacion ?? item.unidad} · '
                            'Stock en Farmacia: ${item.farmaciaDisponible}',
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  (ok
                                          ? const Color(0xFF2E7D32)
                                          : const Color(0xFFC62828))
                                      .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Cant. kit: ${item.cantidad}',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                                color: ok
                                    ? const Color(0xFF2E7D32)
                                    : const Color(0xFFC62828),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (!kit.tieneStockCompleto) ...[
                  const SizedBox(height: 10),
                  MensajesApp.nota(
                    'Atención: ${kit.itemsConFaltante.length} ítem(s) del kit superan el stock actual en Farmacia. '
                    'Puedes ajustar sus cantidades en la ficha o confirmar la solicitud con faltante.',
                    tipo: TipoMensaje.advertencia,
                  ),
                  OpcionMultiple(
                    seleccionada: _confirmarFaltante,
                    onChanged: (v) =>
                        setState(() => _confirmarFaltante = v ?? false),
                    tituloWidget: const Text(
                      'Seleccionar kit aun con stock parcial en Farmacia',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    compacta: true,
                  ),
                ],
                if (widget.fichaYaTieneItems) ...[
                  const SizedBox(height: 8),
                  OpcionMultiple(
                    seleccionada: _conservarExistentes,
                    onChanged: (v) =>
                        setState(() => _conservarExistentes = v ?? true),
                    tituloWidget: const Text(
                      'Mantener los productos del pedido actual',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    compacta: true,
                  ),
                ],
              ],
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: kit == null ? null : _aplicar,
            icon: const Icon(Icons.check_rounded),
            label: const Text('Seleccionar kit'),
          ),
        ],
      ),
    );
  }
}
