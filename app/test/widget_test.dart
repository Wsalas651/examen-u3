import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitra_luz/core/routes/app_router.dart';
import 'package:sitra_luz/features/almacen/data/repositories/almacen_repository_impl.dart';
import 'package:sitra_luz/features/almacen/presentation/viewmodels/almacen_viewmodel.dart';
import 'package:sitra_luz/features/auth/data/repositories/mock_auth_repository.dart';
import 'package:sitra_luz/features/auth/presentation/viewmodels/auth_viewmodel.dart';
import 'package:sitra_luz/main.dart';

void main() {
  testWidgets('SITRA-Luz app renders login screen correctly', (
    WidgetTester tester,
  ) async {
    final mockRepository = MockAuthRepository();
    final authViewModel = AuthViewModel(repository: mockRepository);
    final almacenViewModel = AlmacenViewModel(
      repository: AlmacenRepositoryImpl(),
    );
    final router = createRouter(authViewModel);
    addTearDown(router.dispose);
    addTearDown(authViewModel.dispose);
    addTearDown(almacenViewModel.dispose);

    await tester.pumpWidget(
      SitraLuzApp(
        authViewModel: authViewModel,
        almacenViewModel: almacenViewModel,
        router: router,
      ),
    );
    await tester.pumpAndSettle();

    // Verifica que el logo y título principal aparezcan
    expect(
      find.image(const AssetImage('assets/branding/logo_login.png')),
      findsOneWidget,
    );
    expect(find.text('Iniciar Sesión'), findsOneWidget);
    expect(find.text('INGRESAR'), findsOneWidget);
  });
}
