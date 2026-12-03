import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../utils/periodo_pedidos.dart';

/// Una selección por cuenta, compartida entre vistas; nunca contiene datos clínicos.
class PeriodoConsultaPedidos extends ChangeNotifier {
  static final instance = PeriodoConsultaPedidos();
  String? _usuarioId;
  String? get usuarioId => _usuarioId;
  DateTime? _inicio = PeriodoPedidos.mesActual;
  DateTime? _fin = PeriodoPedidos.finMes(PeriodoPedidos.mesActual);
  DateTime? get inicio => _inicio;
  DateTime? get fin => _fin;
  int _revision = 0;
  bool _preparado = false;
  Future<void>? _carga;
  Future<void> _guardados = Future<void>.value();

  String _clave(String uid) => 'sitra.periodo.pedidos.v1.$uid';
  Map<String, dynamic> _datos({bool pendiente = false}) => {
    'inicio': _inicio == null ? null : PeriodoPedidos.fechaSql(_inicio!),
    'fin': _fin == null ? null : PeriodoPedidos.fechaSql(_fin!),
    'pendiente': pendiente,
  };
  void _leer(Map<String, dynamic> datos) {
    DateTime? fecha(Object? valor) =>
        valor == null ? null : DateTime.parse('$valor');
    final inicio = fecha(datos['inicio']), fin = fecha(datos['fin']);
    if ((inicio == null && fin == null) ||
        (inicio != null && fin != null && inicio.isAfter(fin))) {
      return;
    }
    _inicio = inicio;
    _fin = fin;
  }

  Future<void> prepararUsuario(String? uid) {
    if (_usuarioId == uid && _carga != null) return _carga!;
    _usuarioId = uid;
    _preparado = uid == null;
    final revision = ++_revision;
    _inicio = PeriodoPedidos.mesActual;
    _fin = PeriodoPedidos.finMes(PeriodoPedidos.mesActual);
    _carga = uid == null ? Future<void>.value() : _cargar(uid, revision);
    if (uid == null) notifyListeners();
    return _carga!;
  }

  Future<void> _cargar(String uid, int revision) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_clave(uid));
      Map<String, dynamic>? cache;
      if (raw != null) {
        try {
          cache = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        } catch (_) {
          cache = null;
        }
      }
      if (revision != _revision || uid != _usuarioId) return;
      if (cache != null) _leer(cache);
      try {
        final db = Supabase.instance.client;
        if (db.auth.currentUser?.id != uid) return;
        if (cache?['pendiente'] == true) {
          await db.rpc(
            'guardar_periodo_pedidos_usuario',
            params: {
              'p_inicio': cache!['inicio'],
              'p_fin': cache['fin'],
              'p_usuario_id': uid,
            },
          );
          await prefs.setString(
            _clave(uid),
            jsonEncode({...cache, 'pendiente': false}),
          );
        } else {
          final datos = await db.rpc('obtener_periodo_pedidos_usuario');
          if (revision != _revision || uid != _usuarioId) return;
          if (datos is Map) _leer(Map<String, dynamic>.from(datos));
          await prefs.setString(_clave(uid), jsonEncode(_datos()));
        }
      } catch (_) {
        /* Conservar la selección local si no hay conexión. */
      }
    } catch (_) {
      /* Sin caché, usar el mes actual hasta la próxima selección. */
    }
    if (revision == _revision && uid == _usuarioId) {
      _preparado = true;
      notifyListeners();
    }
  }

  Future<bool> cambiar(DateTime? inicio, DateTime? fin) async {
    if (!_preparado && _carga != null) await _carga;
    DateTime? civil(DateTime? fecha) =>
        fecha == null ? null : DateTime(fecha.year, fecha.month, fecha.day);
    inicio = civil(inicio);
    fin = civil(fin);
    if (inicio == null && fin == null) {
      inicio = PeriodoPedidos.mesActual;
      fin = PeriodoPedidos.finMes(inicio);
    }
    if (inicio != null && fin != null && inicio.isAfter(fin)) return false;
    final cambio = _inicio != inicio || _fin != fin;
    _inicio = inicio;
    _fin = fin;
    final uid = _usuarioId, revision = ++_revision;
    final datos = _datos(pendiente: true);
    if (cambio) notifyListeners();
    if (uid == null) return true;
    var sincronizado = false;
    final guardado = _guardados.then((_) async {
      if (uid != _usuarioId) return;
      if (revision != _revision) {
        sincronizado = true;
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_clave(uid), jsonEncode(datos));
      if (Supabase.instance.client.auth.currentUser?.id != uid) return;
      await Supabase.instance.client.rpc(
        'guardar_periodo_pedidos_usuario',
        params: {
          'p_inicio': datos['inicio'],
          'p_fin': datos['fin'],
          'p_usuario_id': uid,
        },
      );
      await prefs.setString(
        _clave(uid),
        jsonEncode({...datos, 'pendiente': false}),
      );
      sincronizado = true;
    });
    _guardados = guardado.catchError((Object _) {});
    await _guardados;
    return sincronizado;
  }
}
