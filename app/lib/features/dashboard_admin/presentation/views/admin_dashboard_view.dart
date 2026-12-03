import '../../../../core/theme/tema_pedidos.dart';
import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/utils/fecha_peru.dart';
import '../../../administracion/data/claves_ia_repository.dart';
import '../../../administracion/data/revision_claves_sesion.dart';
import '../../../administracion/presentation/views/detalle_clave_ia_view.dart';
import '../../../dashboard_almacen/presentation/views/gestion_inventario_almacen_view.dart';
import '../../../../core/theme/paleta_administracion.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../../../core/widgets/sitra_app_bar.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';

class AdminDashboardView extends StatefulWidget {
  const AdminDashboardView({super.key});
  @override
  State<AdminDashboardView> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboardView> {
  final _revisionClaves = RevisionClavesSesion.instance;
  Map<String, dynamic>? _resumen;
  String? _error;
  bool _cargando = true;
  int _revisionCarga = 0;
  @override
  void initState() {
    super.initState();
    _cargar();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_revisionClaves.iniciar());
    });
  }

  Future<void> _cargar() async {
    final revision = ++_revisionCarga;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final data = await Supabase.instance.client.rpc('resumen_inicio_admin');
      if (mounted && revision == _revisionCarga) {
        setState(() {
          _resumen = Map<String, dynamic>.from(data as Map);
          _cargando = false;
        });
      }
    } catch (_) {
      if (mounted && revision == _revisionCarga) {
        setState(() {
          _error = 'No se pudo cargar el resumen. Revisa tu conexión.';
          _cargando = false;
        });
      }
    }
  }

  Future<void> _abrirRuta(String ruta) async {
    await context.push(ruta);
    if (mounted) await _cargar();
  }

  Future<void> _kardex() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const GestionInventarioAlmacenView()),
    );
    if (mounted) await _cargar();
  }

  static const _red = PaletaAdministracion.principal;
  static const _modules = [
    _Module(
      'Gestionar usuarios',
      Icons.manage_accounts_rounded,
      '/admin/usuarios',
    ),
    _Module(
      'Gestionar áreas y financiamientos',
      Icons.settings_applications_rounded,
      '/admin/catalogos',
    ),
    _Module(
      'Gestionar profesionales',
      Icons.badge_outlined,
      '/admin/profesionales',
    ),
    _Module('Gestionar claves IA', Icons.key_rounded, '/admin/claves-ia'),
  ];

  static const _vistasPorRol = [
    _Module('Farmacia', Icons.local_pharmacy_rounded, '/farmacia'),
    _Module('Almacén', Icons.inventory_2_rounded, '/almacen'),
    _Module('Enfermería', Icons.health_and_safety_rounded, '/enfermeria'),
    _Module('Jefatura de Farmacia', Icons.analytics_rounded, '/jefatura'),
  ];

  Widget _seccion(
    BuildContext context,
    String titulo,
    IconData icono,
    List<_Module> modules,
  ) => SeccionMenu(
    titulo: titulo,
    icono: icono,
    color: _red,
    children: [
      CuadriculaPanel(
        children: [
          for (final module in modules)
            BotonModulo(
              color: _red,
              nombre: module.name,
              icono: module.icon,
              // Conservar el menú para volver con Atrás sin cerrar la sesión.
              onTap: () => _abrirRuta(module.route),
            ),
        ],
      ),
    ],
  );

  List<Map<String, dynamic>> _filas(String campo) =>
      (_resumen?[campo] as List? ?? [])
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
  Widget _metrica(String titulo, String campo, IconData icono, String ruta) =>
      Material(
        color: Color.lerp(_red, Colors.white, .96),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: _red.withValues(alpha: .15)),
        ),
        child: InkWell(
          onTap: () => _abrirRuta(ruta),
          child: Stack(
            children: [
              Positioned(
                right: -18,
                bottom: -20,
                child: IgnorePointer(
                  child: Icon(
                    icono,
                    size: 142,
                    color: _red.withValues(alpha: .11),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(icono, color: _red, size: 22),
                        ),
                        const Spacer(),
                        Icon(Icons.north_east_rounded, size: 16, color: _red),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${_resumen![campo]}',
                      style: const TextStyle(
                        color: _red,
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      titulo,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF3C2528),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
  List<Widget> _paneles() {
    if (_cargando) {
      return [
        const Padding(
          padding: EdgeInsets.all(22),
          child: Center(child: CircularProgressIndicator(color: _red)),
        ),
      ];
    }
    if (_error != null) {
      return [
        SeccionMenu(
          titulo: 'Resumen administrativo',
          icono: Icons.cloud_off_outlined,
          color: _red,
          children: [
            Text(_error!),
            FilledButton(onPressed: _cargar, child: const Text('Reintentar')),
          ],
        ),
      ];
    }
    if (_resumen == null) return [];
    final areas = _filas('usuarios_por_area');
    final maximo = areas.fold<int>(
      1,
      (s, a) => (a['cantidad'] as num).toInt() > s
          ? (a['cantidad'] as num).toInt()
          : s,
    );
    return [
      SeccionMenu(
        titulo: 'Resumen administrativo',
        icono: Icons.dashboard_outlined,
        color: _red,
        children: [
          CuadriculaPanel(
            esResumen: true,
            children: [
              _metrica(
                'Usuarios activos',
                'activos',
                Icons.person_outline_rounded,
                '/admin/usuarios?estado=ACTIVOS',
              ),
              _metrica(
                'Usuarios deshabilitados',
                'inactivos',
                Icons.person_off_outlined,
                '/admin/usuarios?estado=INACTIVOS',
              ),
              _metrica(
                'Áreas activas',
                'areas_activas',
                Icons.apartment_rounded,
                '/admin/catalogos?estado=ACTIVOS',
              ),
              _metrica(
                'Claves registradas',
                'claves',
                Icons.key_rounded,
                '/admin/claves-ia',
              ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 20),
      SeccionMenu(
        titulo: 'Usuarios activos por área',
        icono: Icons.bar_chart_rounded,
        color: _red,
        children: [
          for (final a in areas) _tarjetaArea(a, maximo),
          const SizedBox(height: 6),
          const Text(
            'Un usuario puede pertenecer a varias áreas. Toca una barra para consultar sus usuarios.',
            style: TextStyle(fontSize: 11),
          ),
        ],
      ),
      const SizedBox(height: 20),
      AnimatedBuilder(
        animation: _revisionClaves,
        builder: (_, __) => SeccionMenu(
          titulo: 'Estado de claves IA',
          icono: Icons.key_rounded,
          color: _red,
          accion: IconButton(
            tooltip: 'Comprobar claves',
            onPressed: _revisionClaves.comprobando
                ? null
                : () => _revisionClaves.iniciar(reintentar: true),
            icon: const Icon(Icons.sync_rounded, color: Colors.white),
          ),
          children: [
            if (_revisionClaves.comprobando) ...[
              const LinearProgressIndicator(color: _red),
              const SizedBox(height: 8),
              const Text(
                'Comprobando claves en segundo plano…',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
            ],
            if (_revisionClaves.error != null)
              Text(
                _revisionClaves.error!,
                style: const TextStyle(fontSize: 12),
              ),
            if (_filas('estado_claves').isEmpty)
              FilledButton.tonalIcon(
                onPressed: () => _abrirRuta('/admin/claves-ia'),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Añadir clave IA'),
              ),
            for (final c in _filas('estado_claves')) _tarjetaClave(c),
            const SizedBox(height: 6),
            const Text(
              'Se revisan al iniciar tu sesión. La conexión aceptada no garantiza cuota disponible ni resultados de OCR.',
              style: TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _tarjetaArea(Map<String, dynamic> area, int maximo) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: _red.withValues(alpha: .035),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: _red.withValues(alpha: .14)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _abrirRuta(
          '/admin/usuarios?estado=ACTIVOS&area=${Uri.encodeQueryComponent('${area['codigo']}')}',
        ),
        child: Stack(
          children: [
            Positioned(
              right: 42,
              bottom: -14,
              child: ExcludeSemantics(
                child: IgnorePointer(
                  child: Icon(
                    Icons.groups_rounded,
                    size: 98,
                    color: _red.withValues(alpha: .055),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.apartment_outlined,
                          color: _red,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${area['nombre']}',
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF3C2528),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        children: [
                          Text(
                            '${area['cantidad']}',
                            style: const TextStyle(
                              color: _red,
                              fontSize: 23,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Text(
                            'activos',
                            style: TextStyle(fontSize: 10, color: _red),
                          ),
                        ],
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: _red,
                        size: 18,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: (area['cantidad'] as num).toDouble() / maximo,
                      minHeight: 7,
                      color: _red,
                      backgroundColor: _red.withValues(alpha: .09),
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

  Widget _tarjetaClave(Map<String, dynamic> c) {
    final id = '${c['id']}';
    final resultado = _revisionClaves.resultados[id];
    final ocupado = _revisionClaves.enCurso.contains(id);
    final pendiente =
        _revisionClaves.comprobando && resultado == null && !ocupado;
    final estado = resultado != null
        ? resultado.estado
        : (c['estado_http'] as num?)?.toInt();
    final texto = ocupado
        ? 'Comprobando…'
        : pendiente
        ? 'Pendiente de comprobar'
        : resultado != null && estado == null
        ? 'No se pudo comprobar'
        : switch (estado) {
            null => 'Sin comprobar',
            >= 200 && < 300 => 'Conexión aceptada',
            400 || 401 || 403 => 'Credencial rechazada',
            429 => 'Límite temporal',
            408 => 'Tiempo de espera agotado',
            404 => 'Modelo no disponible',
            _ => 'Servicio no disponible',
          };
    final color = ocupado || pendiente || estado == null
        ? _red
        : estado >= 200 && estado < 300
        ? const Color(0xFF28724F)
        : estado == 429 || estado == 408
        ? const Color(0xFF956000)
        : _red;
    final fecha =
        resultado?.fecha ?? FechaPeru.interpretar(c['fecha_comprobacion']);
    final d = fecha == null ? null : FechaPeru.calendario(fecha);
    final estadoIcono = ocupado || pendiente
        ? Icons.sync_rounded
        : estado != null && estado >= 200 && estado < 300
        ? Icons.check_circle_outline_rounded
        : estado == 429 || estado == 408
        ? Icons.schedule_rounded
        : estado == null
        ? Icons.help_outline_rounded
        : Icons.error_outline_rounded;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: color.withValues(alpha: .23)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DetalleClaveIaView(clave: ClaveIa.fromMap(c)),
              ),
            );
            _revisionClaves.resultados.remove(id);
            if (mounted) await _cargar();
          },
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Colors.white,
                          Color.alphaBlend(
                            color.withValues(alpha: .075),
                            Colors.white,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: -12,
                bottom: -15,
                child: ExcludeSemantics(
                  child: IgnorePointer(
                    child: Transform.rotate(
                      angle: -.25,
                      child: Icon(
                        Icons.key_rounded,
                        size: 136,
                        color: color.withValues(alpha: .075),
                      ),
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
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: _red.withValues(alpha: .07),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: const Icon(
                            Icons.key_rounded,
                            color: _red,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${c['nombre']}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: _red.withValues(alpha: .075),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            c['activa'] == true ? 'Preferida' : 'Alternativa',
                            style: const TextStyle(
                              fontSize: 10,
                              color: _red,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 13),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Row(
                        children: [
                          Icon(estadoIcono, size: 19, color: color),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              texto,
                              style: TextStyle(
                                color: color,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 11),
                    Row(
                      children: [
                        const Icon(
                          Icons.access_time_rounded,
                          size: 15,
                          color: _red,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            d == null
                                ? 'Sin comprobación previa'
                                : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64545A),
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.arrow_forward_rounded,
                          size: 18,
                          color: _red,
                        ),
                      ],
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

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthViewModel>().currentUser;
    return Theme(
      data: TemaPedidos.aplicar(context, 'ADMINISTRADOR'),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: SitraAppBar(
          alto: DisenoAdaptable.altoCabecera(context),
          colorModulo: _red,
          title: 'Menú de administración',
          subtitle: 'Acceso a los módulos de SITRA-Luz',
          actions: [
            IconButton(
              tooltip: 'Actualizar resumen',
              onPressed: _cargando ? null : _cargar,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: ContenidoAdaptable(
            anchoMaximo: 1000,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: PaletaAdministracion.degradado,
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.admin_panel_settings_rounded,
                          color: Colors.white,
                          size: 32,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Bienvenido, ${user?.nombre ?? "Administrador"}',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Elige el módulo en el que deseas trabajar.',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  ..._paneles(),
                  const SizedBox(height: 20),
                  _seccion(
                    context,
                    'Administración',
                    Icons.admin_panel_settings_outlined,
                    _modules,
                  ),
                  const SizedBox(height: 20),
                  SeccionMenu(
                    titulo: 'Acción rápida',
                    icono: Icons.bolt_rounded,
                    color: _red,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: BotonModulo(
                          color: _red,
                          nombre: 'Kardex',
                          icono: Icons.menu_book_outlined,
                          onTap: _kardex,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _seccion(
                    context,
                    'Módulos del sistema',
                    Icons.badge_outlined,
                    _vistasPorRol,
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

class _Module {
  final String name;
  final IconData icon;
  final String route;
  const _Module(this.name, this.icon, this.route);
}
