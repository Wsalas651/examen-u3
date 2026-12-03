import '../../../../core/utils/periodo_pedidos.dart';
import '../../../fichas/domain/entities/ficha_catalogo_entities.dart';
import '../../../../core/services/notification_service.dart';
import 'package:flutter/material.dart';
import '../../../../core/widgets/avisos_pendientes.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/menu_modulos.dart';
import 'package:provider/provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/sitra_app_bar.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../almacen/presentation/states/almacen_state.dart';
import '../../../almacen/domain/entities/pedido_abastecimiento_entity.dart';
import '../../../almacen/presentation/viewmodels/almacen_viewmodel.dart';
import '../../../almacen/presentation/views/crear_solicitud_abastecimiento_view.dart';
import '../../../almacen/presentation/views/solicitudes_abastecimiento_view.dart';
import '../../../almacen/presentation/views/stock_ubicaciones_view.dart';
import '../../../fichas/data/repositories/fichas_repository.dart';
import '../../../fichas/presentation/views/fichas_listado_view.dart';
import '../../../fichas/presentation/views/historial_farmacia_view.dart';

class FarmaciaDashboardView extends StatefulWidget {
  const FarmaciaDashboardView({super.key});

  @override
  State<FarmaciaDashboardView> createState() => _FarmaciaDashboardViewState();
}

class _FarmaciaDashboardViewState extends State<FarmaciaDashboardView>
    with WidgetsBindingObserver {
  final FichasRepository _fichasRepo = FichasRepository();
  int _revisionAvisos = 0;
  int _fichasPendientes = 0;

  int _revisionPush = 0, _revisionConsulta = 0;
  void _alNuevoAviso() {
    final revision = NotificationService.instance.revision;
    if (!mounted || revision == _revisionPush) return;
    _revisionPush = revision;
    _cargarAbastecimientoInicio();
    _cargarResumenFichas();
  }

  @override
  void dispose() {
    NotificationService.instance.removeListener(_alNuevoAviso);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _revisionPush = NotificationService.instance.revision;
    NotificationService.instance.addListener(_alNuevoAviso);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _cargarAbastecimientoInicio();
      _cargarResumenFichas();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _cargarAbastecimientoInicio();
      _cargarResumenFichas();
    }
  }

  Future<void> _cargarAbastecimientoInicio() async {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    await context.read<AlmacenViewModel>().cargarInventario(
      pedidosDesde: PeriodoPedidos.mesActual,
      pedidosHasta: PeriodoPedidos.finMes(PeriodoPedidos.mesActual),
      incluirArrastre: true,
    );
  }

  Future<void> _cargarResumenFichas() async {
    final revision = ++_revisionConsulta;
    try {
      final pagina = await _fichasRepo.consultarPaginaFichas(
        limite: 1,
        filtros: FiltrosListadoFichas(
          fechaInicio: PeriodoPedidos.mesActual,
          fechaFin: PeriodoPedidos.finMes(PeriodoPedidos.mesActual),
        ),
        incluirArrastre: true,
      );
      if (!mounted || revision != _revisionConsulta) return;
      final resumen = pagina.resumen;
      setState(() {
        _revisionAvisos++;
        _fichasPendientes =
            (resumen['SOLICITADO'] ?? 0) +
            (resumen['EN_PREPARACION'] ?? 0) +
            (resumen['LISTO_PARA_RECOJO'] ?? 0);
      });
    } catch (_) {}
  }

  Future<void> _abrirAtencionFichas({
    String? estadoInicial,
    String? areaInicial,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FichasListadoView(
          estadoInicial: estadoInicial,
          areaInicial: areaInicial,
        ),
      ),
    );
    if (!mounted) return;
    _cargarAbastecimientoInicio();
    _cargarResumenFichas();
  }

  void _abrirCrearSolicitud() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const CrearSolicitudAbastecimientoView(),
      ),
    );
  }

  Future<void> _abrirMisSolicitudes({
    String? estadoInicial,
    String origenInicial = 'SOLICITUD_FARMACIA',
    bool soloPorCompletarInicial = false,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SolicitudesAbastecimientoView(
          esModoFarmacia: true,
          estadoInicial: estadoInicial,
          origenInicial: origenInicial,
          soloPorCompletarInicial: soloPorCompletarInicial,
        ),
      ),
    );
    if (mounted) {
      await _cargarAbastecimientoInicio();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthViewModel>().currentUser;
    final almacenVM = context.watch<AlmacenViewModel>();
    final state = almacenVM.state;

    // Abastecimiento: solicitudes de Farmacia y envíos iniciados por Almacén.
    final pedidos = state is AlmacenLoaded
        ? state.solicitudes
              .where(
                (s) =>
                    const {
                      'SOLICITUD_FARMACIA',
                      'TRASLADO_ALMACEN',
                    }.contains(s.iniciativa) &&
                    PeriodoPedidos.incluye(
                      s.iniciativa == 'TRASLADO_ALMACEN'
                          ? s.fechaDespacho ?? s.fechaSolicitud
                          : s.fechaSolicitud,
                      s.esEnCurso,
                      PeriodoPedidos.mesActual,
                      PeriodoPedidos.finMes(PeriodoPedidos.mesActual),
                    ),
              )
              .toList()
        : null;
    String contar(bool Function(PedidoAbastecimientoEntity) coincide) =>
        pedidos == null ? '—' : '${pedidos.where(coincide).length}';
    final origenPorRecibir =
        pedidos != null &&
            pedidos.any(
              (s) =>
                  s.iniciativa == 'TRASLADO_ALMACEN' &&
                  s.esListo &&
                  !s.confirmadoFarmacia,
            ) &&
            !pedidos.any(
              (s) =>
                  s.iniciativa == 'SOLICITUD_FARMACIA' &&
                  s.esListo &&
                  !s.confirmadoFarmacia,
            )
        ? 'TRASLADO_ALMACEN'
        : 'SOLICITUD_FARMACIA';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: SitraAppBar(
        colorModulo: AppColors.farmaciaColor,
        alto: DisenoAdaptable.altoCabecera(context),
        title: 'Farmacia Clínica',
        subtitle: 'Dispensación y Reposición Inter-Áreas',
      ),
      body: ContenidoAdaptable(
        anchoMaximo: 1100,
        padding: EdgeInsets.zero,
        child: SafeArea(
          child: RefreshIndicator(
            color: AppColors.farmaciaColor,
            onRefresh: () async {
              await Future.wait([
                _cargarAbastecimientoInicio(),
                _cargarResumenFichas(),
              ]);
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Banner de Farmacia
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [AppColors.farmaciaColor, Color(0xFF004D40)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.farmaciaColor.withOpacity(0.25),
                          blurRadius: 12,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.18),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Wrap(
                                alignment: WrapAlignment.start,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  Icon(
                                    Icons.local_pharmacy_rounded,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                                  Text(
                                    'VENTANILLA & DISPENSACIÓN',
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
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.amberAccent.withOpacity(0.9),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '$_fichasPendientes Pendiente(s)',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1A1A2E),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Bienvenido, ${user?.nombre ?? "Químico Farmacéutico"}',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Gestión de pedidos de medicamentos e insumos y abastecimiento entre áreas.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white.withOpacity(0.9),
                          ),
                        ),
                      ],
                    ),
                  ),

                  AvisosPendientes(
                    ambito: 'FARMACIA',
                    color: AppColors.farmaciaColor,
                    revision: _revisionAvisos,
                    onAbrir: (grupo) => _abrirAtencionFichas(
                      estadoInicial: 'SOLICITADO',
                      areaInicial: grupo.areaCodigo,
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Métricas de atención
                  SeccionMenu(
                    color: AppColors.almacenColor,
                    titulo: 'Pedidos con Almacén',
                    icono: Icons.inventory_2_outlined,

                    children: [
                      CuadriculaPanel(
                        esResumen: true,
                        children: [
                          _buildMetricCard(
                            title: 'Pendientes',
                            value: contar((s) => s.esPendiente),
                            icon: Icons.mark_email_unread_outlined,
                            onTap: () => _abrirMisSolicitudes(
                              estadoInicial: 'PENDIENTES',
                            ),
                          ),
                          _buildMetricCard(
                            title: 'En preparación',
                            value: contar((s) => s.esEnPreparacion),
                            icon: Icons.inventory_2_outlined,
                            onTap: () => _abrirMisSolicitudes(
                              estadoInicial: 'EN_PREPARACION',
                            ),
                          ),
                          _buildMetricCard(
                            title: 'Por recibir',
                            value: contar(
                              (s) => s.esListo && !s.confirmadoFarmacia,
                            ),
                            icon: Icons.local_shipping_outlined,
                            onTap: () => _abrirMisSolicitudes(
                              estadoInicial: 'LISTO',
                              origenInicial: origenPorRecibir,
                            ),
                          ),
                          _buildMetricCard(
                            title: 'Total pendiente',
                            value: contar((s) => s.esEnCurso),
                            icon: Icons.folder_copy_outlined,
                            destacado: true,
                            onTap: () => _abrirMisSolicitudes(
                              soloPorCompletarInicial: true,
                              origenInicial: origenPorRecibir,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // Acciones directas
                  SeccionMenu(
                    color: AppColors.farmaciaColor,
                    titulo: 'Operaciones de Farmacia',
                    icono: Icons.local_pharmacy_outlined,

                    children: [
                      CuadriculaPanel(
                        children: [
                          BotonModulo(
                            color: AppColors.farmaciaColor,
                            nombre: 'Solicitar a Almacén',
                            icono: Icons.add_shopping_cart_rounded,
                            onTap: _abrirCrearSolicitud,
                          ),
                          BotonModulo(
                            color: AppColors.farmaciaColor,
                            nombre: 'Solicitudes y recepción',
                            icono: Icons.download_done_rounded,
                            onTap: _abrirMisSolicitudes,
                          ),
                          BotonModulo(
                            color: AppColors.farmaciaColor,
                            nombre: 'Atender pedidos de áreas',
                            icono: Icons.fact_check_rounded,
                            onTap: () => _abrirAtencionFichas(),
                          ),
                          BotonModulo(
                            color: AppColors.farmaciaColor,
                            nombre: 'Mi historial de fichas',
                            icono: Icons.history_rounded,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const HistorialFarmaciaView(),
                              ),
                            ),
                          ),
                          BotonModulo(
                            color: AppColors.farmaciaColor,
                            nombre: 'Consultar existencias',
                            icono: Icons.warehouse_outlined,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const StockUbicacionesView(
                                  mostrarKardex: false,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 40),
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
    required IconData icon,
    required VoidCallback onTap,
    bool destacado = false,
  }) {
    const color = AppColors.almacenColor;
    final tinta = destacado ? Colors.white : color;
    return Semantics(
      button: true,
      child: Material(
        color: destacado ? color : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: color.withValues(alpha: .20)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              if (destacado)
                Positioned(
                  right: -14,
                  top: -6,
                  child: ExcludeSemantics(
                    child: IgnorePointer(
                      child: Icon(
                        icon,
                        size: 108,
                        color: Colors.white.withValues(alpha: .14),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: tinta.withValues(
                              alpha: destacado ? .18 : .10,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(icon, color: tinta, size: 22),
                        ),
                        const Spacer(),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: tinta,
                          size: 20,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: tinta,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: destacado ? Colors.white : AppColors.textPrimary,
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
