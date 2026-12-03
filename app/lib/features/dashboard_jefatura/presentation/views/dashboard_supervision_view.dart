import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/services/periodo_consulta_pedidos.dart';
import '../../../../core/utils/periodo_pedidos.dart';
import '../../../../core/utils/fecha_peru.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/tema_area.dart';
import '../../../../core/theme/tema_pedidos.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../../../core/widgets/selector_catalogo.dart';
import '../../../../core/widgets/filtro_mes_pedidos.dart';
import '../../../../core/widgets/filtros_fecha_pedidos.dart';
import '../../../../core/widgets/mensajes_app.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../fichas/data/repositories/fichas_repository.dart';
import '../../data/dashboard_repository.dart';
import '../widgets/graficos_supervision.dart';
import 'detalle_dashboard_view.dart';

class DashboardSupervisionView extends StatefulWidget {
  const DashboardSupervisionView({super.key});
  @override
  State<DashboardSupervisionView> createState() => _SupervisionState();
}

class _SupervisionState extends State<DashboardSupervisionView> {
  final _repo = const DashboardJefaturaRepository();
  final _periodo = PeriodoConsultaPedidos.instance;
  Map<String, dynamic>? _datos;
  String? _area, _error, _usuario;
  DateTime? _inicio, _fin;
  bool _cargando = true, _listo = false;
  int _revision = 0, _barra = 5;
  int? _sector;
  static const _color = AppColors.jefaturaColor;
  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  Future<void> _iniciar() async {
    _usuario = context.read<AuthViewModel>().currentUser?.uid;
    await _periodo.prepararUsuario(_usuario);
    if (!mounted || _periodo.usuarioId != _usuario) return;
    _listo = true;
    _periodo.addListener(_cambio);
    _cambio();
  }

  void _cambio() {
    if (!mounted || _periodo.usuarioId != _usuario) return;
    _inicio = _periodo.inicio;
    _fin = _periodo.fin;
    _cargar();
  }

  @override
  void dispose() {
    _periodo.removeListener(_cambio);
    super.dispose();
  }

  Future<void> _aplicar(DateTime? inicio, DateTime? fin) async {
    if (!_listo || _periodo.usuarioId != _usuario) return;
    final ok = await _periodo.cambiar(inicio, fin);
    if (!ok && mounted) {
      MensajesApp.mostrar(
        context,
        'Período aplicado. No se pudo sincronizar con tu cuenta.',
      );
    }
  }

  Future<void> _cargar() async {
    if (!_listo) return;
    final revision = ++_revision;
    final anteriores = filasDashboard(_datos?['barras']);
    final mesAnterior = _barra >= 0 && _barra < anteriores.length
        ? anteriores[_barra]['mes']
        : null;
    setState(() {
      _cargando = true;
      _error = null;
      _sector = null;
    });
    try {
      final rango = PeriodoPedidos.limites(_inicio, _fin);
      final datos = await _repo.consultar(rango.inicio, rango.fin, area: _area);
      if (!mounted || revision != _revision) return;
      setState(() {
        _datos = datos;
        _cargando = false;
        final nuevas = filasDashboard(datos['barras']);
        final indice = nuevas.indexWhere((b) => b['mes'] == mesAnterior);
        _barra = indice >= 0 ? indice : nuevas.length - 1;
      });
    } catch (e) {
      if (mounted && revision == _revision) {
        setState(() {
          _cargando = false;
          _error = FichasRepository.mensajeError(e);
        });
      }
    }
  }

  Map<String, dynamic> _map(String clave) =>
      Map<String, dynamic>.from(_datos![clave] as Map);
  Future<void> _detalle(
    String tipo,
    String titulo, {
    String? estado,
    String? area,
    DateTime? inicio,
    DateTime? fin,
  }) async {
    final rango = PeriodoPedidos.limites(_inicio, _fin);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DetalleDashboardView(
          tipo: tipo,
          titulo: titulo,
          inicio: inicio ?? rango.inicio,
          fin: fin ?? rango.fin,
          estado: estado,
          area: area ?? _area,
        ),
      ),
    );
    if (mounted) await _cargar();
  }

  Widget _indicador(
    String titulo,
    String valor,
    String nota,
    IconData icono,
    VoidCallback onTap, {
    bool destacado = false,
  }) => Material(
    color: destacado ? _color : Colors.white,
    borderRadius: BorderRadius.circular(16),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Stack(
        children: [
          Positioned(
            right: -12,
            bottom: -12,
            child: IgnorePointer(
              child: Icon(
                icono,
                size: 105,
                color: (destacado ? Colors.white : _color).withValues(
                  alpha: .08,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      icono,
                      color: destacado ? Colors.white : _color,
                      size: 22,
                    ),
                    const Spacer(),
                    Icon(
                      Icons.north_east_rounded,
                      color: destacado ? Colors.white70 : _color,
                      size: 17,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  titulo,
                  style: TextStyle(
                    color: destacado ? Colors.white70 : _color,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  valor,
                  style: TextStyle(
                    color: destacado ? Colors.white : _color,
                    fontSize: destacado ? 27 : 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  nota,
                  style: TextStyle(
                    color: destacado ? Colors.white70 : AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  Widget _estados(
    String titulo,
    IconData icono,
    String tipo,
    Map<String, dynamic> datos,
    Map<String, (String, IconData)> opciones,
  ) {
    final estados = Map<String, dynamic>.from(datos['estados'] as Map);
    return SeccionMenu(
      titulo: titulo,
      icono: icono,
      color: _color,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${datos['total']} pedidos registrados',
                  style: const TextStyle(
                    color: _color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Ver todos',
                onPressed: () => _detalle(tipo, titulo),
                icon: const Icon(Icons.list_alt_outlined),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text(
            'Estados actuales de los pedidos registrados en el período.',
            style: TextStyle(fontSize: 11),
          ),
        ),
        CuadriculaPanel(
          esResumen: true,
          children: [
            for (final o in opciones.entries)
              _estado(
                o.value.$1,
                numeroDashboard(estados[o.key]),
                o.value.$2,
                () => _detalle(tipo, o.value.$1, estado: o.key),
                cancelado: o.key.startsWith('CANCEL'),
              ),
            for (final e in estados.entries.where(
              (e) => !opciones.containsKey(e.key),
            ))
              _estado(
                e.key,
                numeroDashboard(e.value),
                Icons.info_outline,
                () => _detalle(tipo, e.key, estado: e.key),
              ),
          ],
        ),
      ],
    );
  }

  Widget _estado(
    String titulo,
    int cantidad,
    IconData icono,
    VoidCallback onTap, {
    bool cancelado = false,
  }) {
    final color = cancelado ? AppColors.error : _color;
    return Material(
      color: color.withValues(alpha: .06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: .2)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: color.withValues(alpha: .2)),
                ),
                child: Icon(icono, size: 20, color: color),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$cantidad',
                      style: TextStyle(
                        color: color,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(titulo, style: const TextStyle(fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _aviso(String mensaje) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF3DB),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, color: Color(0xFF865900), size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(mensaje, style: const TextStyle(fontSize: 12))),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Theme(
    data: TemaPedidos.aplicar(context, 'JEFATURA_FARMACIA'),
    child: Builder(
      builder: (ctx) => Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Dashboard de supervisión'),
          actions: [
            FiltroMesPedidos(
              inicio: _inicio,
              fin: _fin,
              color: _color,
              habilitado: _listo && !_cargando,
              cargarMeses: () async => filasMeses(),
              onCambio: _aplicar,
            ),
            IconButton(
              tooltip: 'Actualizar indicadores',
              onPressed: _cargando ? null : _cargar,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: ContenidoAdaptable(
            padding: EdgeInsets.zero,
            child: RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  SeccionMenu(
                    titulo: PeriodoPedidos.etiqueta(_inicio, _fin),
                    icono: Icons.calendar_month_outlined,
                    color: _color,
                    children: [
                      FiltrosFechaPedidos(
                        inicio: _inicio,
                        fin: _fin,
                        color: _color,
                        habilitado: _listo,
                        onInicio: (v) => _aplicar(v, _fin),
                        onFin: (v) => _aplicar(_inicio, v),
                        onLimpiar: () => _aplicar(
                          PeriodoPedidos.mesActual,
                          PeriodoPedidos.finMes(PeriodoPedidos.mesActual),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SelectorCatalogo(
                        value: _area,
                        decoration: const InputDecoration(
                          labelText: 'Área clínica · fichas y consumo',
                          prefixIcon: Icon(Icons.apartment_outlined),
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('Todas las áreas'),
                          ),
                          for (final a in filasDashboard(
                            _datos?['catalogo_areas'],
                          ))
                            DropdownMenuItem(
                              value: '${a['codigo']}',
                              child: Text('${a['nombre']}'),
                            ),
                        ],
                        onChanged: (v) {
                          setState(() => _area = v);
                          _cargar();
                        },
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'El período cuenta actividad registrada en esas fechas, sin arrastre de pedidos del mes anterior.',
                        style: TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_cargando)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null)
                    SeccionMenu(
                      titulo: 'Consulta no disponible',
                      icono: Icons.cloud_off_outlined,
                      color: _color,
                      children: [
                        Text(_error!),
                        FilledButton.icon(
                          onPressed: _cargar,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Reintentar'),
                        ),
                      ],
                    )
                  else if (_datos != null)
                    ..._contenido(),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  List<DateTime> filasMeses() => (_datos?['meses'] as List? ?? [])
      .map((e) => DateTime.parse('$e'))
      .toList();
  List<Widget> _contenido() {
    final compras = _map('compras'),
        consumo = _map('consumo'),
        fichas = _map('fichas'),
        calidad = _map('calidad');
    final barras = filasDashboard(_datos!['barras']),
        areas = filasDashboard(_datos!['areas']);
    final faltantes = numeroDashboard(compras['sin_costo']),
        sinCosto = numeroDashboard(consumo['sin_costo']),
        sinValor = numeroDashboard(consumo['sin_valor']);
    final sinDetalle = numeroDashboard(calidad['entregas_sin_detalle']);
    final sinFecha = numeroDashboard(calidad['entregadas_sin_fecha']);
    final barra = barras.isEmpty
        ? null
        : barras[_barra.clamp(0, barras.length - 1)];
    final stock = _map('stock');
    return [
      _indicador(
        'Compras registradas en Almacén',
        solesDashboard(compras['importe']),
        '${compras['ingresos']} ingresos de compra${faltantes > 0 ? ' · importe parcial' : ''}',
        Icons.shopping_bag_outlined,
        () => _detalle('COMPRAS', 'Compras registradas'),
        destacado: true,
      ),
      const SizedBox(height: 12),
      CuadriculaPanel(
        esResumen: true,
        children: [
          _indicador(
            'Consumo al costo',
            solesDashboard(consumo['costo']),
            sinCosto > 0 || sinDetalle > 0 || sinFecha > 0
                ? 'Valoración incompleta'
                : '${consumo['unidades']} und. netas recibidas',
            Icons.medical_services_outlined,
            () => _detalle('CONSUMO', 'Consumo al costo'),
          ),
          _indicador(
            'Pedidos de áreas',
            '${fichas['total']}',
            'Todas las fichas con área destino',
            Icons.assignment_outlined,
            () => _detalle('FICHAS', 'Pedidos de áreas'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (faltantes > 0)
        _aviso(
          '$faltantes ingresos sin costo histórico completo. Compras muestra únicamente el importe conocido.',
        ),
      if (sinCosto > 0 || sinValor > 0 || sinDetalle > 0 || sinFecha > 0)
        _aviso(
          'Valoración incompleta: $sinCosto movimientos sin costo, $sinValor sin precio aplicado y $sinDetalle entregas sin desglose histórico de lotes. No se sustituyen por precios actuales.',
        ),
      if (numeroDashboard(calidad['entregadas_sin_fecha']) > 0)
        _aviso(
          '${calidad['entregadas_sin_fecha']} fichas entregadas no conservan fecha de recepción. Su consumo no se asigna a un mes por suposición.',
        ),
      if (numeroDashboard(calidad['ingresos_sin_clasificacion']) > 0)
        _aviso(
          '${calidad['ingresos_sin_clasificacion']} ingresos no conservan su clasificación de compra o donación. No se incluyen como compras por suposición.',
        ),
      if (numeroDashboard(calidad['lotes_sin_ingreso_auditable']) > 0)
        _aviso(
          '${calidad['lotes_sin_ingreso_auditable']} lotes sin ingreso original auditable. No se inventa su valor de compra.',
        ),
      SeccionMenu(
        titulo: 'Compras por mes',
        icono: Icons.bar_chart_rounded,
        color: _color,
        children: [
          if (barra != null) ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PeriodoPedidos.nombreMes(
                          DateTime.parse('${barra['mes']}'),
                        ),
                        style: const TextStyle(fontSize: 13),
                      ),
                      Text(
                        solesDashboard(barra['importe']),
                        style: const TextStyle(
                          fontSize: 24,
                          color: _color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${barra['ingresos']} ingresos${numeroDashboard(barra['sin_costo']) > 0 ? ' · valoración parcial' : ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Ver ingresos de este mes',
                  onPressed: () {
                    final m = DateTime.parse('${barra['mes']}');
                    _detalle(
                      'COMPRAS',
                      'Compras del mes',
                      inicio: m,
                      fin: PeriodoPedidos.finMes(m),
                    );
                  },
                  icon: const Icon(Icons.receipt_long_outlined),
                ),
              ],
            ),
            const SizedBox(height: 12),
            BarrasCompras(
              meses: barras,
              seleccionado: _barra,
              onSelected: (i) => setState(() => _barra = i),
            ),
            const SizedBox(height: 8),
            const Text(
              'Seis meses hasta el final del período. Toca una barra para consultar su importe.',
              style: TextStyle(fontSize: 11),
            ),
          ] else
            const Text('No hay compras registradas.'),
        ],
      ),
      const SizedBox(height: 16),
      _estados(
        'Pedidos de áreas del período',
        Icons.assignment_outlined,
        'FICHAS',
        fichas,
        const {
          'SOLICITADO': ('Pendientes', Icons.mark_email_unread_outlined),
          'EN_PREPARACION': ('En preparación', Icons.inventory_2_outlined),
          'LISTO_PARA_RECOJO': (
            'Listos para recoger',
            Icons.fact_check_outlined,
          ),
          'ENTREGADO': ('Entregados', Icons.verified_outlined),
          'CANCELADO': ('Cancelados', Icons.cancel_outlined),
        },
      ),
      const SizedBox(height: 16),
      SeccionMenu(
        titulo: 'Pedidos por área',
        icono: Icons.donut_large_rounded,
        color: _color,
        children: [
          if (areas.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Sin pedidos registrados en este período.'),
            )
          else ...[
            DonaAreas(
              areas: areas,
              seleccion: _sector,
              onSelected: (i) =>
                  setState(() => _sector = _sector == i ? null : i),
            ),
            if (_sector != null)
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: _color.withValues(alpha: .06),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${areas[_sector!]['nombre']} · ${areas[_sector!]['cantidad']} pedidos · ${areas[_sector!]['porcentaje']}%',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Container(
              color: _color.withValues(alpha: .08),
              padding: const EdgeInsets.all(10),
              child: const Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Text(
                      'Área',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      'Cantidad',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      'Porcentaje',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            for (final a in areas.indexed)
              InkWell(
                onTap: () =>
                    setState(() => _sector = _sector == a.$1 ? null : a.$1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 4,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Row(
                          children: [
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: TemaArea.desde(
                                  '${a.$2['tema']}',
                                ).principal,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                '${a.$2['nombre']}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          '${a.$2['cantidad']}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          '${a.$2['porcentaje']}%',
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (_sector != null)
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () => _detalle(
                    'FICHAS',
                    'Pedidos del área',
                    area: '${areas[_sector!]['codigo']}',
                  ),
                  icon: const Icon(Icons.manage_search_rounded),
                  label: const Text('Consultar pedidos del área'),
                ),
              ),
          ],
          const SizedBox(height: 8),
          const Text(
            'Incluye fichas creadas por Farmacia y canceladas. Cantidad representa pedidos, no unidades.',
            style: TextStyle(fontSize: 11),
          ),
        ],
      ),
      const SizedBox(height: 16),
      _estados(
        'Pedidos de Farmacia a Almacén',
        Icons.local_shipping_outlined,
        'ABASTECIMIENTO',
        _map('abastecimiento'),
        const {
          'PENDIENTE': ('Pendientes', Icons.mark_email_unread_outlined),
          'EN_PREPARACION': ('En preparación', Icons.inventory_2_outlined),
          'POR_RECIBIR': ('Por recibir', Icons.local_shipping_outlined),
          'COMPLETADOS': ('Completados', Icons.verified_outlined),
          'CANCELADOS': ('Cancelados', Icons.cancel_outlined),
        },
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'Solo solicitudes iniciadas por Farmacia. Los envíos directos de Almacén no se suman.',
          style: TextStyle(fontSize: 11),
        ),
      ),
      const SizedBox(height: 8),
      SeccionMenu(
        titulo: 'Valoración del consumo',
        icono: Icons.payments_outlined,
        color: _color,
        children: [
          _filaValor(
            'Costo histórico${sinCosto > 0 || sinDetalle > 0 || sinFecha > 0 ? ' · parcial' : ''}',
            solesDashboard(consumo['costo']),
          ),
          _filaValor(
            'Valor de salida / cargo${sinValor > 0 || sinDetalle > 0 || sinFecha > 0 ? ' · parcial' : ''}',
            solesDashboard(consumo['valor']),
          ),
          _filaValor(
            'Margen bruto',
            sinDetalle > 0 || sinFecha > 0
                ? 'Sin valoración completa'
                : solesDashboard(consumo['margen']),
          ),
          const SizedBox(height: 8),
          const Text(
            'Consumo = recepción confirmada por el área. Las reversiones se restan en su fecha real. Valor de salida no equivale a dinero cobrado.',
            style: TextStyle(fontSize: 11),
          ),
          for (final a in filasDashboard(_datos!['consumo_areas']))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.apartment_outlined, color: _color),
                title: Text(
                  '${a['nombre']}',
                  style: const TextStyle(fontSize: 13),
                ),
                subtitle: Text(
                  'Costo ${solesDashboard(a['costo'])} · Cargo ${solesDashboard(a['valor'])}${numeroDashboard(a['sin_costo']) + numeroDashboard(a['sin_valor']) > 0 ? ' · parcial' : ''}',
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _detalle(
                  'CONSUMO',
                  'Consumo del área',
                  area: '${a['codigo']}',
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 16),
      SeccionMenu(
        titulo: 'Alertas actuales de inventario',
        icono: Icons.health_and_safety_outlined,
        color: _color,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Existencias actuales, independientes del período estadístico.',
              style: TextStyle(fontSize: 12),
            ),
          ),
          CuadriculaPanel(
            esResumen: true,
            children: [
              _estado(
                'Stock crítico',
                numeroDashboard(stock['critico']),
                Icons.inventory_outlined,
                () => _detalle('CRITICO', 'Stock crítico actual'),
              ),
              _estado(
                'Vencen en 30 días',
                numeroDashboard(stock['fefo']),
                Icons.event_outlined,
                () => _detalle('FEFO', 'Lotes próximos a vencer'),
              ),
              _estado(
                'Lotes vencidos',
                numeroDashboard(stock['vencidos']),
                Icons.event_busy_outlined,
                () => _detalle('VENCIDOS', 'Lotes vencidos'),
                cancelado: true,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Stock crítico cuenta producto por ubicación, según su umbral configurado: ${filasDashboard(stock['umbrales']).map((a) => '${a['area']} ≤ ${a['umbral']} und.').join(' · ')}.',
            style: const TextStyle(fontSize: 11),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Text(
        'Actualizado: ${_hora('${_datos!['calculado_en']}')}',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 11),
      ),
    ];
  }

  Widget _filaValor(String nombre, String valor) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(child: Text(nombre, style: const TextStyle(fontSize: 13))),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            valor,
            textAlign: TextAlign.end,
            style: const TextStyle(color: _color, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
  String _hora(String fecha) {
    final d = FechaPeru.calendario(DateTime.parse(fecha));
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} (Perú)';
  }
}
