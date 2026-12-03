import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/tema_pedidos.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../../../core/widgets/mensajes_app.dart';
import '../../../../core/widgets/selector_catalogo.dart';
import '../../../fichas/data/repositories/fichas_repository.dart';
import '../../data/repositories/ingresos_repository.dart';
import '../../domain/solicitud_id.dart';
import 'kardex_presentacion.dart';

class EditarLoteKardex extends StatefulWidget {
  final Map<String, dynamic> ingreso;
  final IngresosRepository repo;
  const EditarLoteKardex({
    super.key,
    required this.ingreso,
    required this.repo,
  });
  @override
  State<EditarLoteKardex> createState() => _EditarLoteState();
}

class _EditarLoteState extends State<EditarLoteKardex> {
  final _form = GlobalKey<FormState>();
  late final _numero = TextEditingController(text: '${r['numero_lote']}');
  late final _costo = TextEditingController(
    text: r['precio_compra']?.toString() ?? '',
  );
  late final _cantidad = TextEditingController(
    text: r['cantidad_registrada']?.toString() ?? '',
  );
  final _motivo = TextEditingController();
  final _base = TextEditingController();
  int? get _baseVerificada =>
      (r['cantidad_registrada'] as num?)?.toInt() ??
      int.tryParse(_base.text.trim());
  late DateTime _vence = DateTime.parse('${r['fecha_vencimiento']}');
  String _ubicacion = 'ALMACEN', _operacion = generarSolicitudId();
  String? _firma, _error;
  bool _guardando = false;
  static const _color = AppColors.almacenColor;
  Map<String, dynamic> get r => widget.ingreso;
  int? get _total => int.tryParse(_cantidad.text.trim());
  int get _delta => _baseVerificada == null
      ? 0
      : (_total ?? _baseVerificada!) - _baseVerificada!;
  double? get _compra =>
      double.tryParse(_costo.text.trim().replaceAll(',', '.'));
  @override
  void dispose() {
    _numero.dispose();
    _costo.dispose();
    _cantidad.dispose();
    _motivo.dispose();
    _base.dispose();
    super.dispose();
  }

  Future<void> _fecha() async {
    final elegida = await showDatePicker(
      context: context,
      locale: const Locale('es'),
      initialDate: _vence,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (elegida != null && mounted) setState(() => _vence = elegida);
  }

  Future<void> _confirmar() async {
    if (_guardando || !_form.currentState!.validate()) return;
    final ubicacion = _delta > 0 ? 'ALMACEN' : _ubicacion;
    if (_delta < 0 &&
        enteroKardex(r[ubicacion == 'ALMACEN' ? 'almacen' : 'farmacia']) <
            -_delta) {
      setState(
        () => _error =
            'Stock insuficiente en la ubicación verificada. No se descontará de las áreas ni del tránsito.',
      );
      return;
    }
    final datos = <String, dynamic>{
      'p_lote_id': r['id'],
      'p_numero': _numero.text.trim().toUpperCase(),
      'p_vencimiento':
          '${_vence.year.toString().padLeft(4, '0')}-${_vence.month.toString().padLeft(2, '0')}-${_vence.day.toString().padLeft(2, '0')}',
      'p_compra': _compra,
      'p_total': _total,
      'p_cantidad_base': r['cantidad_registrada'] == null
          ? _baseVerificada
          : null,
      'p_ubicacion': ubicacion,
      'p_motivo': _motivo.text.trim(),
      'p_version': r['version'],
    };
    setState(() => _guardando = true);
    final aprobado = await MensajesApp.confirmar(
      context,
      titulo: '¿Confirmar cambios del lote?',
      accion: 'Confirmar cambios',
      colorModulo: _color,
      mensaje:
          'Número: ${r['numero_lote']} → ${datos['p_numero']}\n'
          'Vencimiento: ${fechaKardex(r['fecha_vencimiento'])} → ${fechaKardex(datos['p_vencimiento'])}\n'
          'Precio de compra: ${importeKardex(r['precio_compra'])} → ${importeKardex(_compra)}\n'
          'Cantidad ingresada: ${_baseVerificada ?? 'Por conciliar'} → ${datos['p_total'] ?? 'Sin cambios'}\n'
          '${_delta == 0 ? 'Las cantidades de stock no cambian.' : 'Ajuste en $ubicacion: ${_delta > 0 ? '+' : ''}$_delta und.'}\n\n'
          'Justificación: ${_motivo.text.trim()}\n\nSe conserva el ingreso original. El cambio y tu usuario quedarán en auditoría.',
    );
    if (!mounted) return;
    if (!aprobado) {
      setState(() => _guardando = false);
      return;
    }
    final firma = jsonEncode(datos);
    if (_firma != firma) {
      _firma = firma;
      _operacion = generarSolicitudId();
    }
    try {
      await widget.repo.editarLote({...datos, 'p_operacion_id': _operacion});
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = FichasRepository.mensajeError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: TemaPedidos.aplicar(context, 'ALMACEN'),
    child: PopScope(
      canPop: !_guardando,
      child: AlertaAdaptable(
        title: const CabeceraMenu(
          titulo: 'Editar lote',
          icono: Icons.edit_outlined,
          color: _color,
        ),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _numero,
                enabled: !_guardando,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Número de lote',
                  prefixIcon: Icon(Icons.confirmation_number_outlined),
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Indica el número de lote.'
                    : null,
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: _guardando ? null : _fecha,
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  'Vencimiento: ${fechaKardex(_vence.toIso8601String())}',
                ),
              ),
              const SizedBox(height: 14),
              if (r['cantidad_registrada'] == null) ...[
                TextFormField(
                  controller: _base,
                  enabled: !_guardando,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Ingreso original según documento',
                    prefixIcon: Icon(Icons.receipt_long_outlined),
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (_) =>
                      _baseVerificada == null ||
                          _baseVerificada! <= 0 ||
                          _baseVerificada! > 2147483647
                      ? 'Indica la cantidad original verificada.'
                      : null,
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _cantidad,
                enabled: !_guardando,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Cantidad total ingresada',
                  prefixIcon: Icon(Icons.inventory_2_outlined),
                ),
                validator: (_) =>
                    (_total == null || _total! < 0 || _total! > 2147483647)
                    ? 'Indica una cantidad entera válida.'
                    : null,
              ),
              const SizedBox(height: 8),
              Text(
                r['cantidad_registrada'] == null
                    ? 'Este lote antiguo no conserva la cantidad de ingreso. Verifica el documento, indica el ingreso original y el total correcto. Solo se ajustará la diferencia; la conciliación quedará auditada.'
                    : 'Corrige el total ingresado, no las existencias actuales. Solo se ajustará la diferencia.',
                style: const TextStyle(fontSize: 12),
              ),
              if (_delta < 0) ...[
                const SizedBox(height: 14),
                SelectorCatalogo(
                  value: _ubicacion,
                  decoration: const InputDecoration(
                    labelText: 'Ubicación físicamente verificada',
                    prefixIcon: Icon(Icons.place_outlined),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'ALMACEN', child: Text('Almacén')),
                    DropdownMenuItem(
                      value: 'FARMACIA',
                      child: Text('Farmacia'),
                    ),
                  ],
                  onChanged: _guardando
                      ? null
                      : (v) => setState(() => _ubicacion = v!),
                ),
              ],
              const SizedBox(height: 14),
              TextFormField(
                controller: _costo,
                enabled: !_guardando,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Precio de compra por unidad (S/)',
                  prefixIcon: Icon(Icons.shopping_bag_outlined),
                ),
                validator: (_) => _costo.text.trim().isEmpty
                    ? null
                    : _compra == null ||
                          !_compra!.isFinite ||
                          _compra! < 0 ||
                          _compra! > 99999999.99
                    ? 'Ingresa un precio válido.'
                    : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _motivo,
                enabled: !_guardando,
                minLines: 2,
                maxLines: null,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'Justificación obligatoria',
                  prefixIcon: Icon(Icons.edit_note_rounded),
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Explica por qué se realiza el cambio.'
                    : null,
              ),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: AppColors.error)),
            ],
          ),
        ),
        actions: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                    ),
                    onPressed: _guardando
                        ? null
                        : () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text('Cancelar', textAlign: TextAlign.center),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                    ),
                    onPressed: _guardando ? null : _confirmar,
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: Text(
                      _guardando ? 'Guardando…' : 'Revisar cambios',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
