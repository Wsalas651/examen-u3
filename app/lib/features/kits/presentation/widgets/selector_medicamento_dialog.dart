import 'package:flutter/material.dart';
import '../../../../core/theme/tema_area.dart';
import '../../../../core/widgets/selector_productos_multiple.dart';
import '../../../administracion/presentation/widgets/catalogo_estilo.dart';
import '../../data/repositories/kits_repository.dart';
import '../../domain/entities/kit_item_entity.dart';

class SelectorMedicamentoDialog extends StatelessWidget {
  final KitsRepository repository;
  final Set<String> idsYaSeleccionados;
  final TemaArea tema;
  const SelectorMedicamentoDialog({
    super.key,
    required this.repository,
    required this.tema,
    this.idsYaSeleccionados = const {},
  });

  @override
  Widget build(BuildContext context) => Theme(
    data: CatalogoEstilo.tema(context, area: tema),
    child: SelectorProductosMultiple(
      tema: tema,
      idsYaSeleccionados: idsYaSeleccionados,
      buscar: (consulta) async =>
          (await repository.buscarMedicamentos(query: consulta))
              .where((m) => m.activo)
              .map(
                (m) => ProductoParaSeleccion(
                  id: m.id,
                  nombre: m.nombre,
                  presentacion: m.presentacion,
                  laboratorio: m.laboratorio,
                  farmacia: m.farmacia,
                  almacen: m.almacen,
                  transito: m.transito,
                  activo: m.activo,
                ),
              )
              .toList(),
      onGuardar: (seleccion) => Navigator.pop(
        context,
        seleccion
            .map(
              (item) => KitItemEntity(
                id: '',
                medicamentoId: item.producto.id,
                medicamentoNombre: item.producto.nombre,
                presentacion: item.producto.presentacion,
                laboratorio: item.producto.laboratorio,
                cantidad: item.cantidad,
                categoria: item.esInsumo ? 'DISPOSITIVO_MEDICO' : 'MEDICAMENTO',
              ),
            )
            .toList(),
      ),
    ),
  );
}
