import '../../../../core/widgets/selector_catalogo.dart';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/tema_pedidos.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/mensajes_app.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../data/services/medicamento_ia_service.dart';
import '../../domain/entities/medicamento_entity.dart';
import '../../domain/entities/medicamento_extraccion_ia.dart';
import '../states/almacen_state.dart';
import '../viewmodels/almacen_viewmodel.dart';
import 'escaner_gtin_view.dart';
import '../widgets/opcion_guardado_galeria.dart';

/// Formulario de revisión editable y persistencia atómica para registrar un medicamento
/// y dar entrada a su lote en Almacén (HU-014 / HU-015 / HU-024).
class RegistroMedicamentoView extends StatefulWidget {
  final MedicamentoExtraccionIA? datosIniciales;
  final MedicamentoExtraccionIA? datosIA;
  final bool mostrarAdvertenciaIaInicial;
  final MedicamentoIaService? iaService;
  final bool guardarEnGaleria;

  const RegistroMedicamentoView({
    super.key,
    this.datosIniciales,
    this.datosIA,
    this.mostrarAdvertenciaIaInicial = false,
    this.iaService,
    this.guardarEnGaleria = false,
  });

  @override
  State<RegistroMedicamentoView> createState() =>
      _RegistroMedicamentoViewState();
}

class _RegistroMedicamentoViewState extends State<RegistroMedicamentoView> {
  final _formKey = GlobalKey<FormState>();
  final ImagePicker _imagePicker = ImagePicker();
  late final MedicamentoIaService _iaService =
      widget.iaService ?? MedicamentoIaService();

  MedicamentoExtraccionIA? _extraccionActiva;
  String? _medicamentoExistenteId;
  bool _existeEnCatalogo = false;
  bool _analizandoFotoIa = false;
  bool _huboAnalisisIa = false;
  bool _confirmandoAnalisis = false;
  bool _permitirSalida = false;
  bool _confirmandoSalida = false;
  late bool _guardarEnGaleria = widget.guardarEnGaleria;
  bool? _resultadoGuardadoGaleria;

  // Controladores de Medicamento
  final _gtinController = TextEditingController();
  final _nombreController = TextEditingController();
  final _principioActivoController = TextEditingController();
  final _codArtController = TextEditingController();
  final _precioKairosController = TextEditingController();
  final _registroSanitarioController = TextEditingController();
  final _laboratorioController = TextEditingController();
  final _laboratorioFocusNode = FocusNode();
  final _cantidadPresentacionController = TextEditingController();

  String _categoria = 'MEDICAMENTO';
  String _presentacion = '';
  String _unidadPresentacion = 'unidad';
  bool _requiereCadenaFrio = false;
  double _tempMin = 2.0;
  double _tempMax = 8.0;

  /// Hasta 4 fotografías del empaque (3 caras + 4.ª opcional)
  final List<String?> _fotosCaras = [null, null, null, null];
  static const List<String> _etiquetasCortasFotos = [
    '1. Frente de la caja',
    '2. Lote y vencimiento',
    '3. Registro y laboratorio',
    '4. Foto adicional',
  ];

  // Controladores de Precios y Lote
  final _precioCompraController = TextEditingController();
  final _precioVentaController = TextEditingController();
  final _loteController = TextEditingController();
  final _proveedorController = TextEditingController();
  final _numBoletaController = TextEditingController();
  String _justificacion = 'Compra';
  final _cantidadController = TextEditingController();
  final _tempRecepcionController = TextEditingController(text: '4.0');
  DateTime _fechaVencimiento = DateTime.now().add(const Duration(days: 365));
  late final TextEditingController _fechaVencimientoController;
  final _dateMaskFormatter = MaskTextInputFormatter(
    mask: '##/##/####',
    filter: {"#": RegExp(r'[0-9]')},
    type: MaskAutoCompletionType.lazy,
  );

  List<String> _laboratoriosBd = const [];

  final List<String> _formasDisponibles = [
    'Tableta',
    'Tableta Recubierta',
    'Cápsula',
    'Ampolla',
    'Frasco Ampolla',
    'Viales',
    'Frasco / Solución',
    'Solución Inyectable',
    'Jarabe',
    'Ungüento',
    'Inhalador',
    'Sobre',
    'Jeringa Descartable',
    'Dispositivo Médico / Insumo',
  ];

  final List<String> _unidadesDisponibles = const [
    'tableta',
    'capsula',
    'ampolla',
    'vial',
    'frasco',
    'sobre',
    'parche',
    'unidad',
  ];

  List<String> get _fotosValidas => _fotosCaras
      .whereType<String>()
      .where((p) => p.trim().isNotEmpty && !kIsWeb && File(p).existsSync())
      .toList();

  @override
  void initState() {
    super.initState();
    _fechaVencimientoController = TextEditingController(text: '');

    final inicial = widget.datosIniciales ?? widget.datosIA;
    if (inicial != null) {
      _aplicarExtraccionIA(inicial, notificar: false);
      if (widget.mostrarAdvertenciaIaInicial || inicial.extraidoPorIaReal) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _mostrarModalAdvertenciaExtraccionIA(inicial);
          }
        });
      }
    }

    _cargarLaboratoriosDeBaseDatos();
  }

  Future<void> _cargarLaboratoriosDeBaseDatos() async {
    try {
      final labs = await _iaService.listarLaboratoriosRegistradosEnBd();
      if (!mounted || labs.isEmpty) return;
      setState(() => _laboratoriosBd = labs);
    } catch (_) {}
  }

  String _formatearFecha(DateTime d) {
    final dia = d.day.toString().padLeft(2, '0');
    final mes = d.month.toString().padLeft(2, '0');
    return '$dia/$mes/${d.year}';
  }

  DateTime? _parsearFechaDdMmYyyy(String texto) {
    final partes = texto.trim().split('/');
    if (partes.length != 3) return null;
    final d = int.tryParse(partes[0]);
    final m = int.tryParse(partes[1]);
    final y = int.tryParse(partes[2]);
    if (d == null || m == null || y == null) return null;
    if (y < 2000 || y > 2100 || m < 1 || m > 12 || d < 1 || d > 31) {
      return null;
    }
    final candidato = DateTime(y, m, d);
    if (candidato.year != y || candidato.month != m || candidato.day != d) {
      return null;
    }
    return candidato;
  }

  /// Estandariza el nombre comercial actual con la tabla de abreviaturas y X unidades:
  /// Ej: `DEXAFAR 8MG/2ML INY X 1`
  void _estandarizarNombreActual() {
    final textoActual = _nombreController.text.trim();
    if (textoActual.isEmpty) return;
    final unidades =
        int.tryParse(_cantidadPresentacionController.text.trim()) ?? 1;
    final estandarizado =
        EstandarizadorNombreFarmaceutico.construirNombreEstandarizado(
          nombreBaseOActual: textoActual,
          concentracion: _extraccionActiva?.concentracion,
          presentacion: _presentacion,
          unidadesCaja: unidades > 0 ? unidades : 1,
        );
    setState(() {
      _nombreController.text = estandarizado;
    });
  }

  /// Convierte el laboratorio actual a sus siglas y lo compara contra los laboratorios de la BD.
  void _homologarLaboratorioActual(List<String> sugeridos) {
    final actual = _laboratorioController.text.trim();
    if (actual.isEmpty) return;
    final todosLabs = <String>{..._laboratoriosBd, ...sugeridos}.toList();
    final res = HomologadorLaboratorio.homologar(
      detectadoPorIa: actual,
      laboratoriosEnBd: todosLabs,
    );
    if (res.laboratorioFinal.isNotEmpty) {
      setState(() {
        _laboratorioController.text = res.laboratorioFinal;
      });
      MensajesApp.mostrar(
        context,
        res.coincidioConBaseDatos
            ? 'Laboratorio homologado con registro existente en BD: ${res.laboratorioFinal}'
            : 'Laboratorio abreviado en siglas: ${res.laboratorioFinal}',
        tipo: TipoMensaje.exito,
      );
    }
  }

  /// Sincroniza todos los campos extraídos por HU-014 en el formulario editable de HU-015.
  void _aplicarExtraccionIA(
    MedicamentoExtraccionIA d, {
    bool notificar = true,
  }) {
    void updateFields() {
      _extraccionActiva = d;
      _huboAnalisisIa = _huboAnalisisIa || d.extraidoPorIaReal;
      _medicamentoExistenteId = d.medicamentoExistenteId;
      _existeEnCatalogo = d.existeEnCatalogo;

      if (d.gtin.trim().isNotEmpty) {
        _gtinController.text = d.gtin.trim();
      }
      if (d.nombreComercial.trim().isNotEmpty) {
        _nombreController.text = d.nombreComercial.trim();
      }
      if (d.principioActivo.trim().isNotEmpty) {
        _principioActivoController.text = d.principioActivo.trim();
      }
      if (d.codArt != null && d.codArt!.trim().isNotEmpty) {
        _codArtController.text = d.codArt!.trim();
      }
      if (d.precioKairos != null && d.precioKairos! > 0) {
        _precioKairosController.text = d.precioKairos!.toStringAsFixed(2);
      }
      if (d.registroSanitario != null &&
          d.registroSanitario!.trim().isNotEmpty) {
        _registroSanitarioController.text = d.registroSanitario!.trim();
      }
      if (d.laboratorio != null && d.laboratorio!.trim().isNotEmpty) {
        _laboratorioController.text = d.laboratorio!.trim();
      }
      if (d.numeroLote.trim().isNotEmpty) {
        _loteController.text = d.numeroLote.trim();
      }
      if (d.fechaVencimiento == null) _fechaVencimientoController.clear();
      if (d.fechaVencimiento != null) {
        _fechaVencimiento = d.fechaVencimiento!;
        _fechaVencimientoController.text = _formatearFecha(_fechaVencimiento);
      }

      _categoria = d.categoria == 'DISPOSITIVO_MEDICO'
          ? 'DISPOSITIVO_MEDICO'
          : 'MEDICAMENTO';

      final pres = d.presentacion.trim();
      if (pres.isEmpty) _presentacion = '';
      if (pres.isNotEmpty) {
        if (!_formasDisponibles.contains(pres)) {
          _formasDisponibles.insert(0, pres);
        }
        _presentacion = pres;
      }

      final uni = d.unidadPresentacion.trim().toLowerCase();
      if (_unidadesDisponibles.contains(uni)) {
        _unidadPresentacion = uni;
      }

      if (d.cantidadPorPresentacion <= 0) {
        _cantidadPresentacionController.clear();
      }
      if (d.cantidadPorPresentacion > 0) {
        _cantidadPresentacionController.text = d.cantidadPorPresentacion
            .toString();
      }

      _requiereCadenaFrio = d.requiereCadenaFrio;
      _tempMin = d.temperaturaMin;
      _tempMax = d.temperaturaMax;

      final fotos = d.todasLasFotos;
      for (var i = 0; i < 4; i++) {
        _fotosCaras[i] = i < fotos.length ? fotos[i] : _fotosCaras[i];
      }
    }

    if (notificar && mounted) {
      setState(updateFields);
    } else {
      updateFields();
    }
  }

  /// Modal obligatorio de advertencia cuando la IA rellena automáticamente los campos.
  Future<void> _mostrarModalAdvertenciaExtraccionIA(
    MedicamentoExtraccionIA d,
  ) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.warning_amber_rounded,
                color: AppColors.warning,
                size: 28,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Verifique los Datos Extraídos por IA',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.warning.withValues(alpha: 0.4),
                    ),
                  ),
                  child: const Text(
                    '⚠️ La Inteligencia Artificial también puede cometer errores al leer el empaque. Revise cuidadosamente que cada campo coincida con la caja física antes de guardar.',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _buildFilaResumenModal(
                  'Nombre Estandarizado:',
                  _nombreController.text.isEmpty
                      ? '(Pendiente de completar)'
                      : _nombreController.text,
                  destacar: true,
                ),
                _buildFilaResumenModal(
                  'Código GTIN / Barras:',
                  _gtinController.text.isEmpty
                      ? '(No detectado)'
                      : _gtinController.text,
                ),
                _buildFilaResumenModal(
                  'Número de Lote:',
                  _loteController.text.isEmpty
                      ? '(No visible en foto - ingresar manual)'
                      : _loteController.text,
                ),
                _buildFilaResumenModal(
                  'Fecha de Caducidad:',
                  _fechaVencimientoController.text,
                ),
                _buildFilaResumenModal(
                  'Registro Sanitario (RS):',
                  _registroSanitarioController.text.isEmpty
                      ? '(No detectado)'
                      : _registroSanitarioController.text,
                ),
                _buildFilaResumenModal(
                  'Laboratorio (Siglas):',
                  _laboratorioController.text.isEmpty
                      ? '(No detectado)'
                      : '${_laboratorioController.text}${d.laboratorioHomologadoBd ? " (Homologado con BD)" : ""}',
                ),
                _buildFilaResumenModal(
                  'Presentación / Unid. Caja:',
                  '$_presentacion (${EstandarizadorNombreFarmaceutico.abreviarPresentacion(_presentacion)}) X ${_cantidadPresentacionController.text}',
                ),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.almacenColor,
            ),
            onPressed: () => Navigator.pop(ctx),
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: const Text('Entendido, revisaré los campos'),
          ),
        ],
      ),
    );
  }

  Future<void> _salirDelFormulario([bool? resultado]) async {
    if (!mounted) return;
    setState(() => _permitirSalida = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop(resultado);
  }

  Future<void> _confirmarSalida() async {
    if (_confirmandoSalida ||
        _analizandoFotoIa ||
        context.read<AlmacenViewModel>().isSaving) {
      return;
    }
    _confirmandoSalida = true;
    try {
      final cancelar = await MensajesApp.confirmar(
        context,
        titulo: '¿Cancelar el registro?',
        mensaje:
            'Se descartarán los datos ingresados y las fotos adjuntas de este formulario. Las copias que hayas guardado en galería se conservarán.',
        cancelar: 'Seguir editando',
        accion: 'Cancelar registro',
        colorModulo: AppColors.almacenColor,
        iconoAccion: Icons.exit_to_app_rounded,
      );
      if (cancelar && mounted) await _salirDelFormulario();
    } finally {
      _confirmandoSalida = false;
    }
  }

  /// Modal general obligatorio de verificación antes de guardar en la Base de Datos
  /// (tanto si se llenó por IA, por código de barras o manualmente).
  Future<bool> _mostrarModalConfirmacionAntesDeGuardar() async {
    String dato(TextEditingController c) =>
        c.text.trim().isEmpty ? 'No especificado' : c.text.trim();
    final resultado = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Theme(
        data: TemaPedidos.aplicar(ctx, 'ALMACEN'),
        child: Dialog(
          backgroundColor: Colors.white,
          insetPadding: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 520,
              maxHeight: MediaQuery.sizeOf(ctx).height * .88,
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const CabeceraMenu(
                    titulo: 'Confirmar registro',
                    icono: Icons.fact_check_outlined,
                    color: AppColors.almacenColor,
                  ),
                  const SizedBox(height: 16),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _existeEnCatalogo
                                ? 'Se actualizará el medicamento y se ingresará un nuevo lote a Almacén.'
                                : 'Se registrarán el medicamento, su lote y la cantidad recibida en Almacén.',
                            style: const TextStyle(
                              fontSize: 14,
                              height: 1.4,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          _buildGrupoResumen(
                            'Medicamento',
                            Icons.medication_outlined,
                            {
                              'Nombre estandarizado': dato(_nombreController),
                              'Código GTIN': dato(_gtinController),
                              'Principio activo': dato(
                                _principioActivoController,
                              ),
                              'Presentación': _presentacion,
                              'Unidades por caja': dato(
                                _cantidadPresentacionController,
                              ),
                              'Laboratorio': dato(_laboratorioController),
                              'Registro sanitario': dato(
                                _registroSanitarioController,
                              ),
                            },
                          ),
                          const SizedBox(height: 12),
                          _buildGrupoResumen(
                            'Lote',
                            Icons.inventory_2_outlined,
                            {
                              'Número de lote': dato(_loteController),
                              'Vencimiento': dato(_fechaVencimientoController),
                              'Proveedor': dato(_proveedorController),
                              'Boleta o factura': dato(_numBoletaController),
                              'Motivo del ingreso': _justificacion == 'Donacion'
                                  ? 'Donación'
                                  : _justificacion,
                            },
                          ),
                          const SizedBox(height: 12),
                          _buildGrupoResumen(
                            'Ingreso a Almacén',
                            Icons.warehouse_outlined,
                            {
                              'Cantidad recibida':
                                  '${dato(_cantidadController)} ${_unidadPresentacion.toLowerCase()}',
                              'Costo unitario':
                                  'S/ ${dato(_precioCompraController)}',
                              'Precio de venta unitario':
                                  'S/ ${dato(_precioVentaController)}',
                            },
                          ),
                          const SizedBox(height: 12),
                          const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.history_rounded,
                                size: 18,
                                color: AppColors.almacenColor,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'El ingreso y sus cambios quedarán registrados en auditoría.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.4,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  AccionesAdaptables(
                    anchoMinimo: 190,
                    acciones: [
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pop(ctx, false),
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        label: const Text(
                          'Seguir editando',
                          textAlign: TextAlign.center,
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => Navigator.pop(ctx, true),
                        icon: const Icon(Icons.inventory_rounded, size: 20),
                        label: Text(
                          _existeEnCatalogo
                              ? 'Registrar lote'
                              : 'Registrar medicamento',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return resultado == true;
  }

  Widget _buildGrupoResumen(
    String titulo,
    IconData icono,
    Map<String, String> campos,
  ) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.almacenColor.withValues(alpha: .035),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.almacenColor.withValues(alpha: .18)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icono, size: 20, color: AppColors.almacenColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                titulo,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.almacenColor,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final campo in campos.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  campo.key,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  campo.value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _buildFilaResumenModal(
    String etiqueta,
    String valor, {
    bool destacar = false,
  }) {
    final titulo = Text(
      etiqueta,
      style: const TextStyle(
        fontSize: 12,
        color: AppColors.textSecondary,
        fontWeight: FontWeight.w600,
      ),
    );
    final dato = Text(
      valor,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: destacar ? FontWeight.bold : FontWeight.w500,
        color: destacar ? AppColors.almacenColor : AppColors.textPrimary,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: MediaQuery.sizeOf(context).width < 600
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [titulo, const SizedBox(height: 3), dato],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 148, child: titulo),
                Expanded(child: dato),
              ],
            ),
    );
  }

  @override
  void dispose() {
    _gtinController.dispose();
    _nombreController.dispose();
    _principioActivoController.dispose();
    _codArtController.dispose();
    _precioKairosController.dispose();
    _registroSanitarioController.dispose();
    _laboratorioController.dispose();
    _laboratorioFocusNode.dispose();
    _cantidadPresentacionController.dispose();
    _loteController.dispose();
    _proveedorController.dispose();
    _numBoletaController.dispose();
    _precioCompraController.dispose();
    _precioVentaController.dispose();
    _cantidadController.dispose();
    _tempRecepcionController.dispose();
    _fechaVencimientoController.dispose();
    super.dispose();
  }

  Future<void> _abrirEscanerCamara() async {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => EscanerGtinView(
          iaService: _iaService,
          guardarEnGaleria: _guardarEnGaleria,
        ),
      ),
    );
  }

  Future<void> _capturarFotoEnRanura(int index, ImageSource source) async {
    _resultadoGuardadoGaleria = null;
    try {
      final XFile? imagen = await _imagePicker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (imagen != null) {
        if (source == ImageSource.camera && _guardarEnGaleria) {
          final guardada =
              await MedicamentoIaService.guardarFotoEnGaleriaDispositivo(
                imagen.path,
                etiqueta: 'CARA_${index + 1}',
              );
          if (mounted) _resultadoGuardadoGaleria = guardada;
        }
        if (mounted) {
          setState(() {
            _fotosCaras[index] = imagen.path;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        MensajesApp.mostrar(
          context,
          'No se pudo acceder a la cámara: $e',
          tipo: TipoMensaje.error,
        );
      }
    }
  }

  /// Busca un medicamento en el catálogo ya cargado en memoria por AlmacenViewModel
  /// considerando variantes GTIN-13 y GTIN-14.
  MedicamentoEntity? _buscarEnCatalogoLocalMemoria(Gs1ParseResult gs1) {
    try {
      final vm = Provider.of<AlmacenViewModel>(context, listen: false);
      final st = vm.state;
      if (st is! AlmacenLoaded) return null;
      final candidatos = <String>{gs1.gtin.trim(), gs1.rawCode.trim()};
      if (gs1.gtin.length == 14 && gs1.gtin.startsWith('0')) {
        candidatos.add(gs1.gtin.substring(1));
      } else if (gs1.gtin.length == 13) {
        candidatos.add('0${gs1.gtin}');
      }
      for (final med in st.catalogo) {
        final g = med.gtin.trim();
        if (g.isNotEmpty && candidatos.contains(g)) {
          return med;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Ejecuta la extracción con Gemini Vision usando todas las fotos adjuntadas (1 a 4)
  /// o analiza/busca el código de barras ingresado manualmente sin arrojar error.
  Future<void> _ejecutarExtraccionIaEnFormulario() async {
    if (_analizandoFotoIa ||
        _confirmandoAnalisis ||
        context.read<AlmacenViewModel>().isSaving) {
      return;
    }
    final rawCode = _gtinController.text.trim();
    final fotos = _fotosValidas;
    if (rawCode.isEmpty && fotos.isEmpty) {
      MensajesApp.mostrar(
        context,
        'Primero escanea/digita el código GTIN o toma las fotografías de la caja.',
        tipo: TipoMensaje.advertencia,
      );
      return;
    }

    if (_huboAnalisisIa && fotos.isNotEmpty) {
      _confirmandoAnalisis = true;
      bool confirmado;
      try {
        confirmado = await MensajesApp.confirmar(
          context,
          titulo: '¿Volver a analizar las fotos?',
          mensaje:
              'La IA volverá a leer las fotos adjuntas y podrá reemplazar los campos que ya corregiste. Si cancelas, conservarás todos los datos actuales.',
          cancelar: 'Seguir editando',
          accion: 'Volver a analizar',
          colorModulo: AppColors.almacenColor,
          iconoAccion: Icons.document_scanner_rounded,
        );
      } finally {
        _confirmandoAnalisis = false;
      }
      if (!confirmado || !mounted) return;
    }

    // Si hay código ingresado manualmente, parsear de inmediato GS1/GTIN local
    final gs1Local = Gs1BarcodeParser.parsear(rawCode);
    if (rawCode.isNotEmpty && gs1Local.gtin.isEmpty && fotos.isEmpty) {
      MensajesApp.mostrar(
        context,
        'El código ingresado no tiene un formato GTIN / GS1 válido.',
        tipo: TipoMensaje.advertencia,
      );
      return;
    }

    setState(() => _analizandoFotoIa = true);
    try {
      var resultado = await _iaService.procesarEscaneoYFoto(
        gtinEscaneado: rawCode,
        fotoCajaPath: fotos.isNotEmpty ? fotos.first : null,
        fotosCajaPaths: fotos,
      );

      // Si no se encontró en Supabase pero está en el catálogo en memoria de AlmacenViewModel
      if (resultado.nombreComercial.isEmpty && gs1Local.gtin.isNotEmpty) {
        final localMed = _buscarEnCatalogoLocalMemoria(gs1Local);
        if (localMed != null) {
          resultado = MedicamentoExtraccionIA(
            medicamentoExistenteId: localMed.id,
            existeEnCatalogo: true,
            gtin: gs1Local.gtin.isNotEmpty ? gs1Local.gtin : localMed.gtin,
            nombreComercial: localMed.nombreComercial,
            principioActivo: localMed.principioActivo,
            presentacion: localMed.presentacion,
            categoria: localMed.categoria,
            unidadPresentacion: localMed.unidadPresentacion,
            cantidadPorPresentacion: localMed.cantidadPorPresentacion,
            laboratorio: localMed.laboratorio,
            codArt: localMed.codArt,
            precioKairos: localMed.precioKairos,
            numeroLote: gs1Local.numeroLote ?? _loteController.text.trim(),
            fechaVencimiento: gs1Local.fechaVencimiento ?? _fechaVencimiento,
            registroSanitario: localMed.registroSanitario,
            requiereCadenaFrio: localMed.requiereCadenaFrio,
            temperaturaMin: localMed.temperaturaMin,
            temperaturaMax: localMed.temperaturaMax,
            fotoPath: fotos.isNotEmpty ? fotos.first : null,
            fotosPaths: fotos,
            extraidoPorIaReal: false,
            confianza: 'ALTA',
            origenDatos: 'Catálogo Almacén (${localMed.gtin})',
          );
        }
      }

      if (!mounted) return;
      if (_huboAnalisisIa && fotos.isNotEmpty && !resultado.extraidoPorIaReal) {
        MensajesApp.mostrar(
          context,
          'No se pudo completar el nuevo análisis. Conservamos los datos que ya habías revisado.',
          tipo: TipoMensaje.advertencia,
        );
        return;
      }
      _aplicarExtraccionIA(resultado);
      if (resultado.extraidoPorIaReal) {
        await _mostrarModalAdvertenciaExtraccionIA(resultado);
      } else {
        MensajesApp.mostrar(
          context,
          resultado.existeEnCatalogo || resultado.nombreComercial.isNotEmpty
              ? 'Producto encontrado en el catálogo y datos precargados automáticamente.'
              : 'Código GTIN (${resultado.gtin}) verificado y listo para registrar.',
          tipo: TipoMensaje.exito,
        );
      }
    } on SinConexionIaException catch (e) {
      if (!mounted) return;
      if (!_huboAnalisisIa && gs1Local.gtin.isNotEmpty) {
        final borrador = _iaService.construirBorradorLocal(
          codigoBruto: rawCode,
          fotoCajaPath: fotos.isNotEmpty ? fotos.first : null,
          fotosCajaPaths: fotos,
        );
        _aplicarExtraccionIA(borrador);
      }
      MensajesApp.mostrar(context, e.message, tipo: TipoMensaje.advertencia);
    } catch (e) {
      if (!mounted) return;
      if (!_huboAnalisisIa && gs1Local.gtin.isNotEmpty && fotos.isEmpty) {
        final borrador = _iaService.construirBorradorLocal(
          codigoBruto: rawCode,
        );
        _aplicarExtraccionIA(borrador);
        MensajesApp.mostrar(
          context,
          'Código GTIN (${borrador.gtin}) analizado localmente. Completa los datos del producto.',
          tipo: TipoMensaje.exito,
        );
      } else {
        MensajesApp.mostrar(
          context,
          'No se pudo ejecutar la validación IA: $e',
          tipo: TipoMensaje.error,
        );
      }
    } finally {
      if (mounted) setState(() => _analizandoFotoIa = false);
    }
  }

  Future<void> _seleccionarFechaCalendario() async {
    final hoy = DateTime.now();
    final inicial = _fechaVencimiento.isAfter(hoy)
        ? _fechaVencimiento
        : hoy.add(const Duration(days: 180));
    final seleccionada = await showDatePicker(
      context: context,
      initialDate: inicial,
      firstDate: DateTime(hoy.year, hoy.month, hoy.day + 1),
      lastDate: DateTime(hoy.year + 15, 12, 31),
      helpText: 'Seleccionar Fecha de Caducidad (FEFO)',
    );
    if (seleccionada != null && mounted) {
      setState(() {
        _fechaVencimiento = seleccionada;
        _fechaVencimientoController.text = _formatearFecha(seleccionada);
      });
    }
  }

  Future<void> _guardarRegistro() async {
    if (!_formKey.currentState!.validate()) return;

    final fechaParseada = _parsearFechaDdMmYyyy(
      _fechaVencimientoController.text,
    );
    if (fechaParseada == null) {
      MensajesApp.mostrar(
        context,
        'Ingresa una fecha de caducidad válida en formato DD/MM/AAAA.',
        tipo: TipoMensaje.advertencia,
      );
      return;
    }
    final hoy = DateTime.now();
    final soloHoy = DateTime(hoy.year, hoy.month, hoy.day);
    if (!fechaParseada.isAfter(soloHoy)) {
      MensajesApp.mostrar(
        context,
        'La fecha de vencimiento debe ser posterior a hoy (política FEFO).',
        tipo: TipoMensaje.advertencia,
      );
      return;
    }
    _fechaVencimiento = fechaParseada;

    FocusScope.of(context).unfocus();
    // Mostrar el Modal General de Revisión antes de guardar
    final confirmado = await _mostrarModalConfirmacionAntesDeGuardar();
    if (!confirmado || !mounted) return;

    // RNF-011: Verificar conectividad antes de enviar el registro a Supabase.
    final hayRed = await _iaService.verificarConectividadActiva();
    if (!hayRed) {
      if (!mounted) return;
      MensajesApp.mostrar(
        context,
        'Sin conexión a internet (RNF-011). No cierres esta pantalla: tus datos están seguros y podrás guardar apenas recuperes señal.',
        tipo: TipoMensaje.advertencia,
      );
      return;
    }

    if (!mounted) return;
    final viewModel = context.read<AlmacenViewModel>();
    final cantidad = int.tryParse(_cantidadController.text.trim()) ?? 0;
    final cantPorPres =
        int.tryParse(_cantidadPresentacionController.text.trim()) ?? 1;
    final tempRecepcion = _requiereCadenaFrio
        ? double.tryParse(_tempRecepcionController.text.trim())
        : null;

    final exito = await viewModel.registrarMedicamentoYPrimerLote(
      medicamentoExistenteId: _medicamentoExistenteId,
      gtin: _gtinController.text.trim(),
      nombreComercial: _nombreController.text.trim(),
      principioActivo: _principioActivoController.text.trim(),
      presentacion: _presentacion,
      categoria: _categoria,
      unidadPresentacion: _unidadPresentacion,
      cantidadPorPresentacion: cantPorPres > 0 ? cantPorPres : 1,
      laboratorio: _laboratorioController.text.trim().isNotEmpty
          ? _laboratorioController.text.trim()
          : null,
      codArt: _codArtController.text.trim(),
      precioKairos: double.tryParse(
        _precioKairosController.text.trim().replaceAll(',', '.'),
      ),
      registroSanitario: _registroSanitarioController.text.trim(),
      requiereCadenaFrio: _requiereCadenaFrio,
      temperaturaMin: _tempMin,
      temperaturaMax: _tempMax,
      numeroLote: _loteController.text.trim(),
      fechaVencimiento: _fechaVencimiento,
      fechaFabricacion: _extraccionActiva?.fechaFabricacion,
      proveedor: _proveedorController.text.trim(),
      precioCompra: double.tryParse(
        _precioCompraController.text.trim().replaceAll(',', '.'),
      ),
      precioVenta: double.tryParse(
        _precioVentaController.text.trim().replaceAll(',', '.'),
      ),
      numBoleta: _numBoletaController.text.trim(),
      justificacion: _justificacion,
      temperaturaRecepcion: tempRecepcion,
      cantidadInicial: cantidad,
    );

    if (!mounted) return;

    if (exito) {
      MensajesApp.mostrar(
        context,
        _existeEnCatalogo
            ? 'Catálogo actualizado y nuevo lote ingresado al Almacén exitosamente.'
            : 'Medicamento nuevo y lote inicial ingresados al Almacén exitosamente.',
        tipo: TipoMensaje.exito,
      );
      await _salirDelFormulario(true);
    } else {
      MensajesApp.mostrar(
        context,
        viewModel.errorMessage ?? 'No se pudo guardar el ingreso en Supabase.',
        tipo: TipoMensaje.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: _permitirSalida,
    onPopInvokedWithResult: (didPop, resultado) {
      if (!didPop) _confirmarSalida();
    },
    child: Theme(
      data: TemaPedidos.aplicar(context, 'ALMACEN'),
      child: Builder(builder: _buildContenido),
    ),
  );

  Widget _buildContenido(BuildContext context) {
    final vm = context.watch<AlmacenViewModel>();
    final isSaving = vm.isSaving;

    final laboratoriosSugeridos = <String>{
      ..._laboratoriosBd,
      ...(vm.state is AlmacenLoaded ? (vm.state as AlmacenLoaded).catalogo : [])
          .map((m) => m.laboratorio)
          .whereType<String>()
          .where((l) => l.trim().isNotEmpty),
    }.toList()..sort();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        toolbarHeight: DisenoAdaptable.altoCabecera(
          context,
          base: kToolbarHeight,
        ),
        title: const Text('Registrar medicamento'),
        leading: IconButton(
          tooltip: 'Volver',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: isSaving || _analizandoFotoIa ? null : _confirmarSalida,
        ),
        backgroundColor: AppColors.almacenColor,
        foregroundColor: Colors.white,
        titleTextStyle: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Escanear con Cámara (ML Kit + 3-4 Fotos IA)',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: _abrirEscanerCamara,
          ),
        ],
      ),
      body: ContenidoAdaptable(
        anchoMaximo: 1100,
        padding: EdgeInsets.zero,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_extraccionActiva != null)
                    _buildPanelRevisionIA(_extraccionActiva!),

                  // 1. SECCIÓN: DATOS GENERALES DEL MEDICAMENTO
                  _buildSectionHeader(
                    icon: Icons.medication_rounded,
                    title: '1. Ficha Técnica y Nombre Estandarizado (HU-015)',
                    subtitle:
                        'Formato oficial: MEDICAMENTO CANTIDADES ABREV X UNIDADES (ej. DEXAFAR 8MG/2ML INY X 1)',
                  ),
                  const SizedBox(height: 14),

                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.surfaceVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Clasificación MEDICAMENTO vs DISPOSITIVO_MEDICO
                        SelectorCatalogo(
                          mostrarBorde: true,
                          value: _categoria,
                          decoration: const InputDecoration(
                            labelText: 'Categoría en Catálogo *',
                            prefixIcon: Icon(Icons.category_outlined),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'MEDICAMENTO',
                              child: Text('Medicamento Farmacéutico'),
                            ),
                            DropdownMenuItem(
                              value: 'DISPOSITIVO_MEDICO',
                              child: Text(
                                'Dispositivo Médico / Insumo Quirúrgico',
                              ),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setState(() {
                                _categoria = val;
                                if (val == 'DISPOSITIVO_MEDICO') {
                                  _unidadPresentacion = 'unidad';
                                }
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 14),

                        // Código GTIN / Barras + Escáner + Búsqueda en Supabase / IA
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _gtinController,
                                keyboardType: TextInputType.text,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Código GTIN / Código de Barras *',
                                  hintText: 'Ej: 7750215001234',
                                  prefixIcon: Icon(
                                    Icons.qr_code_scanner_rounded,
                                  ),
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                    ? 'Requerido'
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              style: IconButton.styleFrom(
                                backgroundColor: AppColors.almacenColor,
                                foregroundColor: Colors.white,
                              ),
                              tooltip: 'Escanear código de barras',
                              onPressed: _abrirEscanerCamara,
                              icon: const Icon(Icons.qr_code_scanner_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Forma Farmacéutica y Unidades por Caja (antes del nombre para estandarizar al instante)
                        AccionesAdaptables(
                          anchoMinimo: 160,
                          acciones: [
                            SelectorCatalogo(
                              mostrarBorde: true,
                              value: _presentacion.isEmpty
                                  ? null
                                  : _presentacion,
                              validator: (v) => v == null || v.isEmpty
                                  ? 'Selecciona la presentación'
                                  : null,
                              decoration: InputDecoration(
                                labelText: 'Presentación *',
                                prefixIcon: const Icon(
                                  Icons.medication_outlined,
                                ),
                              ),
                              items: _formasDisponibles
                                  .map(
                                    (f) => DropdownMenuItem(
                                      value: f,
                                      child: Text(
                                        '$f (${EstandarizadorNombreFarmaceutico.abreviarPresentacion(f)})',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _presentacion = val);
                                }
                              },
                            ),
                            TextFormField(
                              controller: _cantidadPresentacionController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Unidades por Caja (X UNID) *',
                                hintText: 'Ej: 1, 10, 100',
                                prefixIcon: Icon(Icons.layers_outlined),
                              ),
                              validator: (v) {
                                final n = int.tryParse(v?.trim() ?? '');
                                if (n == null || n <= 0) {
                                  return 'Entero > 0';
                                }
                                return null;
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // El nombre ocupa todo el ancho y crece sin recortar su contenido.
                        TextFormField(
                          controller: _nombreController,
                          minLines: 1,
                          maxLines: null,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.done,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Nombre estandarizado *',
                            hintText: 'Ej: DEXAFAR 8MG/2ML INY X 1',
                            prefixIcon: Icon(Icons.label_outline_rounded),
                            alignLabelWithHint: true,
                          ),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Ingresa el nombre estandarizado'
                              : null,
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.almacenColor
                                  .withValues(alpha: .12),
                              foregroundColor: AppColors.almacenColor,
                            ),
                            onPressed: _estandarizarNombreActual,
                            icon: const Icon(
                              Icons.auto_fix_high_rounded,
                              size: 20,
                            ),
                            label: const Text('Aplicar formato'),
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Aplicar formato ajusta el nombre con la presentación y las unidades por caja.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Principio Activo y Unidad de Dispensación
                        AccionesAdaptables(
                          anchoMinimo: 160,
                          acciones: [
                            TextFormField(
                              controller: _principioActivoController,
                              decoration: const InputDecoration(
                                labelText:
                                    'Principio Activo / Especificación *',
                                hintText: 'Ej: Dexametasona 8mg/2ml',
                                prefixIcon: Icon(Icons.science_outlined),
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Ingresa el principio activo'
                                  : null,
                            ),
                            SelectorCatalogo(
                              mostrarBorde: true,
                              value: _unidadPresentacion,
                              decoration: const InputDecoration(
                                labelText: 'Unidad de Dispensación',
                              ),
                              items: _unidadesDisponibles
                                  .map(
                                    (u) => DropdownMenuItem(
                                      value: u,
                                      child: Text(u.toUpperCase()),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _unidadPresentacion = val);
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Registro Sanitario (RS) y Código Artículo Interno
                        AccionesAdaptables(
                          anchoMinimo: 160,
                          acciones: [
                            TextFormField(
                              controller: _registroSanitarioController,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText: 'RS / Registro Sanitario (DIGEMID)',
                                hintText: 'Ej: EE-04812, EN-01294',
                                prefixIcon: Icon(Icons.verified_outlined),
                              ),
                            ),
                            TextFormField(
                              controller: _codArtController,
                              decoration: const InputDecoration(
                                labelText: 'Código Artículo Interno (Opcional)',
                                hintText: 'Ej: ART-001',
                                prefixIcon: Icon(Icons.tag_rounded),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Laboratorio en SIGLAS con comparación automática en BD
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: RawAutocomplete<String>(
                                textEditingController: _laboratorioController,
                                focusNode: _laboratorioFocusNode,
                                optionsBuilder:
                                    (TextEditingValue textEditingValue) {
                                      if (textEditingValue.text.isEmpty) {
                                        return laboratoriosSugeridos;
                                      }
                                      final lowercaseText = textEditingValue
                                          .text
                                          .toLowerCase();
                                      return laboratoriosSugeridos.where((
                                        String option,
                                      ) {
                                        return option.toLowerCase().contains(
                                          lowercaseText,
                                        );
                                      });
                                    },
                                onSelected: (String selection) {
                                  _laboratorioController.text = selection;
                                },
                                fieldViewBuilder:
                                    (
                                      BuildContext context,
                                      TextEditingController
                                      textEditingController,
                                      FocusNode focusNode,
                                      VoidCallback onFieldSubmitted,
                                    ) {
                                      return TextFormField(
                                        controller: textEditingController,
                                        focusNode: focusNode,
                                        textCapitalization:
                                            TextCapitalization.characters,
                                        onFieldSubmitted: (String value) =>
                                            onFieldSubmitted(),
                                        decoration: const InputDecoration(
                                          labelText:
                                              'Laboratorio (Siglas / Homologado con BD)',
                                          hintText:
                                              'Ej: MEDIFARMA, PORTUGAL, HERSIL, IQFARMA',
                                          prefixIcon: Icon(
                                            Icons.business_rounded,
                                          ),
                                        ),
                                      );
                                    },
                                optionsViewBuilder:
                                    (
                                      BuildContext context,
                                      AutocompleteOnSelected<String> onSelected,
                                      Iterable<String> options,
                                    ) {
                                      return Align(
                                        alignment: Alignment.topLeft,
                                        child: Material(
                                          elevation: 8.0,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxHeight: 200,
                                              maxWidth: 320,
                                            ),
                                            child: ListView.builder(
                                              padding: EdgeInsets.zero,
                                              shrinkWrap: true,
                                              itemCount: options.length,
                                              itemBuilder:
                                                  (
                                                    BuildContext context,
                                                    int index,
                                                  ) {
                                                    final String option =
                                                        options.elementAt(
                                                          index,
                                                        );
                                                    return InkWell(
                                                      onTap: () =>
                                                          onSelected(option),
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 16.0,
                                                              vertical: 12.0,
                                                            ),
                                                        child: Text(
                                                          option,
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 13,
                                                              ),
                                                        ),
                                                      ),
                                                    );
                                                  },
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: FilledButton.tonalIcon(
                                onPressed: () => _homologarLaboratorioActual(
                                  laboratoriosSugeridos,
                                ),
                                icon: const Icon(Icons.sync_rounded, size: 18),
                                label: const Text(
                                  'Siglas / BD',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Switch Cadena de Frío
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _requiereCadenaFrio
                                ? Colors.cyan.withValues(alpha: 0.08)
                                : AppColors.surfaceVariant.withValues(
                                    alpha: 0.4,
                                  ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _requiereCadenaFrio
                                  ? Colors.cyan
                                  : Colors.transparent,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.ac_unit_rounded,
                                color: _requiereCadenaFrio
                                    ? Colors.cyan.shade700
                                    : Colors.grey,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Requiere Cadena de Frío',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      'Rango controlado de ${_tempMin.toStringAsFixed(1)} °C a ${_tempMax.toStringAsFixed(1)} °C',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: _requiereCadenaFrio,
                                activeThumbColor: Colors.cyan.shade700,
                                onChanged: (v) =>
                                    setState(() => _requiereCadenaFrio = v),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 14),

                        // HU-014 / HU-015: Panel de 3 a 4 fotografías del empaque (guardadas en Galería)
                        _buildPanelCuatroFotosFormulario(),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // 2. Precios independientes ingresados manualmente.
                  _buildSectionHeader(
                    icon: Icons.monetization_on_rounded,
                    title: '2. Precios del medicamento',
                    subtitle:
                        'Ingresa compra, venta y Kairos por separado, sin cálculo automático.',
                  ),
                  const SizedBox(height: 14),

                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.surfaceVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AccionesAdaptables(
                          anchoMinimo: 150,
                          acciones: [
                            TextFormField(
                              controller: _precioCompraController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Precio Costo Unitario (S/) *',
                                hintText: 'Ej: 1.50',
                                prefixIcon: Icon(Icons.shopping_cart_outlined),
                              ),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) {
                                  return 'Requerido';
                                }
                                final p = double.tryParse(
                                  v.trim().replaceAll(',', '.'),
                                );
                                if (p == null || p < 0) return 'Monto inválido';
                                return null;
                              },
                            ),
                            TextFormField(
                              controller: _precioVentaController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Precio Venta Unitario (S/) *',
                                hintText: 'Ej: 1.59',
                                prefixIcon: Icon(Icons.sell_outlined),
                              ),
                              validator: (v) {
                                if (v == null || v.trim().isEmpty) {
                                  return 'Requerido';
                                }
                                final p = double.tryParse(
                                  v.trim().replaceAll(',', '.'),
                                );
                                if (p == null || p < 0) return 'Monto inválido';
                                return null;
                              },
                            ),
                            TextFormField(
                              controller: _precioKairosController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Precio Ref. (Kairos)',
                                hintText: 'Ej: 1.59',
                                prefixIcon: Icon(
                                  Icons.monetization_on_outlined,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // 3. SECCIÓN: DATOS DEL LOTE Y STOCK INICIAL
                  _buildSectionHeader(
                    icon: Icons.inventory_2_rounded,
                    title: '3. Recepción Física de Lote y Stock',
                    subtitle:
                        'Ingreso directo al inventario de Almacén General',
                  ),
                  const SizedBox(height: 14),

                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.surfaceVariant),
                    ),
                    child: Column(
                      children: [
                        // Número de Lote (manual o escaneado) y Proveedor
                        AccionesAdaptables(
                          anchoMinimo: 150,
                          acciones: [
                            TextFormField(
                              controller: _loteController,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText:
                                    'Número de Lote (Manual / Escaneado / IA) *',
                                hintText: 'Ej: L2026-B04',
                                prefixIcon: Icon(Icons.numbers_rounded),
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Requerido'
                                  : null,
                            ),
                            TextFormField(
                              controller: _proveedorController,
                              decoration: const InputDecoration(
                                labelText: 'Proveedor / Droguería',
                                hintText: 'Ej: Distribuidora Sur',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Boleta y Justificación
                        AccionesAdaptables(
                          anchoMinimo: 150,
                          acciones: [
                            TextFormField(
                              controller: _numBoletaController,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText: 'Nº Boleta / Factura',
                                hintText: 'Ej: F001-123',
                                prefixIcon: Icon(Icons.receipt_long_rounded),
                              ),
                            ),
                            SelectorCatalogo(
                              mostrarBorde: true,
                              value: _justificacion,
                              decoration: const InputDecoration(
                                labelText: 'Justificación',
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'Compra',
                                  child: Text('Compra'),
                                ),
                                DropdownMenuItem(
                                  value: 'Donacion',
                                  child: Text('Donación'),
                                ),
                              ],
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _justificacion = val);
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Fecha de vencimiento con máscara + selector de calendario
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _fechaVencimientoController,
                                keyboardType: TextInputType.number,
                                inputFormatters: [_dateMaskFormatter],
                                decoration: const InputDecoration(
                                  labelText: 'Fecha de Caducidad (FEFO) *',
                                  hintText: 'DD/MM/AAAA',
                                  prefixIcon: Icon(
                                    Icons.calendar_month_rounded,
                                  ),
                                ),
                                validator: (v) {
                                  if (v == null || v.trim().isEmpty) {
                                    return 'Requerido';
                                  }
                                  final f = _parsearFechaDdMmYyyy(v);
                                  if (f == null) {
                                    return 'Usa formato DD/MM/AAAA válido';
                                  }
                                  final hoy = DateTime.now();
                                  if (!f.isAfter(
                                    DateTime(hoy.year, hoy.month, hoy.day),
                                  )) {
                                    return 'Debe ser posterior a hoy';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              tooltip: 'Elegir fecha en calendario',
                              onPressed: _seleccionarFechaCalendario,
                              icon: const Icon(Icons.edit_calendar_rounded),
                            ),
                          ],
                        ),

                        const SizedBox(height: 14),

                        // Cantidad a ingresar y temperatura de recepción
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _cantidadController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText:
                                      'Cantidad Total de Unidades Recibidas *',
                                  hintText: 'Ej: 100',
                                  prefixIcon: Icon(
                                    Icons.add_shopping_cart_rounded,
                                  ),
                                ),
                                validator: (v) {
                                  if (v == null || v.trim().isEmpty) {
                                    return 'Requerido';
                                  }
                                  final n = int.tryParse(v);
                                  if (n == null || n <= 0) return 'Mayor a 0';
                                  return null;
                                },
                              ),
                            ),
                            if (_requiereCadenaFrio) ...[
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _tempRecepcionController,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: 'Temp. Recepción (°C)',
                                    hintText: 'Ej: 3.8',
                                    prefixIcon: Icon(Icons.thermostat_rounded),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 28),

                  // Botón Guardar (abre el Modal General de Verificación)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.almacenColor,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: isSaving ? null : _guardarRegistro,
                        icon: isSaving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.fact_check_rounded),
                        label: Text(
                          isSaving
                              ? 'Registrando…'
                              : (_existeEnCatalogo
                                    ? 'Registrar lote'
                                    : 'Registrar medicamento'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Panel de 3 a 4 fotografías del empaque dentro del formulario editable.
  Widget _buildPanelCuatroFotosFormulario() {
    final totalFotos = _fotosValidas.length;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.surfaceVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.collections_rounded,
                color: AppColors.almacenColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Fotografías del empaque ($totalFotos/4)',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Adjunta fotos del frente, lote/vencimiento y laboratorio o registro sanitario de la misma caja. Son opcionales para el llenado manual.',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < 4; i++) ...[
            _buildTarjetaFotoFormulario(i),
            if (i < 3) const SizedBox(height: 12),
          ],
          const SizedBox(height: 14),
          OpcionGuardadoGaleria(
            guardar: _guardarEnGaleria,
            resultadoGuardado: _resultadoGuardadoGaleria,
            onChanged: _analizandoFotoIa
                ? null
                : (v) => setState(() {
                    _guardarEnGaleria = v;
                    _resultadoGuardadoGaleria = null;
                  }),
          ),
          if (totalFotos > 0) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _analizandoFotoIa
                    ? null
                    : _ejecutarExtraccionIaEnFormulario,
                icon: _analizandoFotoIa
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome_rounded, size: 18),
                label: Text(
                  _analizandoFotoIa
                      ? 'Analizando fotos…'
                      : (_huboAnalisisIa
                            ? 'Volver a analizar fotos'
                            : 'Analizar fotos con IA'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTarjetaFotoFormulario(int index) {
    const descripciones = [
      'Nombre, concentración y presentación del medicamento.',
      'Número de lote y fecha de vencimiento impresos.',
      'Registro sanitario y nombre del laboratorio.',
      'Otra cara o detalle de la misma caja, si hace falta.',
    ];
    final path = _fotosCaras[index];
    final existe = path != null && !kIsWeb && File(path).existsSync();
    const color = AppColors.almacenColor;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: existe ? .65 : .35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: existe
                    ? Image.file(
                        File(path),
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                      )
                    : Container(
                        width: 64,
                        height: 64,
                        color: color.withValues(alpha: .09),
                        child: const Icon(
                          Icons.add_photo_alternate_outlined,
                          color: color,
                          size: 28,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _etiquetasCortasFotos[index],
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      descripciones[index],
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (existe) ...[
                const SizedBox(width: 6),
                const Icon(Icons.check_circle_rounded, color: color, size: 20),
              ],
            ],
          ),
          const SizedBox(height: 12),
          AccionesAdaptables(
            anchoMinimo: 120,
            acciones: [
              FilledButton.icon(
                onPressed: _analizandoFotoIa
                    ? null
                    : () => _capturarFotoEnRanura(index, ImageSource.camera),
                icon: const Icon(Icons.camera_alt_rounded, size: 20),
                label: Text(existe ? 'Repetir foto' : 'Cámara'),
              ),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  backgroundColor: color.withValues(alpha: .12),
                  foregroundColor: color,
                ),
                onPressed: _analizandoFotoIa
                    ? null
                    : () => _capturarFotoEnRanura(index, ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 20),
                label: const Text('Galería'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Panel superior de revisión editable sincronizada entre HU-014 y HU-015.
  Widget _buildPanelRevisionIA(MedicamentoExtraccionIA d) {
    final esAlta = d.confianza == 'ALTA';
    final colorBase = d.extraidoPorIaReal
        ? AppColors.almacenColor
        : (d.existeEnCatalogo ? AppColors.info : Colors.amber.shade800);

    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorBase.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colorBase.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                d.extraidoPorIaReal
                    ? Icons.auto_awesome_rounded
                    : (d.existeEnCatalogo
                          ? Icons.verified_rounded
                          : Icons.qr_code_2_rounded),
                color: colorBase,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Revisión Editable Sincronizada (HU-014 / HU-015)',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: colorBase,
                      ),
                    ),
                    Text(
                      'Fuente: ${d.origenDatos} • Confianza: ${d.confianza}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: (esAlta ? AppColors.success : AppColors.warning)
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  d.existeEnCatalogo ? 'EN CATÁLOGO' : 'NUEVO GTIN',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: esAlta ? AppColors.success : AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
          if (d.alertasValidacion.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final alerta in d.alertasValidacion)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 15,
                      color: colorBase,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        alerta,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.almacenColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: AppColors.almacenColor, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
