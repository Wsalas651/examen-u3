import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/utils/periodo_pedidos.dart';

class KardexRepository {
  final SupabaseClient? cliente;
  const KardexRepository({this.cliente});
  SupabaseClient get _db => cliente ?? Supabase.instance.client;
  Future<void> editar(
    String id,
    Map<String, dynamic> datos, {
    String? lote,
    double? compra,
    double? venta,
    Map<String, dynamic>? anteriores,
    String? motivo,
  }) async {
    await _db.rpc(
      'editar_medicamento_con_precios',
      params: {
        'p_id': id,
        'p_datos': datos,
        'p_lote_id': lote,
        'p_compra': compra,
        'p_venta': venta,
        'p_anteriores': anteriores,
        'p_motivo': motivo,
      },
    );
  }

  Future<Map<String, dynamic>> catalogo({
    String busqueda = '',
    String? laboratorio,
    String? familia,
    String filtro = 'TODOS',
    int desde = 0,
    int limite = 30,
  }) async => Map<String, dynamic>.from(
    await _db.rpc(
          'consultar_catalogo_kardex',
          params: {
            'p_busqueda': busqueda,
            'p_laboratorio': laboratorio,
            'p_familia': familia,
            'p_filtro': filtro,
            'p_desde': desde,
            'p_limite': limite,
          },
        )
        as Map,
  );
  Future<Map<String, dynamic>> producto(String id) async =>
      Map<String, dynamic>.from(
        await _db.rpc(
              'consultar_lotes_kardex',
              params: {'p_medicamento_id': id},
            )
            as Map,
      );
  Future<Map<String, dynamic>> movimientos(
    String id, {
    String? lote,
    DateTime? inicio,
    DateTime? fin,
    String? tipo,
    String busqueda = '',
    int desde = 0,
  }) async => Map<String, dynamic>.from(
    await _db.rpc(
          'pagina_movimientos_kardex',
          params: {
            'p_medicamento_id': id,
            'p_lote_id': lote,
            'p_inicio': inicio == null ? null : PeriodoPedidos.fechaSql(inicio),
            'p_fin': fin == null ? null : PeriodoPedidos.fechaSql(fin),
            'p_tipo': tipo,
            'p_busqueda': busqueda,
            'p_desde': desde,
            'p_limite': 30,
          },
        )
        as Map,
  );
}
