import 'core/services/periodo_consulta_pedidos.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'core/routes/app_router.dart';
import 'core/services/notification_service.dart';
import 'core/theme/app_theme.dart';
import 'features/almacen/data/datasources/almacen_remote_datasource.dart';
import 'features/almacen/data/repositories/almacen_repository_impl.dart';
import 'features/almacen/data/services/medicamento_ia_service.dart';
import 'features/almacen/domain/repositories/almacen_repository.dart';
import 'features/almacen/presentation/viewmodels/almacen_viewmodel.dart';
import 'features/auth/data/datasources/auth_remote_datasource.dart';
import 'features/auth/data/repositories/auth_repository_impl.dart';
import 'features/auth/domain/repositories/auth_repository.dart';
import 'features/auth/domain/entities/user_entity.dart';
import 'features/auth/presentation/viewmodels/auth_viewmodel.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MedicamentoIaService.limpiarCredencialesLocalesAntiguas();

  // 1. Inicialización de Supabase (Base de Datos principal y Autenticación)
  if (SupabaseConfig.isConfigured) {
    try {
      await Supabase.initialize(
        url: SupabaseConfig.cleanUrl,
        anonKey: SupabaseConfig.supabaseAnonKey,
      );
      debugPrint(' Supabase inicializado exitosamente (BD & Auth activos).');
    } catch (e) {
      debugPrint(' Error al inicializar Supabase: $e');
    }
  } else {
    debugPrint(
      ' Credenciales de Supabase pendientes en lib/core/config/supabase_config.dart',
    );
  }

  // 2. Canal FCM: registro tras autenticar y permiso solicitado desde la bandeja.
  // Toda la persistencia, modelos relacionales y autenticación se gestionan 100% en Supabase.
  if (NotificationService.enableFirebaseSdk) {
    try {
      await Firebase.initializeApp();
      debugPrint(
        ' Firebase inicializado exitosamente (exclusivo para notificaciones FCM).',
      );
      if (NotificationService.enablePushNotifications) {
        await NotificationService.instance.initialize();
      } else {
        debugPrint(
          'FCM: SDK configurado; bandeja y envío automático pendientes.',
        );
      }
    } catch (e) {
      debugPrint(
        'ℹ️ Firebase Notifications en pausa o sin archivo de servicios: $e',
      );
    }
  } else {
    debugPrint(
      'ℹ️ Notificaciones Push (Firebase FCM) en pausa temporal. Toda la BD y Auth operan en Supabase.',
    );
  }

  // 3. Repositorios de Producción (100% Supabase)
  final AuthRepository authRepository = AuthRepositoryImpl(
    dataSource: AuthRemoteDataSource(),
  );
  final AlmacenRepository almacenRepository = AlmacenRepositoryImpl(
    dataSource: AlmacenRemoteDataSource(),
  );

  final authViewModel = AuthViewModel(repository: authRepository);
  final almacenViewModel = AlmacenViewModel(repository: almacenRepository);
  String? ultimoPerfil;
  authViewModel.addListener(() {
    final user = authViewModel.currentUser;
    PeriodoConsultaPedidos.instance.prepararUsuario(
      user?.activo == true ? user!.uid : null,
    );
    NotificationService.instance.bindUser(
      user?.activo == true ? user!.uid : null,
    );
    final perfil = user == null
        ? null
        : '${user.uid}:${user.rol.dbValue}:${user.areasAsignadas.join(',')}';
    if (perfil != ultimoPerfil) {
      ultimoPerfil = perfil;
      almacenViewModel.limpiarSesion();
    }
  });
  final router = createRouter(authViewModel);
  NotificationService.instance.openNotification = (id) =>
      router.go('/notificaciones?aviso=${Uri.encodeQueryComponent(id)}');

  runApp(
    SitraLuzApp(
      authViewModel: authViewModel,
      almacenViewModel: almacenViewModel,
      router: router,
    ),
  );
}

/// Widget raíz de la aplicación SITRA-Luz
class SitraLuzApp extends StatelessWidget {
  final AuthViewModel authViewModel;
  final AlmacenViewModel almacenViewModel;
  final GoRouter router;

  const SitraLuzApp({
    super.key,
    required this.authViewModel,
    required this.almacenViewModel,
    required this.router,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthViewModel>.value(value: authViewModel),
        ChangeNotifierProvider<AlmacenViewModel>.value(value: almacenViewModel),
      ],
      child: MaterialApp.router(
        scaffoldMessengerKey: NotificationService.instance.messengerKey,
        title: 'SITRA-Luz • Clínica La Luz',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.theme,
        routerConfig: router,
      ),
    );
  }
}
