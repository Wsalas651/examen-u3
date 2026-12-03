import 'dashboard_supervision_view.dart';
import '../../../almacen/presentation/views/solicitudes_abastecimiento_view.dart';
import 'package:flutter/material.dart';
import '../../../dashboard_almacen/presentation/views/gestion_inventario_almacen_view.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../../../core/widgets/sitra_app_bar.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../almacen/presentation/views/diferencias_abastecimiento_view.dart';

class JefaturaDashboardView extends StatelessWidget {
  const JefaturaDashboardView({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthViewModel>().currentUser;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: SitraAppBar(
        alto: DisenoAdaptable.altoCabecera(context),
        title: 'Jefatura de Farmacia',
        colorModulo: AppColors.jefaturaColor,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: ContenidoAdaptable(
            anchoMaximo: 1100,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.jefaturaColor, Color(0xFF0F264A)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: .15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.verified_user_outlined,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'JEFATURA DE FARMACIA',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Bienvenido, ${user?.nombre ?? "Jefatura"}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                SeccionMenu(
                  titulo: 'Consultas de supervisión',
                  icono: Icons.manage_search_rounded,
                  color: AppColors.jefaturaColor,

                  children: [
                    CuadriculaPanel(
                      children: [
                        BotonModulo(
                          color: AppColors.jefaturaColor,
                          nombre: 'Dashboard de supervisión',
                          icono: Icons.insights_rounded,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const DashboardSupervisionView(),
                            ),
                          ),
                        ),
                        BotonModulo(
                          color: AppColors.jefaturaColor,
                          nombre: 'Supervisar pedidos',
                          icono: Icons.fact_check_outlined,
                          onTap: () =>
                              context.push('/fichas?vista=JEFATURA_FARMACIA'),
                        ),
                        BotonModulo(
                          color: AppColors.jefaturaColor,
                          nombre: 'Kardex',
                          icono: Icons.menu_book_outlined,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  const GestionInventarioAlmacenView(
                                    soloLectura: true,
                                  ),
                            ),
                          ),
                        ),
                        BotonModulo(
                          color: AppColors.jefaturaColor,
                          nombre: 'Consultar kits por área',
                          icono: Icons.medical_services_outlined,
                          onTap: () =>
                              context.push('/kits?vista=JEFATURA_FARMACIA'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                SeccionMenu(
                  titulo: 'Historial y auditoría',
                  icono: Icons.policy_outlined,
                  color: AppColors.jefaturaColor,

                  children: [
                    CuadriculaPanel(
                      children: [
                        BotonModulo(
                          color: AppColors.jefaturaColor,
                          nombre: 'Historial de Almacén',
                          icono: Icons.local_shipping_outlined,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  const SolicitudesAbastecimientoView(
                                    soloLectura: true,
                                  ),
                            ),
                          ),
                        ),
                        BotonModulo(
                          color: AppColors.jefaturaColor,
                          nombre: 'Reportes y diferencias',
                          icono: Icons.rule_folder_outlined,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  const DiferenciasAbastecimientoView(
                                    soloLectura: true,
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
    );
  }
}
