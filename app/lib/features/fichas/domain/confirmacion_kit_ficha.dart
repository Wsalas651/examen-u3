/// Fotografía del pedido calculada por Supabase, sin sustituirla por stock local.
class ConfirmacionKitFicha {
  final Map<String, dynamic> datos;

  ConfirmacionKitFicha(Map<String, dynamic> datos)
    : datos = Map.unmodifiable(datos);

  List<Map<String, dynamic>> _filas(String clave) =>
      (datos[clave] as List? ?? const [])
          .whereType<Map>()
          .map((fila) => Map<String, dynamic>.from(fila))
          .toList(growable: false);

  List<Map<String, dynamic>> get productos => _filas('items');
  List<Map<String, dynamic>> get excluidos => _filas('excluidos');
  String get nombreKit => datos['kit_nombre'] as String? ?? 'Kit del pedido';
  bool get completo => datos['completo'] == true;
  bool get personalizado => datos['pedido_personalizado'] == true;
  bool get permiteEnviar =>
      productos.isNotEmpty &&
      productos.every(
        (p) =>
            p['activo'] == true &&
            ((p['faltante'] as num? ?? 0) == 0 || p['origen_kit'] == true),
      );
}
