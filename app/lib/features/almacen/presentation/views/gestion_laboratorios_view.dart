import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/tema_pedidos.dart';
import '../../../../core/widgets/accion_gestion.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../../../core/widgets/mensajes_app.dart';
import '../../../fichas/data/repositories/fichas_repository.dart';
import '../../data/repositories/laboratorios_repository.dart';

class GestionLaboratoriosView extends StatefulWidget {
  const GestionLaboratoriosView({super.key});
  @override
  State<GestionLaboratoriosView> createState() => _GestionLaboratoriosState();
}

class _GestionLaboratoriosState extends State<GestionLaboratoriosView> {
  final _repo = LaboratoriosRepository();
  final _buscar = TextEditingController();
  List<LaboratorioCatalogo> _laboratorios = [];
  bool _cargando = true;
  String? _error;
  String? _eliminando;
  static const _color = AppColors.almacenColor;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final labs = await _repo.listar();
      if (mounted) setState(() => _laboratorios = labs);
    } catch (e) {
      if (mounted) setState(() => _error = FichasRepository.mensajeError(e));
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _editar([LaboratorioCatalogo? laboratorio]) async {
    final guardado = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _FormularioLaboratorio(laboratorio: laboratorio, repo: _repo),
    );
    if (guardado != true || !mounted) return;
    MensajesApp.mostrar(
      context,
      'Laboratorio guardado.',
      tipo: TipoMensaje.exito,
    );
    await _cargar();
  }

  Future<void> _eliminar(LaboratorioCatalogo laboratorio) async {
    if (_eliminando != null) return;
    setState(() => _eliminando = laboratorio.id);
    try {
      final vinculos = await _repo.vinculos(laboratorio.id);
      if (!mounted) return;
      if ((vinculos['activos'] as num).toInt() > 0) {
        MensajesApp.mostrar(
          context,
          'No se puede eliminar: tiene medicamentos activos.',
          tipo: TipoMensaje.advertencia,
        );
        return;
      }
      final areas = Map<String, dynamic>.from(
        vinculos['areas'] as Map,
      ).entries.map((e) => '${e.key}: ${e.value} lotes').join('\n');
      final confirmar = await MensajesApp.confirmar(
        context,
        titulo: 'Eliminar laboratorio',
        accion: 'Eliminar',
        destructivo: true,
        colorModulo: _color,
        mensaje:
            '${laboratorio.nombre}\n\nMedicamentos activos: ${vinculos['activos']}\nMedicamentos inactivos: ${vinculos['inactivos']}\nLotes vinculados: ${vinculos['lotes']}${areas.isEmpty ? '' : '\n$areas'}\n\nSe retirará del catálogo. Sus referencias históricas y la auditoría se conservarán.',
      );
      if (!confirmar || !mounted) return;
      await _repo.eliminar(laboratorio.id);
      if (!mounted) return;
      MensajesApp.mostrar(context, 'Laboratorio eliminado.');
      await _cargar();
    } catch (e) {
      if (mounted) {
        MensajesApp.mostrar(
          context,
          FichasRepository.mensajeError(e),
          tipo: TipoMensaje.error,
        );
      }
    } finally {
      if (mounted) setState(() => _eliminando = null);
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: TemaPedidos.aplicar(context, 'ALMACEN'),
    child: Builder(
      builder: (context) {
        final texto = _buscar.text.trim().toLowerCase();
        final visibles = _laboratorios
            .where((l) => l.nombre.toLowerCase().contains(texto))
            .toList();
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            title: const Text('Gestionar laboratorios'),
            backgroundColor: _color,
            foregroundColor: Colors.white,
          ),
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: _color,
            foregroundColor: Colors.white,
            onPressed: () => _editar(),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Añadir laboratorio'),
          ),
          body: SafeArea(
            child: ContenidoAdaptable(
              padding: EdgeInsets.zero,
              child: RefreshIndicator(
                onRefresh: _cargar,
                color: _color,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                  children: [
                    SeccionMenu(
                      titulo: 'Buscar laboratorios',
                      icono: Icons.manage_search_rounded,
                      color: _color,
                      children: [
                        TextField(
                          controller: _buscar,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Nombre del laboratorio',
                            hintText: 'Escribe letras o parte del nombre',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: texto.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Limpiar búsqueda',
                                    onPressed: () => setState(_buscar.clear),
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SeccionMenu(
                      titulo: 'Laboratorios registrados',
                      icono: Icons.science_outlined,
                      color: _color,
                      children: [
                        if (_cargando)
                          const Padding(
                            padding: EdgeInsets.all(20),
                            child: Center(child: CircularProgressIndicator()),
                          ),
                        if (_error != null) ...[
                          Text(_error!),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed: _cargando ? null : _cargar,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Reintentar'),
                          ),
                        ],
                        if (!_cargando && _error == null && visibles.isEmpty)
                          Text(
                            texto.isEmpty
                                ? 'Aún no hay laboratorios registrados.'
                                : 'No hay laboratorios que coincidan con la búsqueda.',
                          ),
                        for (final laboratorio in visibles)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _color.withValues(alpha: .06),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _color.withValues(alpha: .18),
                                ),
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: _color.withValues(
                                      alpha: .12,
                                    ),
                                    foregroundColor: _color,
                                    child: const Icon(Icons.science_outlined),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      laboratorio.nombre,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  AccionGestion(
                                    ayuda: 'Editar laboratorio',
                                    icono: Icons.edit_outlined,
                                    colorTarjeta: _color,
                                    onPressed: _eliminando != null
                                        ? null
                                        : () => _editar(laboratorio),
                                  ),
                                  const SizedBox(width: 6),
                                  AccionGestion(
                                    ayuda: laboratorio.medicamentosActivos > 0
                                        ? 'Tiene ${laboratorio.medicamentosActivos} medicamentos activos'
                                        : 'Eliminar laboratorio',
                                    icono: Icons.delete_outline_rounded,
                                    colorTarjeta: _color,
                                    onPressed: _eliminando != null
                                        ? null
                                        : () => _eliminar(laboratorio),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _FormularioLaboratorio extends StatefulWidget {
  final LaboratorioCatalogo? laboratorio;
  final LaboratoriosRepository repo;
  const _FormularioLaboratorio({this.laboratorio, required this.repo});
  @override
  State<_FormularioLaboratorio> createState() => _FormularioLaboratorioState();
}

class _FormularioLaboratorioState extends State<_FormularioLaboratorio> {
  final _form = GlobalKey<FormState>();
  late final _nombre = TextEditingController(
    text: widget.laboratorio?.nombre ?? '',
  );
  bool _guardando = false;
  String? _error;
  @override
  void dispose() {
    _nombre.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (_guardando || !_form.currentState!.validate()) return;
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await widget.repo.guardar(
        _nombre.text.trim(),
        id: widget.laboratorio?.id,
      );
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
        title: CabeceraMenu(
          titulo: widget.laboratorio == null
              ? 'Añadir laboratorio'
              : 'Editar laboratorio',
          icono: Icons.science_outlined,
          color: AppColors.almacenColor,
        ),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _nombre,
                enabled: !_guardando,
                maxLength: 120,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nombre del laboratorio',
                  prefixIcon: Icon(Icons.science_outlined),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Ingresa el nombre del laboratorio.'
                    : null,
              ),
              if (widget.laboratorio != null) ...[
                const SizedBox(height: 12),
                const Text(
                  'El nombre se actualizará en sus medicamentos y lotes. El cambio quedará registrado en auditoría.',
                  style: TextStyle(fontSize: 13),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: AppColors.error)),
              ],
            ],
          ),
        ),
        actions: [
          FilledButton.tonal(
            onPressed: _guardando ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: _guardando ? null : _guardar,
            icon: _guardando
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.save_outlined),
            label: Text(_guardando ? 'Guardando…' : 'Guardar'),
          ),
        ],
      ),
    ),
  );
}
