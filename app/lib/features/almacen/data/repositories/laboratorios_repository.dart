import 'package:supabase_flutter/supabase_flutter.dart';

class LaboratorioCatalogo {
  final String id, nombre;
  final int medicamentosActivos;
  const LaboratorioCatalogo({
    required this.id,
    required this.nombre,
    this.medicamentosActivos = 0,
  });
}

class LaboratoriosRepository {
  Future<List<LaboratorioCatalogo>> listar() async {
    final rows = await Supabase.instance.client.rpc('listar_laboratorios');
    return (rows as List)
        .map(
          (r) => LaboratorioCatalogo(
            id: r['id'] as String,
            nombre: r['nombre'] as String,
            medicamentosActivos:
                (r['medicamentos_activos'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
  }

  Future<void> guardar(String nombre, {String? id}) async {
    await Supabase.instance.client.rpc(
      'guardar_laboratorio',
      params: {'p_nombre': nombre, 'p_id': id},
    );
  }

  Future<Map<String, dynamic>> vinculos(String id) async =>
      Map<String, dynamic>.from(
        await Supabase.instance.client.rpc(
              'resumen_vinculos_laboratorio',
              params: {'p_id': id},
            )
            as Map,
      );
  Future<void> eliminar(String id) async {
    await Supabase.instance.client.rpc(
      'eliminar_laboratorio',
      params: {'p_id': id},
    );
  }
}
