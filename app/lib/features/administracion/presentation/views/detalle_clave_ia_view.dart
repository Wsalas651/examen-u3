import '../../../../core/utils/fecha_peru.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/paleta_administracion.dart';
import '../../../../core/widgets/diseno_adaptable.dart';
import '../../../../core/widgets/menu_modulos.dart';
import '../../../../core/widgets/mensajes_app.dart';
import '../../data/claves_ia_repository.dart';
import '../widgets/catalogo_estilo.dart';

/// Estadísticas administrativas sin acceso al valor de la credencial.
class DetalleClaveIaView extends StatefulWidget {
  final ClaveIa clave;
  final ClavesIaRepository? repositorio;
  const DetalleClaveIaView({super.key, required this.clave, this.repositorio});
  @override
  State<DetalleClaveIaView> createState() => _DetalleClaveIaViewState();
}

class _DetalleClaveIaViewState extends State<DetalleClaveIaView> {
  late final ClavesIaRepository _repo;
  Map<String, dynamic>? _datos;
  String? _error;
  bool _comprobando = false, _tokens = false;
  static const _rojo = PaletaAdministracion.principal;
  static const _pastel = PaletaAdministracion.pastel;

  ClaveIa get _clave => _datos?['clave'] is Map
      ? ClaveIa.fromMap(Map<String, dynamic>.from(_datos!['clave'] as Map))
      : widget.clave;

  @override
  void initState() {
    super.initState();
    _repo = widget.repositorio ?? ClavesIaRepository();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final data = await _repo.resumen(widget.clave.id);
      if (mounted) {
        setState(() {
          _datos = data;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = ClavesIaRepository.mensajeError(e));
    }
  }

  Future<void> _comprobar() async {
    if (_comprobando) return;
    setState(() => _comprobando = true);
    try {
      final estado = await _repo.comprobar(widget.clave.id);
      await _cargar();
      if (!mounted) return;
      MensajesApp.mostrar(
        context,
        estado == 200
            ? 'Conexión aceptada. La prueba no activa esta llave ni confirma la exactitud del OCR.'
            : _estado(estado),
        tipo: estado == 200 ? TipoMensaje.exito : TipoMensaje.advertencia,
      );
    } catch (e) {
      await _cargar();
      if (mounted) {
        MensajesApp.mostrar(
          context,
          ClavesIaRepository.mensajeError(e),
          tipo: TipoMensaje.error,
        );
      }
    } finally {
      if (mounted) setState(() => _comprobando = false);
    }
  }

  String _estado(int? estado) => switch (estado) {
    null => 'Sin comprobar',
    >= 200 && < 300 => 'Conexión aceptada',
    401 || 403 => 'Credencial rechazada',
    429 => 'Límite temporal alcanzado',
    404 => 'Modelo no disponible',
    408 => 'Tiempo de espera agotado',
    _ => 'Servicio no disponible',
  };

  String _fecha(Object? raw) {
    final f = FechaPeru.interpretar(raw);
    if (f == null) return 'Sin registro';
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(f.day)}/${dos(f.month)}/${f.year} · ${dos(f.hour)}:${dos(f.minute)}';
  }

  String _numero(num n) => n >= 1000000
      ? '${(n / 1000000).toStringAsFixed(1)} M'
      : n >= 1000
      ? '${(n / 1000).toStringAsFixed(1)} mil'
      : '$n';

  @override
  Widget build(BuildContext context) => Theme(
    data: CatalogoEstilo.tema(
      context,
    ).copyWith(scaffoldBackgroundColor: AppColors.background),
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Detalle de llave'),
        actions: [
          IconButton(
            onPressed: _comprobando ? null : _cargar,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Actualizar',
          ),
          PopupMenuButton<String>(
            tooltip: 'Opciones de la llave',
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            onSelected: (v) => Navigator.of(context).pop(v),
            itemBuilder: (_) => [
              if (!_clave.activa)
                PopupMenuItem(
                  value: 'ACTIVAR',
                  child: _opcion(
                    Icons.check_circle_outline_rounded,
                    'Usar esta llave',
                  ),
                ),
              PopupMenuItem(
                value: 'EDITAR',
                child: _opcion(Icons.edit_outlined, 'Editar llave'),
              ),
              PopupMenuItem(
                value: 'ELIMINAR',
                child: _opcion(Icons.delete_outline_rounded, 'Eliminar llave'),
              ),
            ],
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        textStyle: Theme.of(context).textTheme.labelLarge,
                      ),
                      onPressed: _cargar,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            )
          : _datos == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _cargar,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ContenidoAdaptable(
                  anchoMaximo: 720,
                  child: _contenido(),
                ),
              ),
            ),
    ),
  );

  Widget _contenido() {
    final total = Map<String, dynamic>.from(_datos!['totales'] as Map);
    final ultima = _datos!['ultima'] as Map?;
    final ocr = _datos!['ultimo_ocr'] as Map?;
    final estado = (ultima?['estado_http'] as num?)?.toInt();
    final ok = estado != null && estado >= 200 && estado < 300;
    final color = estado == null
        ? const Color(0xFF626675)
        : ok
        ? const Color(0xFF147354)
        : (estado == 401 || estado == 403)
        ? const Color(0xFFB3261E)
        : const Color(0xFF9A6100);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: PaletaAdministracion.degradado,
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Stack(
            children: [
              const Positioned(
                right: -8,
                bottom: -12,
                child: Icon(
                  Icons.vpn_key_rounded,
                  size: 116,
                  color: Color(0x25FFFFFF),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.key_rounded, color: Colors.white, size: 32),
                  const SizedBox(height: 12),
                  Text(
                    _clave.nombre,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x25FFFFFF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _clave.activa
                          ? 'Preferida para reconocimiento'
                          : 'Alternativa en rotación',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const CabeceraMenu(
          titulo: 'Estado de conexión',
          icono: Icons.wifi_tethering_rounded,
          color: _rojo,
        ),
        const SizedBox(height: 12),
        _caja(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      ok
                          ? Icons.check_circle_outline_rounded
                          : estado == null
                          ? Icons.help_outline_rounded
                          : Icons.info_outline_rounded,
                      color: color,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _estado(estado),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: color,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _fecha(ultima?['fecha']),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF626675),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                ocr == null
                    ? 'Reconocimiento por foto: aún sin registro.'
                    : 'Último OCR: ${_fecha(ocr['fecha'])} · ${ocr['estado_http'] == 200 ? 'respuesta recibida' : _estado((ocr['estado_http'] as num).toInt())}.',
                style: const TextStyle(fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  textStyle: Theme.of(context).textTheme.labelLarge,
                ),
                onPressed: _comprobando ? null : _comprobar,
                icon: _comprobando
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.wifi_tethering_rounded),
                label: Text(
                  _comprobando ? 'Comprobando…' : 'Comprobar esta llave',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const CabeceraMenu(
          titulo: 'Consumo · últimos 7 días',
          icono: Icons.bar_chart_rounded,
          color: _rojo,
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, limites) {
            final columnas = DisenoAdaptable.columnasFormulario(
              context,
              limites.maxWidth,
              anchoMinimo: 140,
            );
            final ancho = (limites.maxWidth - (columnas - 1) * 12) / columnas;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: ancho,
                  child: _metrica(
                    Icons.send_outlined,
                    _numero(total['solicitudes'] as num),
                    'Solicitudes',
                  ),
                ),
                SizedBox(
                  width: ancho,
                  child: _metrica(
                    Icons.toll_rounded,
                    (total['con_tokens'] as num) == 0
                        ? '—'
                        : _numero(total['tokens'] as num),
                    'Tokens informados',
                  ),
                ),
                SizedBox(
                  width: ancho,
                  child: _metrica(
                    Icons.task_alt_rounded,
                    _numero(total['correctas'] as num),
                    'Respuestas recibidas',
                  ),
                ),
                SizedBox(
                  width: ancho,
                  child: _metrica(
                    Icons.error_outline_rounded,
                    _numero(total['errores'] as num),
                    'Errores',
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        _caja(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<bool>(
                style: ButtonStyle(
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  side: WidgetStatePropertyAll(
                    BorderSide(color: _rojo.withValues(alpha: .25)),
                  ),
                  foregroundColor: const WidgetStatePropertyAll(_rojo),
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? _pastel
                        : Colors.white,
                  ),
                ),
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Solicitudes'),
                    icon: Icon(Icons.send_outlined, size: 18),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Tokens'),
                    icon: Icon(Icons.toll_rounded, size: 18),
                  ),
                ],
                selected: {_tokens},
                onSelectionChanged: (v) => setState(() => _tokens = v.first),
              ),
              const SizedBox(height: 12),
              Text(
                _tokens
                    ? 'Tokens informados por Google cada día. Miden el contenido procesado; no son el número de consultas.'
                    : 'Llamadas a Google cada día: reconocimiento, comprobaciones y consulta de modelos, incluidos intentos fallidos.',
                style: const TextStyle(fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 20),
              _grafico(),
              const SizedBox(height: 12),
              const Text(
                'Las tarjetas resumen los 7 días; cada barra representa un día. La escala se ajusta por separado para cada opción. Solo incluye actividad registrada por SITRA-Luz.',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: Color(0xFF626675),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const CabeceraMenu(
          titulo: 'Cuota de Google',
          icono: Icons.donut_large_rounded,
          color: _rojo,
        ),
        const SizedBox(height: 12),
        _caja(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Saldo restante: no disponible',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'Google comparte los límites entre las llaves de un mismo proyecto. El consumo de esta pantalla no permite calcular cuánto queda ni cuándo se restablecerá un límite.',
                style: TextStyle(fontSize: 13, height: 1.5),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(backgroundColor: _pastel),
                onPressed: () async {
                  await Clipboard.setData(
                    const ClipboardData(
                      text: 'https://aistudio.google.com/rate-limit',
                    ),
                  );
                  if (mounted) {
                    MensajesApp.mostrar(
                      context,
                      'Enlace de cuotas de Google copiado.',
                    );
                  }
                },
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copiar enlace de cuotas'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const CabeceraMenu(
          titulo: 'Seguridad y fechas',
          icono: Icons.lock_outline_rounded,
          color: _rojo,
        ),
        const SizedBox(height: 12),
        _caja(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Clave cifrada · nunca se muestra',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              Text('Creada: ${_fecha(_clave.creada.toIso8601String())}'),
              const SizedBox(height: 8),
              Text('Editada: ${_fecha(_clave.actualizada.toIso8601String())}'),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _opcion(IconData icono, String texto) => Row(
    children: [
      Icon(icono, size: 20, color: _rojo),
      const SizedBox(width: 10),
      Flexible(
        child: Text(texto, style: const TextStyle(color: _rojo)),
      ),
    ],
  );

  Widget _caja(Widget child) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE5E5EA)),
    ),
    child: child,
  );

  Widget _metrica(IconData icono, String valor, String titulo) =>
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 140),
        child: _caja(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icono, color: _rojo, size: 24),
              const SizedBox(height: 12),
              Text(
                valor,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: _rojo,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                titulo,
                style: const TextStyle(fontSize: 12, color: Color(0xFF626675)),
              ),
            ],
          ),
        ),
      );

  Widget _grafico() {
    final dias = (_datos!['dias'] as List).cast<Map>();
    final campo = _tokens ? 'tokens' : 'solicitudes';
    final maximo = dias.fold<num>(
      0,
      (v, d) => (d[campo] as num) > v ? d[campo] as num : v,
    );
    if (maximo == 0) {
      return Container(
        height: 140,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _pastel.withValues(alpha: .5),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.bar_chart_rounded, size: 34, color: _rojo),
            const SizedBox(height: 8),
            Text(
              _tokens
                  ? 'Aún sin tokens informados'
                  : 'Aún sin actividad registrada',
              style: const TextStyle(fontSize: 13),
            ),
          ],
        ),
      );
    }
    return SizedBox(
      height: 170,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final dia in dias)
            Expanded(
              child: Semantics(
                label:
                    '${dia['fecha']}: ${dia[campo]} ${_tokens ? 'tokens' : 'solicitudes'}',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    children: [
                      Text(
                        _numero(dia[campo] as num),
                        maxLines: 1,
                        style: const TextStyle(fontSize: 11, color: _rojo),
                      ),
                      const SizedBox(height: 4),
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Tooltip(
                            message:
                                '${dia[campo]} ${_tokens ? 'tokens' : 'solicitudes'}',
                            child: Container(
                              height: 115 * (dia[campo] as num) / maximo + 3,
                              width: 22,
                              decoration: BoxDecoration(
                                color: _rojo,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${dia['fecha']}'.substring(8, 10),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
