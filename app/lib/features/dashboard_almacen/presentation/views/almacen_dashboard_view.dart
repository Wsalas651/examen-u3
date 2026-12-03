import '../../../almacen/data/repositories/laboratorios_repository.dart';
import '../../../almacen/presentation/views/gestion_laboratorios_view.dart';
import '../../../../core/utils/periodo_pedidos.dart';
import '../../../../core/theme/paleta_alertas_stock.dart';
import 'package:flutter/material.dart';
import '../../../../core/widgets/avisos_pendientes.dart';
import 'gestion_inventario_almacen_view.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/menu_modulos.dart';
import 'package:provider/provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/sitra_app_bar.dart';
import '../../../almacen/presentation/states/almacen_state.dart';
import '../../../almacen/presentation/viewmodels/almacen_viewmodel.dart';
import '../../../almacen/presentation/views/ingreso_lote_view.dart';
import '../../../almacen/presentation/views/escaner_gtin_view.dart';
import '../../../almacen/presentation/views/registro_medicamento_view.dart';
import '../../../almacen/presentation/views/solicitudes_abastecimiento_view.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';

class AlmacenDashboardView extends StatefulWidget {
  const AlmacenDashboardView({super.key});

  @override
  State<AlmacenDashboardView> createState() => _AlmacenDashboardViewState();
}

class _AlmacenDashboardViewState extends State<AlmacenDashboardView> {
  final _laboratoriosRepo = LaboratoriosRepository();
  int? _totalLaboratorios;
  bool _errorLaboratorios = false;
  bool _laboratoriosEnCarga = false;

  Future<void> _cargarLaboratorios() async {
    if (_laboratoriosEnCarga) return;
    _laboratoriosEnCarga = true;
    try {
      final labs = await _laboratoriosRepo.listar();
      if (mounted) {
        setState(() {
          _totalLaboratorios = labs.length;
          _errorLaboratorios = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _errorLaboratorios = true);
    } finally {
      _laboratoriosEnCarga = false;
    }
  }

  Future<void> _cargarResumen() => Future.wait([
    context.read<AlmacenViewModel>().cargarInventario(
      pedidosDesde: PeriodoPedidos.mesActual,
      pedidosHasta: PeriodoPedidos.finMes(PeriodoPedidos.mesActual),
      incluirArrastre: true,
    ),
    _cargarLaboratorios(),
  ]);

  Future<void> _abrirInventario([String filtro = 'TODOS']) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GestionInventarioAlmacenView(filtroInicial: filtro),
      ),
    );
    if (mounted) await _cargarResumen();
  }

  Future<void> _abrirLaboratorios() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const GestionLaboratoriosView()));
    if (mounted) await _cargarResumen();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cargarResumen();
    });
  }

  Future<void> _abrirSolicitudesAbastecimiento() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SolicitudesAbastecimientoView()),
    );
    if (mounted) {
      await context.read<AlmacenViewModel>().cargarInventario(
        pedidosDesde: PeriodoPedidos.mesActual,
        pedidosHasta: PeriodoPedidos.finMes(PeriodoPedidos.mesActual),
        incluirArrastre: true,
      );
    }
  }

  Future<void> _abrirEscanerCamara() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const EscanerGtinView()));
    if (mounted) await _cargarResumen();
  }

  Future<void> _abrirRegistroMedicamento() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const RegistroMedicamentoView()));
    if (mounted) await _cargarResumen();
  }

  Future<void> _abrirIngresoLote(AlmacenLoaded loaded) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => IngresoLoteView(catalogo: loaded.catalogo),
      ),
    );
    if (mounted) await _cargarResumen();
  }

  @override
  Widget build(BuildContext context) {
    // También inicia la consulta si esta pantalla ya existía durante un hot reload.
    if (_totalLaboratorios == null &&
        !_errorLaboratorios &&
        !_laboratoriosEnCarga) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _cargarLaboratorios();
      });
    }
    final user = context.watch<AuthViewModel>().currentUser;
    final almacenVM = context.watch<AlmacenViewModel>();
    final state = almacenVM.state;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: SitraAppBar(
        colorModulo: AppColors.almacenColor,
        alto: DisenoAdaptable.altoCabecera(context),
        title: 'Almacén General',
        subtitle: 'Recepción, Lotes y Cadena de Frío',
      ),
      body: ContenidoAdaptable(
        anchoMaximo: 1100,
        padding: EdgeInsets.zero,
        child: SafeArea(
          child: RefreshIndicator(
            color: AppColors.almacenColor,
            onRefresh: _cargarResumen,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. BANNER DE BIENVENIDA Y ESTADO
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [AppColors.almacenColor, Color(0xFFBF360C)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.almacenColor.withOpacity(0.3),
                          blurRadius: 12,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Wrap(
                                alignment: WrapAlignment.start,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  Icon(
                                    Icons.inventory_2_rounded,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                                  Text(
                                    'ALMACÉN DE LA CLÍNICA',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Bienvenido, ${user?.nombre ?? "Responsable de Almacén"}',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Recepción de guías, ingreso de lotes al sistema y despacho hacia Farmacia Central.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white.withOpacity(0.9),
                          ),
                        ),
                      ],
                    ),
                  ),

                  AvisosPendientes(
                    ambito: 'ALMACEN',
                    color: AppColors.almacenColor,
                    revision: state,
                    onAbrir: (_) => _abrirSolicitudesAbastecimiento(),
                  ),

                  const SizedBox(height: 20),

                  // 2. MÉTRICAS OPERATIVAS REALES DE ALMACÉN
                  SeccionMenu(
                    color: AppColors.almacenColor,
                    titulo: 'Estado del Almacén General',
                    icono: Icons.warehouse_outlined,

                    children: [
                      if (state is AlmacenLoaded) ...[
                        CuadriculaPanel(
                          esResumen: true,
                          children: [
                            _buildMetricCard(
                              title: 'Medicamentos con stock',
                              value:
                                  '${state.inventario.where((i) => i.areaCodigo == 'ALMACEN' && i.cantidad > 0).map((i) => i.medicamento.id).toSet().length}',
                              subtitle: 'Existencias actuales',
                              icon: Icons.medication_outlined,
                              onTap: () => _abrirInventario('CON_STOCK'),
                            ),
                            _buildMetricCard(
                              title: 'Laboratorios',
                              value: _errorLaboratorios
                                  ? '—'
                                  : _totalLaboratorios?.toString() ?? '…',
                              subtitle: _errorLaboratorios
                                  ? 'No se pudo actualizar'
                                  : 'Catálogo registrado',
                              icon: Icons.science_outlined,
                              onTap: _abrirLaboratorios,
                            ),
                            _buildMetricCard(
                              title: 'Alertas FEFO',
                              acento: PaletaAlertasStock.fefo,
                              fondo: PaletaAlertasStock.fefoFondo,
                              value: '${state.lotesCriticos}',
                              subtitle: 'Lotes que vencen en 1–30 días',
                              icon: Icons.event_busy_outlined,
                              onTap: () => _abrirInventario('FEFO'),
                            ),
                            _buildMetricCard(
                              title: 'Cadena de frío',
                              acento: PaletaAlertasStock.frio,
                              fondo: PaletaAlertasStock.frioFondo,
                              value: '${state.articulosCadenaFrio}',
                              subtitle: 'Lotes refrigerados',
                              icon: Icons.ac_unit_rounded,
                              onTap: () => _abrirInventario('FRIO'),
                            ),
                          ],
                        ),
                      ] else if (state is AlmacenLoading) ...[
                        const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: CircularProgressIndicator(
                              color: AppColors.almacenColor,
                            ),
                          ),
                        ),
                      ] else ...[
                        const Text('Sin datos disponibles'),
                      ],
                    ],
                  ),
                  const SizedBox(height: 24),

                  // 3. ACCIONES RÁPIDAS
                  SeccionMenu(
                    color: AppColors.almacenColor,
                    titulo: 'Operaciones de Almacén',
                    icono: Icons.inventory_2_outlined,

                    children: [
                      CuadriculaPanel(
                        children: [
                          BotonModulo(
                            color: AppColors.almacenColor,
                            nombre: 'Registrar medicamento',
                            icono: Icons.medication_outlined,
                            onTap: _abrirRegistroMedicamento,
                          ),
                          BotonModulo(
                            color: AppColors.almacenColor,
                            nombre: 'Escanear medicamento',
                            icono: Icons.qr_code_scanner_rounded,
                            onTap: _abrirEscanerCamara,
                          ),
                          BotonModulo(
                            color: AppColors.almacenColor,
                            nombre: 'Ingresar lote',
                            icono: Icons.playlist_add_rounded,
                            onTap: state is AlmacenLoaded
                                ? () => _abrirIngresoLote(state)
                                : null,
                          ),
                          BotonModulo(
                            color: AppColors.almacenColor,
                            nombre: 'Abastecimiento de Farmacia',
                            icono: Icons.inventory_2_outlined,
                            onTap: _abrirSolicitudesAbastecimiento,
                          ),

                          BotonModulo(
                            color: AppColors.almacenColor,
                            nombre: 'Kardex',
                            icono: Icons.menu_book_outlined,
                            onTap: () => _abrirInventario(),
                          ),
                          BotonModulo(
                            color: AppColors.almacenColor,
                            nombre: 'Gestionar laboratorios',
                            icono: Icons.science_outlined,
                            onTap: _abrirLaboratorios,
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required VoidCallback onTap,
    Color? acento,
    Color? fondo,
  }) {
    final color = acento ?? AppColors.almacenColor;
    return Material(
      color: fondo ?? color.withValues(alpha: .06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: color.withValues(alpha: .20)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 158),
          child: Stack(
            children: [
              Positioned(
                top: 16,
                right: -12,
                child: ExcludeSemantics(
                  child: IgnorePointer(
                    child: Icon(
                      icon,
                      size: 106,
                      color: color.withValues(alpha: .09),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(icon, color: color, size: 24),
                        const Spacer(),
                        Icon(
                          Icons.arrow_forward_rounded,
                          color: color,
                          size: 18,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                    const SizedBox(height: 5),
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
          ),
        ),
      ),
    );
  }
}
