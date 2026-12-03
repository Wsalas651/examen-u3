import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/utils/periodo_pedidos.dart';

class DashboardJefaturaRepository {
  final SupabaseClient? cliente;
  const DashboardJefaturaRepository({this.cliente});
  SupabaseClient get _db => cliente ?? Supabase.instance.client;
  Future<Map<String, dynamic>> consultar(
    DateTime inicio,
    DateTime fin, {
    String? area,
  }) async => Map<String, dynamic>.from(
    await _db.rpc(
          'dashboard_jefatura_hu028',
          params: {
            'p_inicio': PeriodoPedidos.fechaSql(inicio),
            'p_fin': PeriodoPedidos.fechaSql(fin),
            'p_area': area,
          },
        )
        as Map,
  );
  Future<Map<String, dynamic>> detalle(
    String tipo,
    DateTime inicio,
    DateTime fin, {
    String? area,
    String? estado,
    int desde = 0,
  }) async => Map<String, dynamic>.from(
    await _db.rpc(
          'detalle_dashboard_hu028',
          params: {
            'p_tipo': tipo,
            'p_inicio': PeriodoPedidos.fechaSql(inicio),
            'p_fin': PeriodoPedidos.fechaSql(fin),
            'p_area': area,
            'p_estado': estado,
            'p_desde': desde,
          },
        )
        as Map,
  );
}
