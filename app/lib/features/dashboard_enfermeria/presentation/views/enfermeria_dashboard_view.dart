import '../../../../core/utils/periodo_pedidos.dart';
import '../../../../core/services/notification_service.dart';
import '../../../fichas/domain/entities/ficha_catalogo_entities.dart';
import 'package:flutter/material.dart';
import 'resumen_pedidos_areas.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../../../core/widgets/sitra_app_bar.dart';
import '../../../almacen/presentation/views/stock_ubicaciones_view.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../fichas/data/repositories/fichas_repository.dart';
import '../../../fichas/presentation/views/fichas_listado_view.dart';
import '../../../fichas/presentation/views/registro_ficha_view.dart';

class EnfermeriaDashboardView extends StatefulWidget {
  const EnfermeriaDashboardView({super.key});

  @override
  State<EnfermeriaDashboardView> createState() =>
      _EnfermeriaDashboardViewState();
}

class _EnfermeriaDashboardViewState extends State<EnfermeriaDashboardView>
    with WidgetsBindingObserver {
  final FichasRepository _fichasRepo = FichasRepository();

  List<ResumenPedidosArea> _resumenAreas = [];
  bool _cargandoAreas = true;
  String? _errorAreas;
  String? _nombreAreaReal;

  int _revisionPush = 0, _revisionConsulta = 0;
  void _alNuevoAviso() {
    final revision = NotificationService.instance.revision;
    if (!mounted || revision == _revisionPush) return;
    _revisionPush = revision;
    _cargarMetricasReales();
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
      _cargarMetricasReales();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) _cargarMetricasReales();
  }

  Future<void> _cargarMetricasReales() async {
    final revision = ++_revisionConsulta;
    setState(() {
      _cargandoAreas = true;
      _errorAreas = null;
    });
    try {
      final ctx = await _fichasRepo.obtenerContexto();
      final porArea = await Future.wait([
        for (final area in ctx.areas)
          _fichasRepo.consultarPaginaFichas(
            filtros: FiltrosListadoFichas(
              area: area.codigo,
              fechaInicio: PeriodoPedidos.mesActual,
              fechaFin: PeriodoPedidos.finMes(PeriodoPedidos.mesActual),
            ),
            incluirArrastre: true,
            limite: 1,
          ),
      ]);
      if (!mounted || revision != _revisionConsulta) return;

      setState(() {
        _cargandoAreas = false;
        _nombreAreaReal = ctx.areas.length == 1
            ? ctx.areas.first.nombre
            : '${ctx.areas.length} áreas asignadas';
        _resumenAreas = [
          for (var i = 0; i < ctx.areas.length; i++)
            (
              area: ctx.areas[i],
              pendientes: porArea[i].resumen['SOLICITADO'] ?? 0,
              enPreparacion: porArea[i].resumen['EN_PREPARACION'] ?? 0,
              listas: porArea[i].resumen['LISTO_PARA_RECOJO'] ?? 0,
            ),
        ];
      });
    } catch (_) {
      if (!mounted || revision != _revisionConsulta) return;
      setState(() {
        _cargandoAreas = false;
        _errorAreas = 'No se pudieron actualizar los pedidos.';
      });
    }
  }

  Future<void> _abrirNuevaFicha() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const RegistroFichaView()));
    if (mounted) {
      await _cargarMetricasReales();
    }
  }

  Future<void> _abrirListadoFichas({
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
    if (mounted) {
      await _cargarMetricasReales();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthViewModel>().currentUser;
    final areaAsignada =
        _nombreAreaReal ??
        ((user?.areasAsignadas.isNotEmpty ?? false)
            ? user!.areasAsignadas.first
            : 'Servicio Clínico');

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: SitraAppBar(
        colorModulo: AppColors.enfermeriaColor,
        alto: DisenoAdaptable.altoCabecera(context),
        title: 'Enfermería & Pisos',
        subtitle: 'Pedidos y trazabilidad del servicio',
      ),
      body: ContenidoAdaptable(
        anchoMaximo: 1100,
        padding: EdgeInsets.zero,
        child: SafeArea(
          child: RefreshIndicator(
            color: AppColors.enfermeriaColor,
            onRefresh: _cargarMetricasReales,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Banner de Enfermería
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [
                          AppColors.enfermeriaColor,
                          AppColors.enfermeriaOscuro,
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.enfermeriaColor.withValues(
                            alpha: 0.3,
                          ),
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
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Wrap(
                                alignment: WrapAlignment.start,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  const Icon(
                                    Icons.health_and_safety_rounded,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                                  Text(
                                    'SERVICIO: ${areaAsignada.toUpperCase()}',
                                    style: const TextStyle(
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
                          'Lic. ${user?.nombre.replaceAll("Lic. ", "") ?? "Enfermera Asignada"}',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Solicitud de medicamentos e insumos a Farmacia y seguimiento de fichas del área.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white.withValues(alpha: 0.9),
                          ),
                        ),
                      ],
                    ),
                  ),

                  ResumenPedidosAreas(
                    areas: _resumenAreas,
                    cargando: _cargandoAreas,
                    error: _errorAreas,
                    onActualizar: _cargarMetricasReales,
                    onAbrir: (area, estado) => _abrirListadoFichas(
                      estadoInicial: estado,
                      areaInicial: area,
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Módulos operativos reales
                  SeccionMenu(
                    color: AppColors.enfermeriaColor,
                    titulo: 'Operaciones del área',
                    icono: Icons.medical_services_outlined,

                    children: [
                      CuadriculaPanel(
                        children: [
                          BotonModulo(
                            color: AppColors.enfermeriaColor,
                            nombre: 'Registrar pedido',
                            icono: Icons.assignment_add,
                            onTap: _abrirNuevaFicha,
                          ),
                          BotonModulo(
                            color: AppColors.enfermeriaColor,
                            nombre: 'Consultar y recibir pedidos',
                            icono: Icons.fact_check_rounded,
                            onTap: () => _abrirListadoFichas(),
                          ),
                          BotonModulo(
                            color: AppColors.enfermeriaColor,
                            nombre: 'Gestionar kits del área',
                            icono: Icons.medical_services_outlined,
                            onTap: () => context.push('/kits?vista=ENFERMERIA'),
                          ),
                          BotonModulo(
                            color: AppColors.enfermeriaColor,
                            nombre: 'Consultar existencias',
                            icono: Icons.warehouse_outlined,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const StockUbicacionesView(
                                  puedeSolicitar: false,
                                ),
                              ),
                            ),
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
}
