import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'claves_ia_repository.dart';

/// Comprobación no bloqueante, una vez por sesión administrativa y por proceso.
/// Conserva solo identificadores/estados; nunca credenciales ni tokens.
class RevisionClavesSesion extends ChangeNotifier {
  static final instance = RevisionClavesSesion._();
  RevisionClavesSesion._();
  String? _sesion;
  int _revision = 0;
  bool comprobando = false;
  String? error;
  final Map<String, ({int? estado, DateTime fecha})> resultados = {};
  final Set<String> enCurso = {};

  String? _identidad() {
    final s = Supabase.instance.client.auth.currentSession;
    if (s == null) return null;
    try {
      final payload =
          jsonDecode(
                utf8.decode(
                  base64Url.decode(
                    base64Url.normalize(s.accessToken.split('.')[1]),
                  ),
                ),
              )
              as Map;
      return '${s.user.id}:${payload['session_id'] ?? s.user.lastSignInAt}';
    } catch (_) {
      return '${s.user.id}:${s.user.lastSignInAt}';
    }
  }

  Future<void> iniciar({bool reintentar = false}) async {
    final sesion = _identidad();
    if (sesion == null || (_sesion == sesion && (!reintentar || comprobando))) {
      return;
    }
    _sesion = sesion;
    final revision = ++_revision;
    comprobando = true;
    error = null;
    resultados.clear();
    enCurso.clear();
    notifyListeners();
    bool vigente() => revision == _revision && _identidad() == sesion;
    final repo = ClavesIaRepository();
    try {
      final claves = await repo.listar();
      for (final clave in claves) {
        if (!vigente()) return;
        enCurso.add(clave.id);
        notifyListeners();
        int? estado;
        try {
          estado = await repo
              .comprobar(clave.id)
              .timeout(const Duration(seconds: 25));
        } on TimeoutException {
          estado = 408;
        } catch (_) {
          estado = null;
        }
        if (!vigente()) return;
        enCurso.remove(clave.id);
        resultados[clave.id] = (estado: estado, fecha: DateTime.now());
        notifyListeners();
      }
    } catch (_) {
      if (vigente()) {
        error = 'No se pudieron comprobar las claves. Revisa tu conexión.';
      }
    } finally {
      if (revision == _revision) {
        comprobando = false;
        enCurso.clear();
        notifyListeners();
      }
    }
  }
}
